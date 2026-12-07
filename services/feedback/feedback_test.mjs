import assert from "node:assert/strict";
import { test } from "node:test";
import { FeedbackRateLimit, handleFeedback } from "./feedback.mjs";

const ORIGIN = "https://feedback.bldgtyp.com";
const SUBMIT_URL = `${ORIGIN}/v1/submit`;
const MINUTE = 60 * 1000;
const DAY = 24 * 60 * MINUTE;

function feedback(overrides = {}) {
  return {
    schema_version: 1,
    category: "bug",
    message: "Test feedback: café and a ✓",
    reply_to: "reader.name+feedback@example.com",
    context: {
      product: "PH-Composer",
      version: "0.2.0a1",
      build: "cfbaf049c43d",
      commit: "abc1234-dirty",
      sketchup: "26.1.188",
      platform: "macOS",
      ruby: "3.2.2",
      supported_host: true,
      active_tab: "assemblies",
      incident: "PHC-3FA9C1",
    },
    diagnostics: null,
    ...overrides,
  };
}

function request(body = JSON.stringify(feedback()), options = {}) {
  const headers = new Headers({ "Content-Type": "application/json", "CF-Connecting-IP": "192.0.2.1", Origin: ORIGIN });
  for (const [name, value] of Object.entries(options.headers ?? {})) {
    if (value === null) headers.delete(name);
    else headers.set(name, value);
  }
  return new Request(options.url ?? SUBMIT_URL, { method: options.method ?? "POST", headers, body, duplex: "half" });
}

function rateStorage() {
  const data = new Map();
  return {
    alarmAt: null,
    kv: {
      get: (key) => structuredClone(data.get(key)),
      put: (key, value) => data.set(key, structuredClone(value)),
    },
    async setAlarm(time) {
      this.alarmAt = time;
    },
    async deleteAll() {
      this.alarmAt = null;
      data.clear();
    },
  };
}

function harness(providerResponse = () => new Response('{"id":"provider-id"}')) {
  // The storage double preserves synchronous reads and writes. Workerd owns production serialization and persistence.
  const names = new Map();
  const objects = new Map();
  const delivered = [];
  const env = {
    FEEDBACK_ENABLED: "true",
    FEEDBACK_FROM: "feedback@ph-composer.com",
    FEEDBACK_TO: "phtools@bldgtyp.com",
    RESEND_API_KEY: "test-key",
    RATE_LIMITER: {
      idFromName(name) {
        if (!names.has(name)) names.set(name, `namespace-id-${names.size + 1}`);
        return { name, toString: () => names.get(name) };
      },
      idFromString(id) {
        return { id };
      },
      get({ id }) {
        if (!objects.has(id)) objects.set(id, new FeedbackRateLimit({ storage: rateStorage() }));
        return { fetch: (url, options) => objects.get(id).fetch(new Request(url, options)) };
      },
    },
  };
  return {
    delivered,
    env,
    send(input, timeout) {
      return handleFeedback(input, env, async (url, init) => {
        delivered.push({ url, init, email: JSON.parse(init.body) });
        return providerResponse(url, init);
      }, timeout);
    },
  };
}

test("accepts SketchUp's same-origin request and delivers a server-addressed plain-text email", async () => {
  const relay = harness();
  const response = await relay.send(request());
  assert.equal(response.status, 202);
  assert.equal(response.headers.get("Cache-Control"), "no-store");
  const result = await response.json();
  assert.deepEqual(Object.keys(result).sort(), ["id", "ok"]);
  assert.equal(result.ok, true);
  assert.match(result.id, /^fb_[a-f0-9]{24}$/);

  const [{ url, init, email }] = relay.delivered;
  assert.equal(url, "https://api.resend.com/emails");
  assert.equal(init.method, "POST");
  assert.equal(init.redirect, "manual");
  assert.equal(init.headers.Authorization, "Bearer test-key");
  assert.deepEqual(email.to, ["phtools@bldgtyp.com"]);
  assert.equal(email.from, "feedback@ph-composer.com");
  assert.equal(email.subject, "[PH-Composer 0.2.0a1 | Bug] Feedback");
  assert.equal(email.reply_to, feedback().reply_to);
  assert.deepEqual(Object.keys(email).sort(), ["from", "reply_to", "subject", "text", "to"]);
  assert.deepEqual(email.text.split("\n"), [
    `Feedback ID: ${result.id}`, "Category: Bug", "Version: 0.2.0a1", "Build: cfbaf049c43d", "Commit: abc1234-dirty",
    "Host: SketchUp 26.1.188 on macOS (Ruby 3.2.2)", "Supported host: yes", "Active tab: assemblies",
    "Incident: PHC-3FA9C1", "", "Message:", feedback().message,
  ]);
});

