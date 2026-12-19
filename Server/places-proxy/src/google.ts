export interface Nearby {
  lat: number;
  lng: number;
  radius: number;
}

// Ask only for places people pay at so toilets and offices don't use up the 20 results.
const includedTypes = [
  "restaurant", "cafe", "bakery", "bar", "coffee_shop", "fast_food_restaurant", "meal_takeaway", "food_court",
  "dessert_shop", "tea_house", "food_store", "store", "supermarket", "convenience_store", "grocery_store", "market",
  "shopping_mall", "department_store", "clothing_store", "electronics_store", "book_store", "pharmacy", "drugstore",
  "cell_phone_store", "hardware_store", "beauty_salon", "hair_salon", "nail_salon", "barber_shop", "spa", "massage",
  "gym", "movie_theater", "karaoke", "laundry", "doctor", "dentist", "dental_clinic", "medical_clinic",
  "physiotherapist", "chiropractor", "veterinary_care",
];

const excludedTypes = new Set([
  "atm", "gas_station", "locality", "political", "route",
  "parking", "parking_garage", "parking_lot", "park_and_ride",
  "transit", "transit_depot", "transit_station", "transit_stop",
  "bus_station", "bus_stop", "ferry_terminal", "light_rail_station",
  "subway_station", "taxi_stand", "train_station", "tram_stop",
  "bed_and_breakfast", "budget_japanese_inn", "campground", "camping_cabin",
  "cottage", "extended_stay_hotel", "farmstay", "guest_house", "hostel",
  "hotel", "inn", "japanese_inn", "lodging", "mobile_home_park", "motel",
  "private_guest_room", "resort_hotel", "rv_park",
]);

const fieldMask = "places.id,places.displayName,places.primaryType,places.location,places.shortFormattedAddress";

export function inRange(value: unknown, bound: number): value is number {
  return typeof value === "number" && Number.isFinite(value) && Math.abs(value) <= bound;
}

function metres(from: Nearby, lat: number, lng: number): number {
  const rad = Math.PI / 180;
  const a = Math.sin((lat - from.lat) * rad / 2) ** 2
    + Math.cos(from.lat * rad) * Math.cos(lat * rad) * Math.sin((lng - from.lng) * rad / 2) ** 2;
  return 2 * 6_371_000 * Math.asin(Math.sqrt(Math.min(1, a)));
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function cleanPlaces(data: unknown, from: Nearby) {
  if (!isObject(data) || !Array.isArray(data.places)) throw new Error("Invalid Places response");
  const places = [];
  for (const place of data.places) {
    if (!isObject(place)) throw new Error("Invalid place");
    const { id, displayName, primaryType: type, location, shortFormattedAddress: address } = place;
    if (displayName == null || (typeof type === "string" && excludedTypes.has(type))) continue;
    // Fake listings often give only a district, with no street number or comma.
    if (typeof address === "string" && !/[,，\p{Decimal_Number}]/u.test(address.trim())) continue;
    if (!isObject(displayName)) throw new Error("Invalid display name");
    if (displayName.text == null) continue;
    if (typeof displayName.text !== "string") throw new Error("Invalid name");
    const name = displayName.text.trim();
    if (!name) continue;
    if (typeof id !== "string" || !id || typeof type !== "string" || !type || !isObject(location)) {
      throw new Error("Invalid place fields");
    }
    const { latitude: lat, longitude: lng } = location;
    if (!inRange(lat, 90) || !inRange(lng, 180)) {
      throw new Error("Invalid location");
    }
    places.push({ id, name, type, lat, lng, distance: metres(from, lat, lng) });
  }
  // Google's own count, before filtering: tells the app a busy spot from a quiet one.
  const total = data.places.length;
  return { places: places.sort((a, b) => a.distance - b.distance).slice(0, 20), total };
}

export async function searchNearby(from: Nearby, key: string) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 5000);
  try {
    const response = await fetch("https://places.googleapis.com/v1/places:searchNearby", {
      method: "POST",
      // Workers need a flag for "error"; a redirect is a non-200 failure below.
      redirect: "manual",
      cache: "no-store",
      signal: controller.signal,
      headers: {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": key,
        "X-Goog-FieldMask": fieldMask,
      },
      body: JSON.stringify({
        locationRestriction: {
          circle: { center: { latitude: from.lat, longitude: from.lng }, radius: from.radius },
        },
        includedTypes,
        rankPreference: "DISTANCE",
        maxResultCount: 20,
        languageCode: "en",
      }),
    });
    if (response.status !== 200) throw new Error("Places request failed");
    return cleanPlaces(await response.json(), from);
  } finally {
    clearTimeout(timeout);
  }
}
