"""Tests for public/fetch_mo_images.py.

CI does not run these. Run from the repository root:

    python3 -m unittest discover -s test/python
"""

import csv
import functools
import hashlib
import http.server
import json
import os
import struct
import sys
import tarfile
import tempfile
import threading
import unittest
import unittest.mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..",
                                "public"))
import fetch_mo_images as fetcher  # noqa: E402

HEADERS = ["image_id", "observation_id", "group_id", "name_id", "name",
           "rank", "obs_vote_cache", "image_vote_cache", "license",
           "copyright_holder", "width", "height"]


def jpeg(width, height):
    """Smallest byte string jpeg_size can read: SOI, an APP0, an SOF0."""
    app0 = b"\xff\xe0" + struct.pack(">H", 4) + b"\x00\x00"
    sof0 = b"\xff\xc0" + struct.pack(">HBHH", 8, 8, height, width) + \
        b"\x00" * 3
    return b"\xff\xd8" + app0 + sof0 + b"\xff\xd9"


class Server:
    """Serves <root>/<size>/<id>.jpg and counts requests."""

    def __init__(self, root):
        self.requests = []
        self.failures = 0  # answer this many requests with a 503 first
        server = self

        class Handler(http.server.SimpleHTTPRequestHandler):
            def do_GET(self):
                server.requests.append(self.path)
                if server.failures:
                    server.failures -= 1
                    self.send_error(503)
                    return
                super().do_GET()

            def log_message(self, *args):
                pass

        handler = functools.partial(Handler, directory=root)
        self.httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0),
                                                     handler)
        self.url = "http://127.0.0.1:%d" % self.httpd.server_port
        threading.Thread(target=self.httpd.serve_forever, args=(0.05,),
                         daemon=True).start()

    def close(self):
        self.httpd.shutdown()
        self.httpd.server_close()