test("attaches the exact UTF-8 diagnostics bytes, with no reply-to when omitted", async () => {
  const diagnostics = "Sanitized capture — café ✓ 🏠\r\nsecond line\n";
  const payload = feedback({ diagnostics });
  delete payload.reply_to;
  const relay = harness();
  const response = await relay.send(request(JSON.stringify(payload), { headers: { Origin: null } }));
  assert.equal(response.status, 202);
  const { email } = relay.delivered[0];
  assert.equal(Object.hasOwn(email, "reply_to"), false);
  assert.equal(email.attachments[0].filename, "ph-composer-diagnostics.txt");
  assert.deepEqual(Buffer.from(email.attachments[0].content, "base64"), Buffer.from(diagnostics));
  assert.equal(email.text.includes(diagnostics), false);
});

test("accepts the current development build, optional context, and 10,000 Unicode code points", async () => {
  const relay = harness();
  const context = { ...feedback().context, build: "development", commit: null, active_tab: null };
  delete context.incident;
  const response = await relay.send(request(JSON.stringify(feedback({ message: "🏠".repeat(10_000), context }))));
  assert.equal(response.status, 202);
  assert.equal(relay.delivered[0].email.text.includes("Commit:"), false);
  assert.equal(relay.delivered[0].email.text.includes("Active tab:"), false);
});

test("rejects malformed JSON or UTF-8, wrong types, undeclared data and invalid text without delivery", async () => {
  const inputs = [
    "{",
    new Uint8Array([0xff]),
    JSON.stringify([]),
    JSON.stringify(feedback({ schema_version: "1" })),
    JSON.stringify(feedback({ category: "unsupported" })),
    JSON.stringify(feedback({ message: " \n\t" })),
    JSON.stringify(feedback({ message: "🏠".repeat(10_001) })),
    JSON.stringify(feedback({ message: "\ud800" })),
    JSON.stringify(feedback({ diagnostics: ["report"] })),
    JSON.stringify(feedback({ diagnostics: "" })),
    JSON.stringify(feedback({ context: { ...feedback().context, supported_host: "true" } })),
    JSON.stringify(feedback({ context: { ...feedback().context, active_tab: "custom" } })),
    JSON.stringify(feedback({ context: { ...feedback().context, version: "0.2.0\n" } })),
    JSON.stringify(feedback({ context: { ...feedback().context, model_name: "Confidential Model" } })),
    JSON.stringify(feedback({ to: "other@example.com" })),
  ];
  const relay = harness();
  for (const input of inputs) {
    const response = await relay.send(request(input));
    assert.equal(response.status, 400);
    assert.deepEqual(await response.json(), { ok: false, code: "invalid_request" });
  }
  assert.equal(relay.delivered.length, 0);
});

test("requires a bare single Reply-To and refuses either CR or LF", async () => {
  const relay = harness();
  for (const reply_to of ["reader@example.com\r", "reader@example.com\n", "Reader <reader@example.com>",
    "reader@example.com,other@example.com", ["reader@example.com"]]) {
    const response = await relay.send(request(JSON.stringify(feedback({ reply_to }))));
    assert.equal(response.status, 400);
  }
  assert.equal(relay.delivered.length, 0);
});

test("checks the UTF-8 diagnostics bytes at the 256 KiB boundary", async () => {
  const relay = harness();
  const diagnostics = "é".repeat(128 * 1024);
  let response = await relay.send(request(JSON.stringify(feedback({ diagnostics }))));
  assert.equal(response.status, 202);
  assert.equal(Buffer.from(relay.delivered[0].email.attachments[0].content, "base64").length, 256 * 1024);
  response = await relay.send(request(JSON.stringify(feedback({ diagnostics: `${diagnostics}a` }))));
  assert.equal(response.status, 400);
  assert.equal(relay.delivered.length, 1);
});

