import { expect, it } from "vitest";
import { google, location, lookup, post, snapshot } from "./helpers";

it.each([
  ["malformed JSON", "{"],
  ["non-object", "null"],
  ["missing radius", '{"lat":22.3,"lng":114.17}'],
  ["string radius", JSON.stringify({ ...location, radius: "50" })],
  ["infinite radius", '{"lat":22.3,"lng":114.17,"radius":1e999}'],
  ["non-numeric latitude", JSON.stringify({ ...location, lat: "22.3" })],
  ["missing longitude", '{"lat":22.3,"radius":50}'],
  ["latitude 91", JSON.stringify({ ...location, lat: 91 })],
  ["latitude -91", JSON.stringify({ ...location, lat: -91 })],
  ["longitude 181", JSON.stringify({ ...location, lng: 181 })],
  ["longitude -181", JSON.stringify({ ...location, lng: -181 })],
  ["infinite latitude", '{"lat":1e999,"lng":0,"radius":50}'],
  ["infinite longitude", '{"lat":0,"lng":-1e999,"radius":50}'],
  ["exactly 1 KiB", JSON.stringify(location).padEnd(1024)],
  ["more than 1 KiB", JSON.stringify(location).padEnd(1025)],
])("rejects %s before counting", async (_, body) => {
  const response = await post({ body });
  expect(response.status).toBe(400);
  expect(await response.json()).toEqual({ error: "bad_request" });
  expect(await snapshot()).toEqual({});
  expect(google).not.toHaveBeenCalled();
});

it("bounds streamed UTF-8 bytes without relying on a length header", async () => {
  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      const encoder = new TextEncoder();
      controller.enqueue(encoder.encode('{"extra":"' + "港".repeat(200)));
      controller.enqueue(encoder.encode("港".repeat(200) + '",' + JSON.stringify(location).slice(1)));
      controller.close();
    },
  });
  expect((await post({ body })).status).toBe(400);
  expect(google).not.toHaveBeenCalled();
});

it.each([null, "", "not-a-uuid", "12345678-1234-4abc-9abc-zzzzzzzzzzzz"])(
  "rejects invalid install header %s", async install => {
    const response = await post({ install });
    expect(response.status).toBe(400);
    expect(await response.json()).toEqual({ error: "bad_request" });
    expect(google).not.toHaveBeenCalled();
    expect(await snapshot()).toEqual({});
  },
);

it.each([
  ["GET", "/v1/nearby"], ["PUT", "/v1/nearby"], ["POST", "/v1/details"],
])("returns 404 for %s %s", async (method, path) => {
  expect((await post({ method, path })).status).toBe(404);
  expect(google).not.toHaveBeenCalled();
});

it.each([
  ["Sydney", -33.87, 151.21],
  ["New York", 40.71, -74.01],
  ["zero coordinates", 0, 0],
  ["positive endpoints", 90, 180],
  ["negative endpoints", -90, -180],
])("accepts %s", async (_, lat, lng) => {
  const body = JSON.stringify({ ...location, lat, lng }).padEnd(1023);
  expect(await lookup({ body })).toEqual({ source: "google", places: [], total: 0 });
  expect(google).toHaveBeenCalledTimes(1);
});