class FetchTest(unittest.TestCase):
    def setUp(self):
        patcher = unittest.mock.patch.object(fetcher, "log")
        patcher.start()
        self.addCleanup(patcher.stop)
        self.tmp = tempfile.TemporaryDirectory()
        self.root = os.path.join(self.tmp.name, "server")
        self.out = os.path.join(self.tmp.name, "out")
        self.manifest = os.path.join(self.tmp.name, "image_manifest.csv")
        for size in fetcher.SIZES:
            os.makedirs(os.path.join(self.root, str(size)))
        self.server = Server(self.root)

    def tearDown(self):
        self.server.close()
        self.tmp.cleanup()

    def serve(self, image_id, size, data):
        path = os.path.join(self.root, str(size), "%s.jpg" % image_id)
        with open(path, "wb") as file:
            file.write(data)

    def write_manifest(self, rows):
        with open(self.manifest, "w", newline="") as file:
            writer = csv.DictWriter(file, fieldnames=HEADERS)
            writer.writeheader()
            for row in rows:
                writer.writerow({**self.row(), **row})

    @staticmethod
    def row():
        return {"image_id": "1", "observation_id": "10", "group_id": "10",
                "name_id": "5", "name": "Amanita muscaria",
                "rank": "Species", "obs_vote_cache": "2.5",
                "image_vote_cache": "", "license": "CC-BY-SA 3.0",
                "copyright_holder": "Someone", "width": "2000",
                "height": "1000"}

    def run_fetcher(self, *extra):
        args = fetcher.parse_args(
            ["--manifest", self.manifest, "--out", self.out,
             "--base-url", self.server.url, "--rate", "0", *extra])
        fetcher.run(args)
        with open(os.path.join(self.out, "manifest.csv"), newline="") as f:
            return list(csv.DictReader(f))

    def test_selection(self):
        self.write_manifest([
            {"image_id": "1"},
            {"image_id": "2", "rank": "Genus"},
            {"image_id": "3", "obs_vote_cache": "2.0"},
            {"image_id": "4", "obs_vote_cache": ""},
            {"image_id": "5", "license": "CC-BY-NC 4.0"},
            {"image_id": "6", "rank": "Group"},
        ])
        for image_id in "123456":
            self.serve(image_id, 320, jpeg(320, 160))

        rows = self.run_fetcher("--licenses", "CC-BY-SA 3.0")

        self.assertEqual(["1", "6"], [row["image_id"] for row in rows])

    def test_directory_output_and_extra_columns(self):
        data = jpeg(640, 320)
        self.write_manifest([{}])
        self.serve(1, 640, data)

        rows = self.run_fetcher("--size", "640")

        self.assertEqual(
            {"url": self.server.url + "/640/1.jpg", "delivered_size": "640",
             "delivered_width": "640", "delivered_height": "320",
             "sha256": hashlib.sha256(data).hexdigest()},
            {key: rows[0][key] for key in fetcher.EXTRA_COLUMNS})
        with open(os.path.join(self.out, "images", "1_10.jpg"), "rb") as f:
            self.assertEqual(data, f.read())

    def test_falls_back_to_a_smaller_size(self):
        self.write_manifest([{}])
        self.serve(1, 640, jpeg(640, 320))

        rows = self.run_fetcher("--size", "1280")

        self.assertEqual("640", rows[0]["delivered_size"])

    def test_missing_image_leaves_columns_blank(self):
        self.write_manifest([{}])

        rows = self.run_fetcher()

        self.assertEqual("", rows[0]["sha256"])

    def test_shared_image_downloads_once_with_a_row_per_observation(self):
        self.write_manifest([{"observation_id": "10", "group_id": "10"},
                             {"observation_id": "11", "group_id": "10"}])
        self.serve(1, 320, jpeg(320, 160))

        rows = self.run_fetcher()

        self.assertEqual(["10", "11"], [row["observation_id"] for row in rows])
        self.assertEqual(1, len(self.server.requests))
        self.assertTrue(os.path.exists(
            os.path.join(self.out, "images", "1_11.jpg")))

    def test_rerun_skips_finished_files(self):
        self.write_manifest([{}])
        self.serve(1, 320, jpeg(320, 160))
        self.run_fetcher()

        rows = self.run_fetcher()

        self.assertEqual(1, len(self.server.requests))
        self.assertNotEqual("", rows[0]["sha256"])

    def test_shards(self):
        self.write_manifest([{"image_id": "1"}, {"image_id": "2"}])
        self.serve(1, 320, jpeg(320, 160))
        self.serve(2, 320, jpeg(160, 320))

        rows = self.run_fetcher("--shards")

        self.assertEqual(["shard-000000.tar"] * 2,
                         [row["shard"] for row in rows])
        path = os.path.join(self.out, "shards", "shard-000000.tar")
        with tarfile.open(path) as tar:
            self.assertEqual(["1_10.jpg", "1_10.json", "2_10.jpg",
                              "2_10.json"], tar.getnames())
            meta = json.load(tar.extractfile("2_10.json"))
        self.assertEqual("320", str(meta["delivered_height"]))

    def test_shard_rerun_skips_finished_shards(self):
        self.write_manifest([{}])
        self.serve(1, 320, jpeg(320, 160))
        self.run_fetcher("--shards")

        self.run_fetcher("--shards")

        self.assertEqual(1, len(self.server.requests))

    def test_rerun_with_another_size_stops(self):
        self.write_manifest([{}])
        self.serve(1, 320, jpeg(320, 160))
        self.run_fetcher()

        with self.assertRaises(SystemExit) as caught:
            self.run_fetcher("--size", "640")

        self.assertIn("size", str(caught.exception))
        self.assertEqual(1, len(self.server.requests))

    def test_directory_rerun_with_another_selection_resumes(self):
        self.write_manifest([{"image_id": "1"},
                             {"image_id": "2", "license": "CC0"}])
        self.serve(1, 320, jpeg(320, 160))
        self.serve(2, 320, jpeg(320, 160))
        self.run_fetcher("--licenses", "CC-BY-SA 3.0")

        rows = self.run_fetcher()

        self.assertEqual(["1", "2"], [row["image_id"] for row in rows])
        self.assertEqual(2, len(self.server.requests))

    def test_shard_rerun_with_another_manifest_stops(self):
        self.write_manifest([{}])
        self.serve(1, 320, jpeg(320, 160))
        self.run_fetcher("--shards")
        self.write_manifest([{"name": "Amanita persicina"}])

        with self.assertRaises(SystemExit) as caught:
            self.run_fetcher("--shards")

        self.assertIn("manifest_sha256", str(caught.exception))

    @unittest.mock.patch.object(fetcher.time, "sleep")
    def test_waits_through_refusals(self, sleep):
        self.write_manifest([{}])
        self.serve(1, 320, jpeg(320, 160))
        self.server.failures = 8

        rows = self.run_fetcher()

        self.assertNotEqual("", rows[0]["sha256"])
        self.assertEqual([1, 2, 4, 8, 16, 32, 60, 60],
                         [call.args[0] for call in sleep.call_args_list])

    @unittest.mock.patch.object(fetcher.time, "sleep")
    def test_gives_up_after_max_attempts(self, _sleep):
        self.write_manifest([{}])
        self.server.failures = fetcher.MAX_ATTEMPTS

        with self.assertRaises(RuntimeError):
            self.run_fetcher()

    def test_jpeg_size_rejects_other_bytes(self):
        self.assertEqual((None, None), fetcher.jpeg_size(b"GIF89a"))


if __name__ == "__main__":
    unittest.main()
