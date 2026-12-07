const BURST_MS = 15 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;
const BURST_LIMIT = 5;
const DAY_LIMIT = 20;
const TIMESTAMPS = "timestamps";
const RELAY_QUOTA = "/relay-wide";

export function connectingIp(request) {
  const value = request.headers.get("CF-Connecting-IP");
  if (!value || value.length > 45) return null;
  if (value.includes(":")) {
    if (!/^[0-9a-f:.]+$/i.test(value)) return null;
    try {
      return new URL(`http://[${value}]/`).hostname;
    } catch {
      return null;
    }
  }

  const octets = value.split(".");
  return octets.length === 4 && octets.every((octet) => /^(?:0|[1-9]\d{0,2})$/.test(octet) && Number(octet) <= 255)
    ? value : null;
}

function reserveQuota(namespace, objectName, pathname) {
  // Recreate the ID from its opaque string so the object receives no raw IP as its name or in its request.
  const id = namespace.idFromString(namespace.idFromName(objectName).toString());
  return namespace.get(id).fetch(`https://rate-limit.internal${pathname}`, { method: "POST" });
}

export async function reserveDelivery(namespace, ip) {
  const perIp = await reserveQuota(namespace, ip, "/");
  if (perIp.status !== 204) return perIp;
  return reserveQuota(namespace, RELAY_QUOTA, RELAY_QUOTA);
}

export class FeedbackRateLimit {
  constructor(state) {
    this.storage = state.storage;
  }

  async fetch(request) {
    // SQLite-backed synchronous storage leaves no await between the read, decision and write.
    const stored = this.storage.kv.get(TIMESTAMPS) ?? [];
    const now = Math.max(Date.now(), stored.at(-1) ?? 0);
    const recent = stored.filter((timestamp) => timestamp > now - DAY_MS);
    const relayWide = new URL(request.url).pathname === RELAY_QUOTA;
    const burst = relayWide ? [] : recent.filter((timestamp) => timestamp > now - BURST_MS);
    const burstWait = burst.length >= BURST_LIMIT ? burst[0] + BURST_MS - now : 0;
    const dailyWait = recent.length >= DAY_LIMIT ? recent[0] + DAY_MS - now : 0;
    const retryAfter = Math.ceil(Math.max(burstWait, dailyWait) / 1000);
    if (retryAfter > 0) return new Response(null, { status: 429, headers: { "Retry-After": String(retryAfter) } });

    recent.push(now);
    this.storage.kv.put(TIMESTAMPS, recent);
    await this.storage.setAlarm(recent[0] + DAY_MS);
    return new Response(null, { status: 204 });
  }

  async alarm() {
    const cutoff = Date.now() - DAY_MS;
    const recent = (this.storage.kv.get(TIMESTAMPS) ?? []).filter((timestamp) => timestamp > cutoff);
    if (recent.length === 0) {
      await this.storage.deleteAll();
    } else {
      this.storage.kv.put(TIMESTAMPS, recent);
      await this.storage.setAlarm(recent[0] + DAY_MS);
    }
  }
}
