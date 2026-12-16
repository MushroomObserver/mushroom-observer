#!/usr/bin/env python3
"""Download Mushroom Observer images listed in the nightly image manifest.

Usage:

    python3 fetch_mo_images.py                       # 320px, defaults below
    python3 fetch_mo_images.py --size 1280 --shards  # tar shards for training

Reads https://mushroomobserver.org/image_manifest.csv (or --manifest),
keeps the rows matching --max-rank, --min-obs-vote and --licenses, and
downloads each image once. Writes to --out:

    manifest.csv         the selected rows, plus url, delivered_size,
                         delivered_width, delivered_height and sha256
    images/              <image_id>_<observation_id>.jpg (default), or
    shards/              shard-000000.tar ..., each holding
                         <image_id>_<observation_id>.jpg and .json

An image on two Observations appears once per Observation. Split
training and test data by group_id: Observations sharing an image have
the same group_id. Rerunning resumes: finished files are kept. A rerun
into the same --out must use the same --size (and with --shards, the
same selection and manifest); otherwise it stops and says so.

Python 3.8+, standard library only. See README_API.md in the Mushroom
Observer repository for the column definitions.
"""

import argparse
import csv
import hashlib
import io
import json
import os
import struct
import sys
import tarfile
import time
import urllib.error
import urllib.request

MANIFEST_URL = "https://mushroomobserver.org/image_manifest.csv"
BASE_URL = "https://images.mushroomobserver.org/bulk"
USER_AGENT = "mo-image-fetcher/1.0"
SIZES = [320, 640, 960, 1280]
EXTRA_COLUMNS = ["url", "delivered_size", "delivered_width",
                 "delivered_height", "sha256"]
CHECKPOINT_EVERY = 500
# Twelve attempts, waits capped at a minute: about seven minutes in all,
# long enough to outlast a full bulk connection limit on the server.
MAX_ATTEMPTS = 12
MAX_WAIT = 60

# Narrowest first; matches Name.ranks in the Mushroom Observer code.
RANKS = [
    "Form", "Variety", "Subspecies", "Species", "Group", "Stirps", "Series",
    "Subsection", "Section", "Subgenus", "Genus", "Subtribe", "Tribe",
    "Subfamily", "Family", "Suborder", "Order", "Superorder", "Subclass",
    "Class", "Subphylum", "Phylum", "Subkingdom", "Kingdom", "Domain",
]


def parse_args(argv):
    parser = argparse.ArgumentParser(
        description="Download Mushroom Observer images for a manifest.")
    parser.add_argument("--manifest", default=MANIFEST_URL,
                        help="manifest URL or local path")
    parser.add_argument("--out", default="mo_images",
                        help="output directory (default: mo_images)")
    parser.add_argument("--size", type=int, choices=SIZES, default=320,
                        help="longest side in pixels (default: 320)")
    parser.add_argument("--max-rank", choices=RANKS, default="Group",
                        help="broadest rank kept (default: Group)")
    parser.add_argument("--min-obs-vote", type=float, default=2.0,
                        help="keep Observations voted above this "
                             "(default: 2.0)")
    parser.add_argument("--licenses", default="",
                        help="comma-separated licenses to keep, e.g. "
                             "'CC0,CC-BY 4.0' (default: all)")
    parser.add_argument("--shards", action="store_true",
                        help="write tar shards instead of a directory")
    parser.add_argument("--shard-bytes", type=int, default=1_000_000_000,
                        help="approximate shard size (default: 1 GB)")
    parser.add_argument("--rate", type=float, default=10.0,
                        help="images per second (default: 10)")
    parser.add_argument("--base-url", default=BASE_URL,
                        help=argparse.SUPPRESS)
    return parser.parse_args(argv)


# ---------------------------------------------------------------- manifest

def open_manifest(source, out_dir):
    if not source.startswith(("http://", "https://")):
        return open(source, newline="", encoding="utf-8")

    path = os.path.join(out_dir, "image_manifest.csv")
    if not os.path.exists(path):
        log("Downloading %s" % source)
        tmp = path + ".tmp"
        with http_get(source) as response, open(tmp, "wb") as file:
            while True:
                chunk = response.read(1 << 20)
                if not chunk:
                    break
                file.write(chunk)
        os.replace(tmp, path)
    return open(path, newline="", encoding="utf-8")


def select_rows(reader, args):
    max_rank = RANKS.index(args.max_rank)
    licenses = {l.strip() for l in args.licenses.split(",") if l.strip()}
    rows = []
    for row in reader:
        if row["rank"] not in RANKS or RANKS.index(row["rank"]) > max_rank:
            continue
        if not row["obs_vote_cache"]:
            continue
        if float(row["obs_vote_cache"]) <= args.min_obs_vote:
            continue
        if licenses and row["license"] not in licenses:
            continue
        rows.append(row)
    # Adjacent rows for one image let it download once.
    rows.sort(key=lambda row: (int(row["image_id"]),
                               int(row["observation_id"])))
    return rows


