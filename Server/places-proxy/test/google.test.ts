import { expect, it, vi } from "vitest";
import { google, id, ip, location, lookup, post, snapshot } from "./helpers";

it.each([[5, 25], [80, 80], [500, 100]])(
  "sends only the specified Google request, clamping %i m to %i m", async (radius, expected) => {
    const body = JSON.stringify({ lat: -33.87, lng: 151.21, radius, extra: id });
    const response = await post({ body });
    expect(response.status).toBe(200);
    expect(response.headers.get("Cache-Control")).toBe("no-store");
    expect(google).toHaveBeenCalledTimes(1);
    const [url, init] = google.mock.calls[0];
    expect(url).toBe("https://places.googleapis.com/v1/places:searchNearby");
    expect(init?.method).toBe("POST");
    expect(init?.redirect).toBe("manual");
    expect(init?.cache).toBe("no-store");
    expect(Object.fromEntries(new Headers(init?.headers))).toEqual({
      "content-type": "application/json",
      "x-goog-api-key": "test-only",
      "x-goog-fieldmask": "places.id,places.displayName,places.primaryType,places.location,places.shortFormattedAddress",
    });
    expect(JSON.parse(String(init?.body))).toEqual({
      locationRestriction: {
        circle: { center: { latitude: -33.87, longitude: 151.21 }, radius: expected },
      },
      includedTypes: [
        "restaurant", "cafe", "bakery", "bar", "coffee_shop", "fast_food_restaurant", "meal_takeaway", "food_court",
        "dessert_shop", "tea_house", "food_store", "store", "supermarket", "convenience_store", "grocery_store", "market",
        "shopping_mall", "department_store", "clothing_store", "electronics_store", "book_store", "pharmacy", "drugstore",
        "cell_phone_store", "hardware_store", "beauty_salon", "hair_salon", "nail_salon", "barber_shop", "spa", "massage",
        "gym", "movie_theater", "karaoke", "laundry", "doctor", "dentist", "dental_clinic", "medical_clinic",
        "physiotherapist", "chiropractor", "veterinary_care",
      ],
      rankPreference: "DISTANCE", maxResultCount: 20, languageCode: "en",
    });
    const sent = JSON.stringify([url, init]);
    expect(sent).not.toContain("regionCode");
    expect(sent).not.toContain(id);
    expect(sent).not.toContain(ip);
  },
);

function place(id: string, lat: number, primaryType = "cafe") {
  return {
    id, displayName: { text: " " + id + " ", languageCode: "en" }, primaryType,
    location: { latitude: lat, longitude: location.lng }, extra: "discarded",
  };
}

it("returns only clean fields, nearest first, with distances in metres", async () => {
  google.mockResolvedValueOnce(Response.json({ places: [
    place("Far", 22.3005), place("Near", 22.3001), place("Here", 22.3),
  ] }));
  expect(await lookup()).toEqual({ source: "google", places: [
    { id: "Here", name: "Here", type: "cafe", lat: 22.3, lng: 114.17, distance: 0 },
    { id: "Near", name: "Near", type: "cafe", lat: 22.3001, lng: 114.17, distance: expect.closeTo(11.12, 2) },
    { id: "Far", name: "Far", type: "cafe", lat: 22.3005, lng: 114.17, distance: expect.closeTo(55.60, 2) },
  ], total: 3 });
});

it("drops nameless places and excluded primary types", async () => {
  const excluded = [
    "atm", "transit", "transit_station", "parking", "route", "locality", "political",
    "bus_station", "subway_station", "gas_station", "lodging", "hotel", "hostel", "guest_house",
  ];
  google.mockResolvedValueOnce(Response.json({ places: [
    ...excluded.map(type => place(type, 22.3, type)),
    { id: "missing" }, { displayName: {} }, place("", 22.3),
    place("Shop", 22.3, "store"),
  ] }));
  expect(await lookup()).toEqual({ source: "google", places: [
    { id: "Shop", name: "Shop", type: "store", lat: 22.3, lng: 114.17, distance: 0 },
  ], total: excluded.length + 4 });
});

it.each([
  ["Mong Kok", false],
  ["Joypur kenduguri", false],
  ["   ", false],
  ["194 Apliu Street", true],
  ["Chung Chi College, Ma Liu Shui", true],
  ["崇基學院，馬料水", true],
  ["9/F 旺角", true],
  ["旺角９樓", true],
  [undefined, true],
])("filters short address %j without returning it to the app", async (shortFormattedAddress, keep) => {
  google.mockResolvedValueOnce(Response.json({ places: [
    { ...place("Shop", 22.3), shortFormattedAddress },
  ] }));
  expect(await lookup()).toEqual({ source: "google", places: keep ? [
    { id: "Shop", name: "Shop", type: "cafe", lat: 22.3, lng: 114.17, distance: 0 },
  ] : [], total: 1 });
});

it("keeps the closest twenty even if Google returns more", async () => {
  const places = Array.from({ length: 22 }, (_, i) => place(String(i), 22.3 + i / 100_000));
  google.mockResolvedValueOnce(Response.json({ places: places.reverse() }));
  const result = await (await post()).json<{ places: { id: string }[]; total: number }>();
  expect(result.places.map(p => p.id)).toEqual(Array.from({ length: 20 }, (_, i) => String(i)));
  expect(result.total).toBe(22);
});

async function expectCountedError(response: Response) {
  expect(response.status).toBe(200);
  expect(await response.json()).toEqual({ source: "apple", reason: "google_error" });
  expect(google).toHaveBeenCalledTimes(1);
  expect(Object.values(await snapshot())).toEqual([1, 1, 1, 1]);
}

it.each([201, 403, 429, 500])("counts Google HTTP %i without retrying", async status => {
  google.mockResolvedValueOnce(new Response(null, { status }));
  await expectCountedError(await post());
});

it.each([
  ["invalid JSON", "{"],
  ["no places array", "{}"],
  ["wrong array type", '{"places":"invalid"}'],
  ["invalid place", '{"places":[null]}'],
  ["missing coordinates", '{"places":[{"id":"shop","primaryType":"store","displayName":{"text":"A"}}]}'],
])("counts a response with %s as a Google error", async (_, body) => {
  google.mockResolvedValueOnce(new Response(body));
  await expectCountedError(await post());
});

it("counts a network failure once", async () => {
  google.mockRejectedValueOnce(new Error("Offline"));
  await expectCountedError(await post());
});

it("aborts a slow request at five seconds and counts it once", async () => {
  vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
  try {
    const started = new Promise<void>(resolve => {
      google.mockImplementationOnce((_, init) => new Promise<Response>((_, reject) => {
        init?.signal?.addEventListener("abort", () => reject(new Error("Aborted")));
        resolve();
      }));
    });
    const pending = post();
    await started;
    const signal = google.mock.calls[0][1]?.signal;
    vi.advanceTimersByTime(4999);
    expect(signal?.aborted).toBe(false);
    vi.advanceTimersByTime(1);
    expect(signal?.aborted).toBe(true);
    await expectCountedError(await pending);
  } finally {
    vi.useRealTimers();
  }
});