test("bounds the streamed body before parsing with or without Content-Length", async () => {
  const relay = harness();
  const cap = 320 * 1024;
  const validJson = JSON.stringify(feedback());
  const atLimit = validJson + " ".repeat(cap - Buffer.byteLength(validJson));
  assert.equal((await relay.send(request(atLimit))).status, 202);
  assert.equal((await relay.send(request(validJson, { headers: { "Content-Length": String(cap + 1) } }))).status, 400);

  let canceled = false;
  const oversized = new ReadableStream({
    start(controller) {
      const encoder = new TextEncoder();
      controller.enqueue(encoder.encode(atLimit));
      controller.enqueue(encoder.encode(" "));
      // Stay open to prove the Worker can refuse before EOF and stop reading.
    },
    cancel() {
      canceled = true;
    },
  });
  assert.equal((await relay.send(request(oversized))).status, 400);
  assert.equal(canceled, true);
  assert.equal(relay.delivered.length, 1);
});

test("rejects other routes, browser CORS preflights and incompatible representation headers", async () => {
  const relay = harness();
  assert.equal((await relay.send(request(undefined, { url: `${ORIGIN}/` }))).status, 404);
  const preflight = await relay.send(request(null, { method: "OPTIONS" }));
  assert.equal(preflight.status, 405);
  assert.equal(preflight.headers.get("Allow"), "POST");
  assert.equal(preflight.headers.get("Access-Control-Allow-Origin"), null);
  for (const headers of [{ Origin: "https://example.com" }, { "Content-Type": "text/plain" },
    { "Content-Type": "application/json;charset=iso-8859-1" }, { "Content-Encoding": "gzip" }]) {
    assert.equal((await relay.send(request(undefined, { headers }))).status, 400);
  }
  assert.equal(relay.delivered.length, 0);
});

test("disabled or misconfigured relay and untrusted or unavailable quota state fail closed", async () => {
  const relay = harness();
  relay.env.FEEDBACK_ENABLED = "false";
  const disabled = await relay.send(request("{"));
  assert.equal(disabled.status, 503);
  assert.deepEqual(await disabled.json(), { ok: false, code: "unavailable" });
  relay.env.FEEDBACK_ENABLED = "true";
  const headers = { "CF-Connecting-IP": null, "X-Forwarded-For": "192.0.2.1" };
  assert.equal((await relay.send(request(undefined, { headers }))).status, 503);
  assert.equal((await relay.send(request(undefined, { headers: { "CF-Connecting-IP": "192.0.2.256" } }))).status, 503);
  const limiter = relay.env.RATE_LIMITER;
  delete relay.env.RATE_LIMITER;
  assert.equal((await relay.send(request())).status, 503);
  relay.env.RATE_LIMITER = limiter;
  delete relay.env.RESEND_API_KEY;
  assert.equal((await relay.send(request())).status, 503);
  assert.equal(relay.delivered.length, 0);
});

test("concurrent delivery attempts share the per-IP burst limit and keep separate successful IDs", async () => {
  const relay = harness();
  const runs = Array.from({ length: 12 }, (_, position) => relay.send(request(undefined, {
    headers: { "CF-Connecting-IP": position % 2 ? "2001:db8::1" : "2001:0DB8:0:0:0:0:0:1" },
  })));
  const responses = await Promise.all(runs);
  const accepted = responses.filter(({ status }) => status === 202);
  const limited = responses.filter(({ status }) => status === 429);
  assert.equal(accepted.length, 5);
  assert.equal(limited.length, 7);
  assert.equal(new Set(await Promise.all(accepted.map(async (response) => (await response.json()).id))).size, 5);
  assert.equal(limited.every((response) => Number(response.headers.get("Retry-After")) > 0), true);
  assert.equal((await relay.send(request())).status, 202);
  assert.equal(relay.delivered.length, 6);
});

