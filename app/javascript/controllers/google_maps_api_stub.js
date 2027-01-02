// Fake google.maps.Geocoder/ElevationService for system tests -- the
// real @googlemaps/js-api-loader script still loads (so Map/Marker/
// Rectangle/etc. keep working for tests that open the map -- several
// observation-form tests click the map directly or lock a rectangle,
// which no JSON-shaped mock can stand in for), but map_controller.js/
// geocode_controller.js construct these instead of `new
// google.maps.Geocoder()`/`new google.maps.ElevationService()` when
// document.body.dataset.googleMapsApiStub is set (see
// config/environments/test.rb's stub_google_maps_api and
// Views::Layouts::Application). This removes the live Geocoding/
// Elevation network calls without touching the Maps JavaScript API
// itself.
//
// Canned responses are keyed by address string (forward geocode) or
// rounded lat/lng (reverse geocode). Add an entry here whenever a
// system test geocodes a new address or uploads an image with new
// EXIF GPS coordinates; an unmatched request rejects with a clear
// console error naming the missing key, rather than hanging.

export function isStubbed() {
  return document.body.dataset.googleMapsApiStub === "1"
}

// Rounds to the precision form-images/exif_controller.js's toFixed(4) writes
// into the lat/lng inputs, so a reverse-geocode request key matches
// regardless of the EXIF data's own floating-point precision.
function latLngKey(lat, lng) {
  return `${Number(lat).toFixed(4)},${Number(lng).toFixed(4)}`
}

function addressKey(address) {
  return address.trim().toLowerCase().replace(/\s+/g, " ")
}

// Builds a GeocoderResult-shaped object from one REVERSE_GEOCODE/
// FORWARD_GEOCODE entry (north/south/east/west + address_components).
function toResult(entry) {
  const box = {
    toJSON: () => ({
      north: entry.north, south: entry.south,
      east: entry.east, west: entry.west
    })
  }
  const center = {
    toJSON: () => ({
      lat: (entry.north + entry.south) / 2,
      lng: (entry.east + entry.west) / 2
    })
  }
  return {
    // siftResults() (geocode_controller.js) filters on this top-level
    // types array, not on any one address_component's types -- Google
    // sets it to the most specific address_component's types.
    types: entry.address_components[0].types,
    address_components: entry.address_components,
    geometry: { bounds: box, viewport: box, location: center }
  }
}

// South Pasadena's coordinates forward-geocode too (typing "south
// pas" in the Observation form and clicking "New locality"), so this
// entry is shared between both tables.
const SOUTH_PASADENA = {
  north: 34.1257, south: 34.0986, east: -118.1347, west: -118.178,
  address_components: [
    { long_name: "South Pasadena", types: ["locality", "political"] },
    { long_name: "Los Angeles County",
      types: ["administrative_area_level_2", "political"] },
    { long_name: "California",
      types: ["administrative_area_level_1", "political"] },
    { long_name: "United States", short_name: "US",
      types: ["country", "political"] }
  ]
}

// Reverse-geocode table: lat/lng (4 decimals) -> entry. Add one entry
// per EXIF-tagged test image / directly-typed coordinate pair a
// system test relies on.
const REVERSE_GEOCODE = {
  // test/images/geotagged.jpg -- Observation form system test,
  // GEOTAGGED_EXIF / UNIVERSITY_PARK.
  "25.7582,-80.3731": {
    north: 25.762050, south: 25.733291, east: -80.351868, west: -80.385170,
    address_components: [
      { long_name: "University Park", types: ["neighborhood", "political"] },
      { long_name: "Westchester", types: ["neighborhood", "political"] },
      { long_name: "Miami-Dade County",
        types: ["administrative_area_level_2", "political"] },
      { long_name: "Florida",
        types: ["administrative_area_level_1", "political"] },
      { long_name: "United States", short_name: "US",
        types: ["country", "political"] }
    ]
  },
  // test/images/geotagged_s_pasadena.jpg -- Observation form system
  // test, SO_PASA_EXIF / SOUTH_PASADENA.
  "34.1231,-118.1489": SOUTH_PASADENA,
  // Alert, Nunavut -- Observation form system test's background-focus
  // regression check. Exact name is unasserted; any valid result works.
  "82.5000,-62.3000": {
    north: 82.52, south: 82.48, east: -62.2, west: -62.4,
    address_components: [
      { long_name: "Alert", types: ["locality", "political"] },
      { long_name: "Nunavut",
        types: ["administrative_area_level_1", "political"] },
      { long_name: "Canada", short_name: "CA",
        types: ["country", "political"] }
    ]
  }
}