def previous_results(path):
    """(image_id, observation_id) => row from an earlier run's manifest."""
    if not os.path.exists(path):
        return {}
    with open(path, newline="", encoding="utf-8") as file:
        return {(row["image_id"], row["observation_id"]): row
                for row in csv.DictReader(file) if row.get("sha256")}


def write_manifest(path, fieldnames, rows):
    tmp = path + ".tmp"
    with open(tmp, "w", newline="", encoding="utf-8") as file:
        writer = csv.DictWriter(file, fieldnames=fieldnames,
                                extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)
    os.replace(tmp, path)


# ---------------------------------------------------------------- download

class Fetcher:
    def __init__(self, base_url, size, rate):
        self.base_url = base_url.rstrip("/")
        self.size = size
        self.interval = 1.0 / rate if rate > 0 else 0
        self.last_request = 0.0

    def fetch(self, image_id):
        """Return (url, delivered_size, bytes); falls back to smaller sizes
        when a size is missing on the server. None when none is found."""
        for size in reversed([s for s in SIZES if s <= self.size]):
            url = "%s/%d/%s.jpg" % (self.base_url, size, image_id)
            data = self.get(url)
            if data is not None:
                return url, size, data
        return None

    def get(self, url):
        for attempt in range(MAX_ATTEMPTS):
            self.pace()
            try:
                with http_get(url) as response:
                    return response.read()
            except urllib.error.HTTPError as error:
                error.close()
                if error.code == 404:
                    return None
                if error.code not in (429, 500, 502, 503, 504):
                    raise
                wait = retry_after(error) or backoff(attempt)
            except (urllib.error.URLError, OSError):
                wait = backoff(attempt)
            log("Retrying %s in %ss" % (url, wait))
            time.sleep(wait)
        raise RuntimeError("Giving up on %s" % url)

    def pace(self):
        delay = self.last_request + self.interval - time.monotonic()
        if delay > 0:
            time.sleep(delay)
        self.last_request = time.monotonic()


def http_get(url):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    return urllib.request.urlopen(request, timeout=60)


def backoff(attempt):
    return min(MAX_WAIT, 2 ** attempt)


def retry_after(error):
    value = error.headers.get("Retry-After") if error.headers else None
    try:
        return max(1, int(value))
    except (TypeError, ValueError):
        return None


def jpeg_size(data):
    """(width, height) from a JPEG's frame header, or (None, None)."""
    if data[:2] != b"\xff\xd8":
        return None, None
    pos = 2
    while pos + 9 < len(data):
        if data[pos] != 0xFF:
            pos += 1
            continue
        marker = data[pos + 1]
        if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7 or \
                marker == 0xFF:
            pos += 1 if marker == 0xFF else 2
            continue
        length = struct.unpack(">H", data[pos + 2:pos + 4])[0]
        if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
            height, width = struct.unpack(">HH", data[pos + 5:pos + 9])
            return width, height
        pos += 2 + length
    return None, None


# ---------------------------------------------------------------- output

def basename(row):
    return "%s_%s" % (row["image_id"], row["observation_id"])


class DirectoryWriter:
    def __init__(self, out_dir):
        self.dir = os.path.join(out_dir, "images")
        os.makedirs(self.dir, exist_ok=True)

    def done(self, row, previous):
        path = os.path.join(self.dir, basename(row) + ".jpg")
        return bool(previous) and os.path.exists(path) and \
            sha256_file(path) == previous["sha256"]

    def add(self, row, data):
        path = os.path.join(self.dir, basename(row) + ".jpg")
        tmp = path + ".tmp"
        with open(tmp, "wb") as file:
            file.write(data)
        os.replace(tmp, path)

    def close(self):
        pass


