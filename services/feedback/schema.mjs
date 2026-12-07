export const MAX_BODY_BYTES = 320 * 1024;
const MAX_DIAGNOSTICS_BYTES = 256 * 1024;
const MAX_MESSAGE_LENGTH = 10_000;
const REQUIRED_FIELDS = ["schema_version", "category", "message", "context", "diagnostics"];
const REQUIRED_CONTEXT = ["product", "version", "build", "commit", "sketchup", "platform", "ruby", "supported_host"];
const ACTIVE_TABS = new Set([
  "climate", "overview", "programs", "assemblies", "windows", "thermal_bridges", "mechanical", "library", "export",
  "setup",
]);
export const CATEGORIES = new Map([
  ["general", "General"], ["bug", "Bug"], ["idea", "Idea"], ["question", "Question"],
]);

const VERSION = /^\d+\.\d+\.\d+[a-z0-9_.+-]*$/i;
const HOST_VERSION = /^\d+(?:\.\d+){1,3}$/;
const BUILD = /^(?:[0-9a-f]{12}|development|unavailable|\d{4}-\d{2}-\d{2})$/;
const COMMIT = /^[0-9a-f]{7,40}(?:-dirty)?$/;
const INCIDENT = /^PHC-[0-9A-F]{6}$/;

const EMAIL_ATOM = /^[a-z0-9!#$%&'*+/=?^_`{|}~-]+$/i;
const DOMAIN_LABEL = /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i;

export function validMailbox(value) {
  if (typeof value !== "string" || value.length > 254 || /[\r\n]/.test(value)) return false;
  const parts = value.split("@");
  if (parts.length !== 2) return false;
  const [local, domain] = parts;
  const domainLabels = domain.split(".");
  return local.length <= 64 && local.split(".").every((part) => EMAIL_ATOM.test(part)) &&
    domainLabels.length >= 2 && domainLabels.every((label) => DOMAIN_LABEL.test(label));
}

function hasFields(value, required, optional) {
  return value !== null && typeof value === "object" && !Array.isArray(value) &&
    required.every((key) => Object.hasOwn(value, key)) &&
    Object.keys(value).every((key) => required.includes(key) || optional.includes(key));
}

function matches(value, maxLength, pattern) {
  return typeof value === "string" && value.length <= maxLength && pattern.test(value);
}

function validContext(context) {
  return hasFields(context, REQUIRED_CONTEXT, ["active_tab", "incident"]) &&
    context.product === "PH-Composer" && matches(context.version, 32, VERSION) && matches(context.build, 12, BUILD) &&
    (context.commit === null || matches(context.commit, 46, COMMIT)) &&
    matches(context.sketchup, 32, HOST_VERSION) && matches(context.ruby, 32, HOST_VERSION) &&
    (context.platform === "macOS" || context.platform === "Windows") && typeof context.supported_host === "boolean" &&
    (context.active_tab == null || ACTIVE_TABS.has(context.active_tab)) &&
    (context.incident == null || matches(context.incident, 10, INCIDENT));
}

export function validSubmission(value) {
  if (!hasFields(value, REQUIRED_FIELDS, ["reply_to"]) || value.schema_version !== 1 ||
      !CATEGORIES.has(value.category) || !validContext(value.context)) return false;

  const { message, reply_to: replyTo, diagnostics } = value;
  // With the Unicode flag the surrogate range only matches unpaired surrogates.
  const invalidText = /[\u0000\uD800-\uDFFF]/u;
  if (typeof message !== "string" || !message.trim() || message.length > MAX_MESSAGE_LENGTH * 2 ||
      [...message].length > MAX_MESSAGE_LENGTH || invalidText.test(message)) return false;
  if (replyTo != null && !validMailbox(replyTo)) return false;
  return diagnostics === null || (typeof diagnostics === "string" && diagnostics.length > 0 &&
    diagnostics.length <= MAX_DIAGNOSTICS_BYTES && !invalidText.test(diagnostics) &&
    new TextEncoder().encode(diagnostics).byteLength <= MAX_DIAGNOSTICS_BYTES);
}