const GENOLHAC = {
  north: 44.3726, south: 44.3055, east: 3.985, west: 3.9113,
  address_components: [
    { long_name: "Génolhac", types: ["locality", "political"] },
    { long_name: "Gard", types: ["administrative_area_level_2", "political"] },
    { long_name: "Occitanie",
      types: ["administrative_area_level_1", "political"] },
    { long_name: "France", short_name: "FR", types: ["country", "political"] }
  ]
}

const BURBANK = {
  north: 34.2134, south: 34.1481, east: -118.2874, west: -118.3684,
  address_components: [
    { long_name: "Burbank", types: ["locality", "political"] },
    { long_name: "Los Angeles County",
      types: ["administrative_area_level_2", "political"] },
    { long_name: "California",
      types: ["administrative_area_level_1", "political"] },
    { long_name: "United States", short_name: "US",
      types: ["country", "political"] }
  ]
}

const SANTA_BARBARA = {
  north: 34.4721, south: 34.3834, east: -119.6286, west: -119.7729,
  address_components: [
    { long_name: "Santa Barbara", types: ["locality", "political"] },
    { long_name: "Santa Barbara County",
      types: ["administrative_area_level_2", "political"] },
    { long_name: "California",
      types: ["administrative_area_level_1", "political"] },
    { long_name: "United States", short_name: "US",
      types: ["country", "political"] }
  ]
}

// Forward-geocode table: normalized address string -> entry, or
// `null` for a deliberate no-match (Google returning zero results,
// not a stub gap -- see NO_MATCH below).
const FORWARD_GEOCODE = {
  // Observation form system test: typing a partial place name and
  // clicking "New locality" geocodes the typed string by address.
  "south pas": SOUTH_PASADENA,
  // Location/Herbarium form system tests.
  "genohlac gard france": GENOLHAC,
  "burbank": BURBANK,
  "santa barbara california": SANTA_BARBARA,
  // Herbarium form system test: triggers the location_google mode
  // switch's own implicit geocode; the test only waits for it to
  // settle, never inspects the result, so a real "no match" is
  // simpler than inventing a place.
  "some new place": null
}
const NO_MATCH = Symbol("no match")

export class FakeGeocoder {
  geocode(request) {
    const result = request.location
      ? this.reverse(request.location)
      : this.forward(request.address)

    return result.catch((e) => {
      recordError(e)
      throw e
    })
  }

  reverse(location) {
    const key = latLngKey(location.lat, location.lng)
    const entry = REVERSE_GEOCODE[key]
    if (!entry) return Promise.reject(missing(`reverse geocode for ${key}`))

    return Promise.resolve({ results: [toResult(entry)] })
  }

  forward(address) {
    const key = addressKey(address)
    const entry = key in FORWARD_GEOCODE ? FORWARD_GEOCODE[key] : NO_MATCH
    if (entry === NO_MATCH) {
      return Promise.reject(missing(`forward geocode for "${key}"`))
    }
    if (entry === null) return Promise.resolve({ results: [] })

    return Promise.resolve({ results: [toResult(entry)] })
  }
}

// herbarium_form_system_test.rb's with_geocode_errors_on_failure
// reads this to surface a missing stub entry in the failure message
// -- NoTestConsoleNoise would otherwise strip the console.error in
// missing() below before anyone saw it.
function recordError(e) {
  window.__geocodeErrors = window.__geocodeErrors || []
  window.__geocodeErrors.push(
    JSON.stringify({ name: e && e.name, message: e && e.message })
  )
}

export class FakeElevationService {
  getElevationForLocations(request, callback) {
    const results = request.locations.map((point) => ({
      elevation: 100, location: point, resolution: 1
    }))
    callback(results, google.maps.ElevationStatus.OK)
  }
}

function missing(what) {
  const message = `google_maps_api_stub.js: no stub response for ${what} -- ` +
    "add one to REVERSE_GEOCODE/FORWARD_GEOCODE in " +
    "app/javascript/controllers/google_maps_api_stub.js"
  console.error(message)
  return new Error(message)
}