class ShardWriter:
    """Tar shards written as .tmp and renamed when full, so a finished
    shard is never partial. A resumed run keeps rows whose shard exists."""

    def __init__(self, out_dir, shard_bytes):
        self.dir = os.path.join(out_dir, "shards")
        os.makedirs(self.dir, exist_ok=True)
        self.shard_bytes = shard_bytes
        self.index = len([name for name in os.listdir(self.dir)
                          if name.endswith(".tar")])
        self.tar = None
        self.bytes = 0
        self.pending = []

    def done(self, row, previous):
        shard = previous and previous.get("shard")
        return bool(shard) and \
            os.path.exists(os.path.join(self.dir, shard))

    def add(self, row, data):
        if self.tar is None:
            self.open()
        meta = {key: row[key] for key in row if key != "shard"}
        self.add_member(basename(row) + ".jpg", data)
        self.add_member(basename(row) + ".json",
                        json.dumps(meta, sort_keys=True).encode("utf-8"))
        self.pending.append(row)
        if self.bytes >= self.shard_bytes:
            self.finish()

    def add_member(self, name, data):
        info = tarfile.TarInfo(name)
        info.size = len(data)
        info.mtime = int(time.time())
        self.tar.addfile(info, io.BytesIO(data))
        self.bytes += len(data) + 1024

    def open(self):
        self.name = "shard-%06d.tar" % self.index
        self.tar = tarfile.open(os.path.join(self.dir, self.name + ".tmp"),
                                "w")
        self.bytes = 0

    def finish(self):
        self.tar.close()
        path = os.path.join(self.dir, self.name)
        os.replace(path + ".tmp", path)
        for row in self.pending:
            row["shard"] = self.name
        self.pending = []
        self.tar = None
        self.index += 1

    def close(self):
        if self.tar is not None:
            self.finish()


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as file:
        for chunk in iter(lambda: file.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


# ---------------------------------------------------------------- main

def run(args):
    os.makedirs(args.out, exist_ok=True)
    with open_manifest(args.manifest, args.out) as file:
        reader = csv.DictReader(file)
        fieldnames = reader.fieldnames + EXTRA_COLUMNS
        rows = select_rows(reader, args)
        manifest_path = file.name
    check_settings(args.out, run_settings(args, manifest_path))
    if args.shards:
        fieldnames.append("shard")
        writer = ShardWriter(args.out, args.shard_bytes)
    else:
        writer = DirectoryWriter(args.out)
    log("%d rows selected" % len(rows))

    out_manifest = os.path.join(args.out, "manifest.csv")
    previous = previous_results(out_manifest)
    fetcher = Fetcher(args.base_url, args.size, args.rate)
    last = (None, None)  # (image_id, fetch result) for shared images
    started = time.monotonic()
    for count, row in enumerate(rows, 1):
        prior = previous.get((row["image_id"], row["observation_id"]))
        if writer.done(row, prior):
            row.update({key: prior.get(key, "")
                        for key in EXTRA_COLUMNS + ["shard"]})
        else:
            if last[0] != row["image_id"]:
                last = (row["image_id"], fetcher.fetch(row["image_id"]))
            store(row, last[1], writer)
        if count % CHECKPOINT_EVERY == 0:
            write_manifest(out_manifest, fieldnames, rows[:count])
            progress(count, len(rows), started)
    writer.close()
    write_manifest(out_manifest, fieldnames, rows)
    log("Done: %d rows, manifest at %s" % (len(rows), out_manifest))


def run_settings(args, manifest_path):
    """What an earlier run into the same --out has to have matched for its
    files to be reused. Finished shards cannot be edited, so with --shards
    the selection and the manifest's contents must match as well."""
    settings = {"size": args.size, "base_url": args.base_url,
                "shards": args.shards}
    if args.shards:
        settings.update({"max_rank": args.max_rank,
                         "min_obs_vote": args.min_obs_vote,
                         "licenses": args.licenses,
                         "manifest_sha256": sha256_file(manifest_path)})
    return settings


def check_settings(out_dir, settings):
    path = os.path.join(out_dir, "fetch_settings.json")
    if os.path.exists(path):
        with open(path, encoding="utf-8") as file:
            previous = json.load(file)
        changed = sorted(key for key in set(settings) | set(previous)
                         if settings.get(key) != previous.get(key))
        if changed:
            sys.exit("%s was fetched with different settings (%s). Use a "
                     "new --out, or delete %s to start over."
                     % (out_dir, ", ".join(changed), out_dir))
    with open(path, "w", encoding="utf-8") as file:
        json.dump(settings, file, indent=2, sort_keys=True)


def store(row, result, writer):
    if result is None:
        log("Missing on server: image %s" % row["image_id"])
        return
    url, size, data = result
    width, height = jpeg_size(data)
    row.update({
        "url": url, "delivered_size": size,
        "delivered_width": width or "", "delivered_height": height or "",
        "sha256": hashlib.sha256(data).hexdigest(),
    })
    writer.add(row, data)


def progress(count, total, started):
    elapsed = time.monotonic() - started
    rate = count / elapsed if elapsed else 0
    log("%d/%d rows, %.1f/s, %ds elapsed" % (count, total, rate, elapsed))


def log(message):
    print(message, file=sys.stderr, flush=True)


if __name__ == "__main__":
    run(parse_args(sys.argv[1:]))
