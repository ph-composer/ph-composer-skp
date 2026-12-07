import { CATEGORIES, MAX_BODY_BYTES, validMailbox, validSubmission } from "./schema.mjs";
import { connectingIp, reserveDelivery } from "./rate_limit.mjs";
export { FeedbackRateLimit } from "./rate_limit.mjs";

const RESEND_URL = "https://api.resend.com/emails";
const RESEND_TIMEOUT_MS = 8_000;
const JSON_TYPE = /^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i;

function reply(status, payload, headers) {
  return Response.json(payload, { status, headers: { "Cache-Control": "no-store", ...headers } });
}

function refuse(status, code, headers) {
  return reply(status, { ok: false, code }, headers);
}

function discardBody(body) {
  // A producer can refuse cancellation. Its result does not affect the response.
  if (body) void body.cancel().catch(() => {});
}

async function readSubmission(request) {
  const length = request.headers.get("Content-Length");
  if (!request.body || (length !== null && (!/^\d+$/.test(length) || Number(length) > MAX_BODY_BYTES))) {
    discardBody(request.body);
    return null;
  }

  // Cap the bytes before decoding or parsing, including requests with no Content-Length.
  const bytes = new Uint8Array(MAX_BODY_BYTES);
  const reader = request.body.getReader();
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      if (value.byteLength > bytes.length - size) {
        discardBody(reader);
        return null;
      }
      bytes.set(value, size);
      size += value.byteLength;
    }
    const text = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(bytes.subarray(0, size));
    return JSON.parse(text);
  } catch {
    return null;
  } finally {
    reader.releaseLock();
  }
}

function diagnosticsAttachment(text) {
  const bytes = new TextEncoder().encode(text);
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return { filename: "ph-composer-diagnostics.txt", content: btoa(binary) };
}

function feedbackEmail(submission, env, id) {
  const { context, category, message, reply_to: replyTo, diagnostics } = submission;
  const categoryLabel = CATEGORIES.get(category);
  const text = [
    `Feedback ID: ${id}`,
    `Category: ${categoryLabel}`,
    `Version: ${context.version}`,
    `Build: ${context.build}`,
    ...(context.commit ? [`Commit: ${context.commit}`] : []),
    `Host: SketchUp ${context.sketchup} on ${context.platform} (Ruby ${context.ruby})`,
    `Supported host: ${context.supported_host ? "yes" : "no"}`,
    ...(context.active_tab ? [`Active tab: ${context.active_tab}`] : []),
    ...(context.incident ? [`Incident: ${context.incident}`] : []),
    "",
    "Message:",
    message,
  ].join("\n");
  return {
    from: env.FEEDBACK_FROM,
    to: [env.FEEDBACK_TO],
    subject: `[PH-Composer ${context.version} | ${categoryLabel}] Feedback`,
    text,
    ...(replyTo ? { reply_to: replyTo } : {}),
    ...(diagnostics === null ? {} : { attachments: [diagnosticsAttachment(diagnostics)] }),
  };
}

// Inject the outbound fetch for deterministic tests. The Worker always uses the fixed provider URL.
export async function handleFeedback(request, env, fetchProvider = fetch, providerTimeoutMs = RESEND_TIMEOUT_MS) {
  const url = new URL(request.url);
  if (url.pathname !== "/v1/submit" || url.search) return refuse(404, "not_found");
  if (request.method !== "POST") return refuse(405, "method_not_allowed", { Allow: "POST" });
  if (env.FEEDBACK_ENABLED !== "true" || !env.RESEND_API_KEY ||
      !validMailbox(env.FEEDBACK_FROM) || !validMailbox(env.FEEDBACK_TO)) return refuse(503, "unavailable");

  // SketchUp sends the target's own Origin. Native clients may also omit it.
  const origin = request.headers.get("Origin");
  if ((origin !== null && origin !== url.origin) || !JSON_TYPE.test(request.headers.get("Content-Type") ?? "") ||
      request.headers.has("Content-Encoding")) return refuse(400, "invalid_request");

  const ip = connectingIp(request);
  if (!ip) return refuse(503, "unavailable");
  const submission = await readSubmission(request);
  if (!validSubmission(submission)) return refuse(400, "invalid_request");

  try {
    const limit = await reserveDelivery(env.RATE_LIMITER, ip);
    if (limit.status === 429) {
      return refuse(429, "rate_limited", { "Retry-After": limit.headers.get("Retry-After") });
    }
    if (limit.status !== 204) return refuse(503, "unavailable");

    const id = `fb_${crypto.randomUUID().replaceAll("-", "").slice(0, 24)}`;
    const sent = await fetchProvider(RESEND_URL, {
      method: "POST",
      headers: { Authorization: `Bearer ${env.RESEND_API_KEY}`, "Content-Type": "application/json" },
      body: JSON.stringify(feedbackEmail(submission, env, id)),
      redirect: "manual",
      signal: AbortSignal.timeout(providerTimeoutMs),
    });
    discardBody(sent.body);
    return sent.ok ? reply(202, { ok: true, id }) : refuse(503, "unavailable");
  } catch {
    return refuse(503, "unavailable");
  }
}

export default {
  fetch(request, env) {
    return handleFeedback(request, env);
  },
};
