Mushroom Observer API
=====================

Intended Use
------------

Our API is intended for individual MO users to create and modify their and other users' MO Observations (and other objects)
and for developing applications to support them.
It is not intended for data scraping or for generalized experimentation with AI, image recognition or large data sets.
For those purposes you should use the [CSV files](#csv-files) described below.

We're an all-volunteer organization with a tiny budget and scarce resources.
Using the API to obtain large amounts of data puts an unnecessary strain on those resources and adversely impacts other users.
If we notice improper usage of the API or usage that seriously impacts our performance we may institute blocks without notification.

Rate and Load Restrictions
--------------------------

We limit anonymous traffic to MO, including API traffic, by restricting the
rate of requests to 20 per minute (1 request every 5 seconds on average), and
less than 50% of the resoures of a single server instance.  A good rule of
thumb would be to read the "run_time" from the response, and make sure you wait
at least 5 seconds or the last run_time before making a new request.  If you
get locked out, please contact us and we can discuss your needs and perhaps
better ways of achieving them.

Interactive Documentation
-------------------------

Browsable, per-endpoint documentation — every resource, its supported
methods, and every accepted parameter with its description — lives at:

* <https://mushroomobserver.org/api-docs/>

It is generated from the API code itself (`bin/rails api:openapi`, an
OpenAPI 3.1 spec at [/api-docs/openapi.yaml](https://mushroomobserver.org/api-docs/openapi.yaml)),
so it stays current as the API changes. This file covers the context the
generated docs don't: intended use, bulk-data alternatives, rate limits,
and how the request styles and API keys work.

CSV files
---------

We update a set of CSV files nightly which are straight dumps of the MO
database. If you are looking for large quantities of data, e.g. for data
anaylsis or image recognition, look at these files first to see if they
have the information you need.  That will save our server a considerable amount
of unnecessary traffic, and probably save you a lot of work!

* <https://mushroomobserver.org/observations.csv>
* <https://mushroomobserver.org/images_observations.csv>
* <https://mushroomobserver.org/images.csv>
* <https://mushroomobserver.org/names.csv>
* <https://mushroomobserver.org/name_classifications.csv>
* <https://mushroomobserver.org/name_descriptions.csv>
* <https://mushroomobserver.org/locations.csv>
* <https://mushroomobserver.org/location_descriptions.csv>

Images for machine learning
---------------------------

For bulk image downloads, use the image manifest and fetcher rather than
the API or the image pages:

* <https://mushroomobserver.org/image_manifest.csv> -- rebuilt nightly
* <https://mushroomobserver.org/fetch_mo_images.py> -- Python 3.8+,
  standard library only

```sh
python3 fetch_mo_images.py                        # 320px images
python3 fetch_mo_images.py --size 1280 --shards   # 1280px, tar shards
python3 fetch_mo_images.py --help
```

By default the fetcher keeps Observations named to Group rank or below
(species, varieties, forms, "Pluteus cervinus group" and the like) whose
community vote is above 2.0, under any license. `--max-rank`,
`--min-obs-vote` and `--licenses` change the selection. It downloads
each image once, at 10 images a second, writes the selected rows to
`mo_images/manifest.csv`, and resumes where it stopped when run again.
A rerun into the same output directory has to use the same `--size`, and
with `--shards` the same selection and manifest; otherwise the fetcher
stops and asks for a new `--out`.

`--size` is the longest side in pixels: 320 (the default), 640, 960 or
1280. A 320 set is roughly a tenth of the bytes of a 1280 set. Without
`--shards`, images land in `mo_images/images/`; with it, in tar files of
about 1 GB holding `<image_id>_<observation_id>.jpg` and a `.json` with
that row's columns, the layout `webdataset` and similar loaders read.

The manifest has one row per (image, Observation) pair:

| Column | Meaning |
| --- | --- |
| `image_id`, `observation_id` | the pair |
| `group_id` | see "Splitting" below |
| `name_id`, `name`, `rank` | the Observation's consensus name; a deprecated name is replaced by its preferred synonym |
| `obs_vote_cache` | the community's confidence in that name, -3 to 3 |
| `image_vote_cache` | the image's quality vote, 0 to 4; **blank for most images**, since few are voted on |
| `license` | e.g. `CC-BY-SA 3.0`, `CC-BY-NC 4.0`, `CC0` |
| `copyright_holder` | for attribution |
| `width`, `height` | the original's size; blank for a few old images |

The fetcher adds `url`, `delivered_size` (smaller than `--size` if that
size is missing on the server), `delivered_width`, `delivered_height` and
`sha256` of the file it wrote.

**Licenses.** About a quarter of the images are non-commercial (`-NC`),
and a few hundred forbid derivatives (`-ND`). Filter on `license` if
your use is commercial or produces derived images. Every license
requires attribution to `copyright_holder`.

**Splitting.** Split training and test data by `group_id`, not by image
or Observation. Photos of one Observation are often near-duplicates, so
splitting by image inflates accuracy. A few hundred images also belong
to more than one Observation, appearing once per Observation:
Observations connected through a shared image get the same `group_id`
(the lowest `observation_id` among them), which keeps the image on one
side of the split.

**Shared images** often show more than one species, which is why they
are on more than one Observation. Each of their rows carries that
Observation's name, so the same picture appears under different labels.
Drop rows whose `image_id` repeats if that matters for your model.

Overview
--------

Mushroom Observer supports a simple API based on sending GET, POST, PATCH and
DELETE requests to URLs of the form:

```ruby
https://mushroomobserver.org/api2/<database_table>
```

GET requests are read-only and do not require authentication.  POST (create),
PATCH (update) and DELETE (destroy) requests require authentication via an API
key (see below).

Responses are JSON by default. XML output still works (via the Accept
header or `format=xml`) but is deprecated and no longer documented; use
JSON.

GET Requests
------------

All GET queries accept a bunch of parameters allowing you to restrict the
results to a specified subset.  For example, you can filter observations by
name, location, date, user, confidence, presence of images, comment text, etc.
Combinations are of course welcome.

In addition to these filter parameters a few special pseudoparameters are
accepted:

* help=1 -- Return a list of accepted parameters.
* detail=none -- Return only record ids (default).
* detail=low -- Return some basic data with each record.
* detail=high -- Return a great deal of data with each record.
* format=json -- Return JSON response (default).
* format=xml -- Return XML response.

Note that the result will be paginated for detailed responses.  High detail
responses in particular are intended for very small data sets.  (High detail
responses generally include 100 results per page, low detail 1000 per page).

It is easy to play with this aspect of the API in a browser.  Try the following
queries, for example:

* GET <https://mushroomobserver.org/api2/observations?children_of=Tulostoma>
* GET <https://mushroomobserver.org/api2/observations?locations=Delaware&date=6>
* GET <https://mushroomobserver.org/api2/observations?help=1>

These return, respectively, (1) ids of all observations of the genus Tulostoma,
(2) ids of all observations from Delaware posted in June (any year), and (3) a
list of accepted query parameters.

POST Requests
-------------

Most tables accept POST requests for creating new records.  Include data for
the new record in parameters.  Example:

* POST <https://mushroomobserver.org/api2/observations?api_key=xxx&name=Agaricus&location=Pasadena,+California,+USA&date=2016-08-06&notes=growing+in+lawn>

The response will include the id of the new record.

Attach an image as POST data or by URL — see the `upload_file` and
`upload_url` parameters on the images endpoint in the
[interactive docs](https://mushroomobserver.org/api-docs/).

PATCH Requests
--------------

Structure your PATCH query the same as for GET requests, but also include
"set_xxx" parameters to tell MO how to modify the matching records.  For
example, this would be a way to change the location of a set of your
observations:

* PATCH <https://mushroomobserver.org/api2/observations?api_key=xxx&user=jason&id=12300-12400&set_location=Pasadena,+California,+USA>

DELETE Requests
---------------

Structure the query the same as for GET requests.  MO will destroy all matching
records (that you have permission to destroy).  For example, this should delete
all your observations from a given location:

* DELETE <https://mushroomobserver.org/api2/observations?api_key=xxx&user=jason&locations=Madison+Heights,+Pasadena,+California,+USA>

API Keys
-------------

Authorization is currently done using an API key.  Just include your API key in
any POST, PATCH and DELETE requests.  An API key belongs uniquely to a single
user, so MO will know who you are.

The easiest way for an individual user to obtain an API key is to create one
directly via the website:

* <https://mushroomobserver.org/account/api_keys>

For convenience, apps may also create a key on behalf of a user using a POST
request:

* POST <https://mushroomobserver.org/api2/api_keys?api_key=xxx&user=xxx>

In this latter case, the app creator must first create an API key by hand for
that app.  This is the key that will be used in the request above to create a
new API key for another user.  The user will then receive an email asking them
to confirm that it's okay for your app to post observations and images and such
in their name.  The app will then use the user's new API key for all subsequent
POST requests.  The app will be responsible for remembering and keeping secure
each user's API key.

An app can also create the account itself: POST to /api2/users with login,
name, email and password, adding create_key=&lt;your app name&gt; to create an
API key for the new account in the same request.  The new account starts
unverified, and the user must confirm their email address as usual before
the account and its key can be used.

API keys are bearer credentials, the same widely used pattern as most API
authentication: anyone holding a key can act as its user.  Treat a key like
a password — keep it out of shared code and logs, and send it as POST data
rather than in the URL (URLs can end up in server logs).  A user can revoke
any of their keys at any time from
<https://mushroomobserver.org/account/api_keys>.  Contributions that
harden this further are welcome — per-key scopes, key expiry/rotation,
accepting the key via the Authorization header, or an OAuth flow for
third-party apps.

Database Tables
---------------

Most of the important database tables have entry points:

* api_keys (POST only)
* collection_numbers
* comments
* external_links
* external_sites (GET only)
* field_slips
* herbaria (GET only)
* herbarium_records
* images
* locations (not DELETE)
* location_descriptions (GET only)
* names (not DELETE)
* name_descriptions (GET only)
* namings
* observations
* occurrences
* projects (not DELETE)
* sequences
* species_lists
* users

The [interactive docs](https://mushroomobserver.org/api-docs/) list every
parameter each of these supports, with descriptions; the same information
is available in-band via the special "help=1" parameter.  It is safe to
mess around with strange parameters and see what they do.  Responses also
include a copy of the SQL query used ("query"), which can be an effective
way of discovering how unfamiliar parameters work.  Here's the SQL query
from one of the examples above:

```sql
SELECT DISTINCT observations.id
FROM `observations`
WHERE MONTH(observations.when) >= 6 AND MONTH(observations.when) <= 6
AND (observations.location_id IN (694,...,14040) OR observations.where LIKE '%Delaware%')
ORDER BY observations.id ASC
```

See also the database schema here:

* [db/schema.rb](db/schema.rb)

Change Log
----------

v1 -- First version 2016.
v2 -- Latest version 2020.

The endpoint is now "api2" instead of "api".  The old endpoint has been
removed.  The default format is now JSON not XML, since JSON is
significantly faster.  And a few result structures have been tweaked slightly:

api_keys -- field names were wrong (created_at, last_used, num_uses)

herbarium_records -- field names were wrong (initial_determination,
accession_number)

images -- moved observation_ids to high-detail response

observations -- full consensus, location and owner details moved to high detail
response, now only consensus_id, consensus_name, location_id, location_name and
owner_id are found in low detail response; votes moved up to top level of the
structure for high detail response (used to be buried within namings)

projects -- removed admin and member ids

species_lists -- removed project_ids, full location details only available in
high detail response now

collection_numbers, comments, external_links, herbarium_records -- only
includes observation ids now not full details