test("IPs share twenty daily slots and relay-wide denials still consume IP slots", async (t) => {
  let now = 3 * DAY;
  t.mock.method(Date, "now", () => now);
  const relay = harness();
  const sendFrom = (address) => relay.send(request(undefined, {
    headers: { "CF-Connecting-IP": `192.0.2.${address}` },
  }));
  assert.equal((await sendFrom(1)).status, 202);

  now += MINUTE;
  const addresses = Array.from({ length: 24 }, (_, index) => index + 2);
  const responses = await Promise.all(addresses.map(sendFrom));
  assert.equal(responses.filter(({ status }) => status === 202).length, 19);
  assert.equal(responses.filter(({ status }) => status === 429).length, 5);
  assert.equal(relay.delivered.length, 20);

  const limitedIndex = responses.findIndex(({ status }) => status === 429);
  const limitedAddress = addresses[limitedIndex];
  const globalWait = String((DAY - MINUTE) / 1000);
  assert.equal(responses[limitedIndex].headers.get("Retry-After"), globalWait);
  for (let remaining = 4; remaining > 0; remaining -= 1) {
    const response = await sendFrom(limitedAddress);
    assert.equal(response.status, 429);
    assert.equal(response.headers.get("Retry-After"), globalWait);
  }
  assert.equal((await sendFrom(limitedAddress)).headers.get("Retry-After"), "900");

  now = 4 * DAY - 1;
  const stillLimited = await sendFrom(30);
  assert.equal(stillLimited.status, 429);
  assert.equal(stillLimited.headers.get("Retry-After"), "1");
  now = 4 * DAY;
  const atBoundary = await Promise.all([sendFrom(31), sendFrom(32)]);
  assert.deepEqual(atBoundary.map(({ status }) => status).sort(), [202, 429]);
  assert.equal(atBoundary.find(({ status }) => status === 429).headers.get("Retry-After"), "60");
  assert.equal(relay.delivered.length, 21);
});

test("failure to reserve the relay-wide quota fails closed before delivery", async () => {
  const relay = harness();
  const binding = relay.env.RATE_LIMITER;
  const get = binding.get.bind(binding);
  let quotaChecks = 0;
  binding.get = (id) => {
    quotaChecks += 1;
    if (quotaChecks === 2) throw new Error("Quota unavailable");
    return get(id);
  };
  const response = await relay.send(request());
  assert.equal(response.status, 503);
  assert.equal(quotaChecks, 2);
  assert.equal(relay.delivered.length, 0);
});

test("rolling windows allow boundary timestamps and remove old quota data even without another request", async (t) => {
  let now = 3 * DAY;
  t.mock.method(Date, "now", () => now);
  const storage = rateStorage();
  const limiter = new FeedbackRateLimit({ storage });
  const reservation = new Request("https://rate-limit.internal/", { method: "POST" });
  for (let minute = 0; minute < 60; minute += 15) {
    now = 3 * DAY + minute * MINUTE;
    for (let count = 0; count < 5; count += 1) assert.equal((await limiter.fetch(reservation)).status, 204);
    const burst = await limiter.fetch(reservation);
    assert.equal(burst.status, 429);
    const wait = minute === 45 ? (DAY - 45 * MINUTE) / 1000 : 15 * 60;
    assert.equal(burst.headers.get("Retry-After"), String(wait));
  }
  assert.equal(storage.kv.get("timestamps").length, 20);
  assert.equal(storage.alarmAt, 4 * DAY);

  now = 4 * DAY - 1;
  assert.equal((await new FeedbackRateLimit({ storage }).fetch(reservation)).status, 429);
  now = 4 * DAY;
  await limiter.alarm();
  assert.equal(storage.kv.get("timestamps").length, 15);
  assert.equal(storage.alarmAt, 4 * DAY + 15 * MINUTE);
  assert.equal((await limiter.fetch(reservation)).status, 204);
  now = 5 * DAY;
  await limiter.alarm();
  assert.equal(storage.kv.get("timestamps"), undefined);
  assert.equal(storage.alarmAt, null);
});

test("provider HTTP refusals, exceptions and timeout return a generic retryable response", async () => {
  for (const provider of [
    () => Response.redirect("https://example.com"),
    () => new Response("private provider details", { status: 429 }),
    () => { throw new Error("private provider details"); },
    (_url, { signal }) => new Promise((_resolve, reject) => {
      signal.addEventListener("abort", () => reject(signal.reason), { once: true });
    }),
  ]) {
    const relay = harness(provider);
    // Node's AbortSignal timer does not keep the test process alive on its own.
    const timer = setTimeout(() => {}, 1_000);
    try {
      const response = await relay.send(request(), 10);
      assert.equal(response.status, 503);
      assert.deepEqual(await response.json(), { ok: false, code: "unavailable" });
      assert.equal(relay.delivered.length, 1);
    } finally {
      clearTimeout(timer);
    }
  }
});
