import { DurableObject } from "cloudflare:workers";

declare global {
  namespace Cloudflare {
    interface Env {
      LIMITS: DurableObjectNamespace<Limits>;
      GOOGLE_PLACES_KEY?: string;
      HASH_SALT?: string;
      MONTH_LIMIT?: string;
      DAY_LIMIT?: string;
      DEVICE_DAY_LIMIT?: string;
      IP_DAY_LIMIT?: string;
    }
  }
}

const dayMs = 86_400_000;
const pacific = new Intl.DateTimeFormat("sv-SE", {
  timeZone: "America/Los_Angeles", year: "numeric", month: "2-digit", day: "2-digit",
});

function dates(now: number) {
  return {
    pacificDay: pacific.format(now),
    hongKongDay: new Date(now + 8 * 3_600_000).toISOString().slice(0, 10),
  };
}

function limit(value: string | undefined, fallback: number): number {
  const n = Number(value);
  return value?.trim() && Number.isSafeInteger(n) && n >= 0 ? n : fallback;
}

type Reason = "month_limit" | "day_limit" | "device_limit" | "ip_limit";

export class Limits extends DurableObject {
  async reserve(deviceHash: string, ipHash: string): Promise<Reason | null> {
    return this.ctx.storage.transaction(async tx => {
      const now = Date.now();
      const { pacificDay, hongKongDay } = dates(now);
      const counters: [string, number, Reason][] = [
        [`month:${pacificDay.slice(0, 7)}`, limit(this.env.MONTH_LIMIT, 5000), "month_limit"],
        [`day:${pacificDay}`, limit(this.env.DAY_LIMIT, 170), "day_limit"],
        [`dev:${deviceHash}:${hongKongDay}`, limit(this.env.DEVICE_DAY_LIMIT, 20), "device_limit"],
        [`ip:${ipHash}:${hongKongDay}`, limit(this.env.IP_DAY_LIMIT, 60), "ip_limit"],
      ];
      const counts = await tx.get<number>(counters.map(([key]) => key));
      const updates: Record<string, number> = {};
      for (const [key, max, reason] of counters) {
        const count = counts.get(key) ?? 0;
        if (count >= max) return reason;
        updates[key] = count + 1;
      }
      await tx.put(updates);
      if (await tx.getAlarm() === null) await tx.setAlarm(now + dayMs);
      return null;
    });
  }

  async alarm(): Promise<void> {
    const now = Date.now();
    const { pacificDay, hongKongDay } = dates(now);
    // Subtract calendar days from the local dates, even across DST changes.
    const twoDaysAgo = (day: string) => new Date(Date.parse(day) - 2 * dayMs).toISOString().slice(0, 10);
    const globalCutoff = twoDaysAgo(pacificDay);
    const localCutoff = twoDaysAgo(hongKongDay);
    const month = new Date(pacificDay);
    month.setUTCMonth(month.getUTCMonth() - 2, 1);
    const monthCutoff = month.toISOString().slice(0, 7);

    const storage = this.ctx.storage;
    const keys = await storage.list<number>();
    const expired = [...keys.keys()].filter(key => {
      if (key.startsWith("month:")) return key.slice(-7) < monthCutoff;
      return key.slice(-10) < (key.startsWith("day:") ? globalCutoff : localCutoff);
    });
    // A single storage delete accepts up to 128 keys.
    for (let i = 0; i < expired.length; i += 128) {
      await storage.delete(expired.slice(i, i + 128));
    }
    await storage.setAlarm(now + dayMs);
  }
}
