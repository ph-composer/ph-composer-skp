/* global window, document, performance, requestAnimationFrame, PhComposerUI, phcProbeHash */
/* Loaded only by interaction_probe.rb through the development bridge. */
(function () {
  "use strict";
  if (window.PhComposerInteractionProbe) return;
  let latestUpdate = null;
  function same(actual, expected) {
    if (actual === expected) return true;
    if (!actual || !expected || typeof actual !== "object" || typeof expected !== "object" ||
        Array.isArray(actual) !== Array.isArray(expected)) return false;
    const keys = Object.keys(expected);
    return Object.keys(actual).length === keys.length &&
      keys.every((key) => Object.prototype.hasOwnProperty.call(actual, key) && same(actual[key], expected[key]));
  }

  function matches(state, criteria) {
    return criteria && criteria.every(([path, expected]) => {
      const actual = path.reduce((value, key) => value == null ? undefined : value[key], state);
      return same(actual, expected);
    });
  }

  function currentState() {
    return PhComposerUI.get("panel").state;
  }

  function observeRenderErrors(mark) {
    const logger = window.console;
    if (!logger || typeof logger.error !== "function") return null;
    const original = logger.error;
    function error(...args) {
      // The shipped renderSection reports every caught renderer error here. The host diagnostic has a rate limit.
      if (typeof args[0] === "string" && /^panel section ".+" failed to render$/.test(args[0])) {
        mark.renderFailed = true;
      }
      return original.apply(this, args);
    }
    try {
      logger.error = error;
      return () => { if (logger.error === error) logger.error = original; };
    } catch (ignored) {
      return null;
    }
  }

  function report(capture, message, stage, time, elapsed, disposition, matched) {
    try {
      window.sketchup.ph_composer_perf(JSON.stringify([
        capture, message, stage, time, elapsed, document.visibilityState, disposition, matched
      ]));
    } catch (error) {
      // Closing the page can disconnect the development callback while a frame is queued.
    }
  }

  window.PhComposerInteractionProbe = {
    before() {
      const mark = { state: currentState(), renderFailed: false };
      mark.restore = observeRenderErrors(mark);
      mark.time = performance.now();
      return mark;
    },
    after(capture, message, mark, delivered, criteria) {
      const elapsed = performance.now() - mark.time;
      if (mark.restore) mark.restore();
      const state = currentState();
      if (state !== mark.state) latestUpdate = mark;
      const disposition = mark.renderFailed ? "render_failed" :
        !delivered || !mark.restore ? "failed" : state === mark.state ? "obsolete" : "applied";
      const matched = disposition === "applied" && matches(state, criteria);
      report(capture, message, "receive", mark.time, elapsed, disposition, matched);
      if (disposition !== "applied") return;
      // The second rAF crosses a rendering opportunity when Chromium schedules frames.
      requestAnimationFrame(() => {
        requestAnimationFrame(() => {
          const current = currentState();
          const frame = latestUpdate === mark ? "applied" : "superseded";
          report(capture, message, "frame", mark.time, performance.now() - mark.time,
            frame, matched && frame === "applied" && matches(current, criteria));
        });
      });
    }
  };
  // This acknowledgement comes from the executing page and runs once per bootstrap.
  window.sketchup.ph_composer_perf_ready(phcProbeHash);
}());
