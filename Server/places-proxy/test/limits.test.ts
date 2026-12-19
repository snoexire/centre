import { runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { env } from "cloudflare:workers";
import { expect, it } from "vitest";
import { Limits } from "../src/limits";
import { at, google, id, ip, limits, lookup, post, seed, snapshot } from "./helpers";

const deviceKey = "dev:7accdafaab128bfc34efe5f6a46c9947d4d77cce6abfde2ce2d535499ab2e4a6";
const ipKey = "ip:5b3d274c2d7ad0f93e3261bdd92e1a1f1d3073c2e6799a9e657307441066d29b";
const success = { source: "google", places: [], total: 0 };

it.each(["HASH_SALT", "GOOGLE_PLACES_KEY"] as const)("skips Google when %s is empty", async key => {
  const response = await post({}, { ...env, [key]: "" });
  expect(response.status).toBe(200);
  expect(await response.json()).toEqual({ source: "apple", reason: "google_error" });
  expect(google).not.toHaveBeenCalled();
  expect(await snapshot()).toEqual({});
});

it("skips Google if the counter service is unavailable", async () => {
  const response = await post({}, {
    ...env,
    get LIMITS(): never { throw new Error("Unavailable"); },
  });
  expect(response.status).toBe(200);
  expect(await response.json()).toEqual({ source: "apple", reason: "google_error" });
  expect(google).not.toHaveBeenCalled();
});

it("stores just four counts under dated, salted keys", async () => {
  expect(await lookup()).toEqual(success);
  const entries = await snapshot();
  expect(entries).toEqual({
    "month:2030-06": 1, "day:2030-06-15": 1,
    [deviceKey + ":2030-06-15"]: 1, [ipKey + ":2030-06-15"]: 1,
  });
  expect(JSON.stringify(entries)).not.toContain(id);
  expect(JSON.stringify(entries)).not.toContain(ip);
});

it.each([
  ["device_limit", 20], ["ip_limit", 60], ["day_limit", 170],
] as const)("refuses the next request at %s without changing any counter", async (reason, cap) => {
  for (let i = 0; i < cap; i++) {
    const install = reason === "device_limit" ? id : crypto.randomUUID();
    const address = reason === "day_limit" ? "192.0.2." + (i + 1) : ip;
    expect(await lookup({ install, address })).toEqual(success);
  }
  const before = await snapshot();
  // Changing the case of a UUID must not give the same install a fresh allowance.
  expect(await lookup({ install: id.toUpperCase() })).toEqual({ source: "apple", reason });
  expect(await snapshot()).toEqual(before);
  expect(google).toHaveBeenCalledTimes(cap);
});

it("admits call 5,000 and blocks 5,001 even when they arrive together", async () => {
  await seed({ "month:2030-06": 4999 });
  const results = await Promise.all([lookup(), lookup()]);
  expect(results).toContainEqual(success);
  expect(results).toContainEqual({ source: "apple", reason: "month_limit" });
  expect(google).toHaveBeenCalledTimes(1);
  expect(Object.values(await snapshot()).sort()).toEqual([1, 1, 1, 5000]);
});

it("resets only the device and IP at HK midnight", async () => {
  at("2030-06-15T15:59:59Z");
  expect(await lookup()).toEqual(success);
  await seed({ [deviceKey + ":2030-06-15"]: 20, [ipKey + ":2030-06-15"]: 60 });
  at("2030-06-15T16:00:00Z");
  expect(await lookup()).toEqual(success);
  expect(await snapshot()).toEqual({
    "month:2030-06": 2, "day:2030-06-15": 2,
    [deviceKey + ":2030-06-15"]: 20, [ipKey + ":2030-06-15"]: 60,
    [deviceKey + ":2030-06-16"]: 1, [ipKey + ":2030-06-16"]: 1,
  });
});

it("charges 00:30 HK on the first to the previous Pacific month", async () => {
  at("2030-06-30T16:30:00Z");
  await seed({ "month:2030-06": 4999 });
  expect(await lookup()).toEqual(success);
  expect(await snapshot()).toEqual({
    "month:2030-06": 5000, "day:2030-06-30": 1,
    [deviceKey + ":2030-07-01"]: 1, [ipKey + ":2030-07-01"]: 1,
  });
  expect(await lookup()).toEqual({ source: "apple", reason: "month_limit" });
});

it.each([
  ["2030-07-01", "06:59:59", "07:00:00", "2030-06-30"],
  ["2031-01-01", "07:59:59", "08:00:00", "2030-12-31"],
])("resets both global limits at Pacific midnight on %s", async (day, before, after, yesterday) => {
  at(`${day}T${before}Z`);
  expect(await lookup()).toEqual(success);
  at(`${day}T${after}Z`);
  expect(await lookup()).toEqual(success);
  expect(await snapshot()).toEqual({
    ["month:" + yesterday.slice(0, 7)]: 1, ["day:" + yesterday]: 1,
    ["month:" + day.slice(0, 7)]: 1, ["day:" + day]: 1,
    [deviceKey + ":" + day]: 2, [ipKey + ":" + day]: 2,
  });
});

it("uses numeric overrides and defaults for missing or invalid settings", async () => {
  await seed({ "day:2030-06-15": 169 });
  await runInDurableObject(limits(), async (_, state) => {
    const changed = new Limits(state, { ...env, DAY_LIMIT: "invalid", MONTH_LIMIT: undefined });
    expect(await changed.reserve("a", "b")).toBeNull();
    expect(await changed.reserve("a", "b")).toBe("day_limit");
    const lower = new Limits(state, { ...env, MONTH_LIMIT: "1" });
    expect(await lower.reserve("a", "b")).toBe("month_limit");
  });
});

it("prunes old counters in batches at the local cutoffs and schedules tomorrow's alarm", async () => {
  at("2031-01-01T16:30:00Z");
  expect(await lookup()).toEqual(success);
  const keep = {
    ...await snapshot(), "month:2030-11": 1, "day:2030-12-30": 2,
    [deviceKey + ":2030-12-31"]: 3, [ipKey + ":2030-12-31"]: 4,
  };
  await seed({
    ...keep, "month:2030-10": 1, "day:2030-12-29": 1,
    [deviceKey + ":2030-12-30"]: 1, [ipKey + ":2030-12-30"]: 1,
  });
  for (let batch = 0; batch < 2; batch++) {
    await seed(Object.fromEntries(Array.from({ length: 80 }, (_, i) =>
      [`dev:${batch}-${i}:2030-12-29`, 1])));
  }
  expect(await runDurableObjectAlarm(limits())).toBe(true);
  expect(await snapshot()).toEqual(keep);
  const next = await runInDurableObject(limits(), (_, { storage }) => storage.getAlarm());
  expect(next).toBe(Date.parse("2031-01-02T16:30:00Z"));
});
