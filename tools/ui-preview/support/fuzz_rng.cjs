/* Deterministic PRNG and CLI/env config helpers for tools/ui-preview/fuzz_checks.cjs.
   Lives under support/ (outside the ui-checks glob) so unit tests can verify seed determinism offline. */
"use strict";

const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const DEFAULT_SEED = 20261218;
const DEFAULT_STEPS = 35;
const DEFAULT_FIXTURES = ["rich", "empty"];
const DEFAULT_SIZES = [[1280, 800], [360, 520]];
const FIXTURES_PATH = path.resolve(__dirname, "..", "fixtures.js");

function loadFixtureNames() {
  const context = { window: undefined };
  context.globalThis = context;
  vm.runInNewContext(fs.readFileSync(FIXTURES_PATH, "utf8"), context, { filename: FIXTURES_PATH });
  return context.PhComposerPreviewFixtures.names.slice();
}

function normalizeSeed(raw) {
  if (raw === undefined || raw === null || String(raw).trim() === "") return DEFAULT_SEED;
  if (String(raw).trim().toLowerCase() === "random") return ((Date.now() ^ (process.pid * 2654435761)) >>> 0) || 1;
  const parsed = Number(raw);
  if (!Number.isInteger(parsed) || parsed < 0 || parsed > 0xffffffff) {
    throw new Error(`fuzz_checks: UI_FUZZ_SEED must be a 32-bit unsigned integer or "random"; got ${raw}`);
  }
  return parsed >>> 0;
}

function createRng(seed) {
  let state = seed >>> 0;
  function next() {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  }
  return {
    next,
    int(max) { return Math.floor(next() * max); },
    pick(list) { return list.length ? list[Math.floor(next() * list.length)] : null; }
  };
}

function parseSizes(raw, allSizes) {
  const text = String(raw || "").trim();
  if (!text) return DEFAULT_SIZES.slice();
  if (text.toLowerCase() === "all") return allSizes.slice();
  return text.split(/\s+/).filter(Boolean).map(token => {
    const match = /^(\d+)x(\d+)$/.exec(token);
    if (!match) throw new Error(`fuzz_checks: invalid UI_FUZZ_SIZES entry "${token}" (expected WxH)`);
    return [Number(match[1]), Number(match[2])];
  });
}

function parseConfig(env, allSizes, knownFixtures = loadFixtureNames()) {
  const seed = normalizeSeed(env.UI_FUZZ_SEED);
  const steps = env.UI_FUZZ_STEPS ? Number(env.UI_FUZZ_STEPS) : DEFAULT_STEPS;
  if (!Number.isInteger(steps) || steps < 1) {
    throw new Error(`fuzz_checks: UI_FUZZ_STEPS must be a positive integer; got ${env.UI_FUZZ_STEPS}`);
  }
  const fixtures = (env.UI_FUZZ_FIXTURES || DEFAULT_FIXTURES.join(" ")).split(/\s+/).filter(Boolean);
  if (!fixtures.length) throw new Error("fuzz_checks: UI_FUZZ_FIXTURES must list at least one fixture");
  const known = new Set(knownFixtures);
  const unknown = fixtures.filter(name => !known.has(name));
  if (unknown.length) {
    throw new Error(`fuzz_checks: unknown UI_FUZZ_FIXTURES ${unknown.join(", ")} ` +
      `(known: ${knownFixtures.join(", ")})`);
  }
  const sizes = parseSizes(env.UI_FUZZ_SIZES, allSizes);
  return { seed, steps, fixtures, sizes };
}

function replayCommand(config) {
  const sizeSpec = config.sizes.map(pair => pair.join("x")).join(" ");
  return `UI_FUZZ_SEED=${config.seed} UI_FUZZ_STEPS=${config.steps} ` +
    `UI_FUZZ_FIXTURES="${config.fixtures.join(" ")}" UI_FUZZ_SIZES="${sizeSpec}" make ui-fuzz`;
}

module.exports = { DEFAULT_SEED, DEFAULT_STEPS, DEFAULT_FIXTURES, DEFAULT_SIZES,
  loadFixtureNames, normalizeSeed, createRng, parseSizes, parseConfig, replayCommand };
