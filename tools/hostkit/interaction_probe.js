/* global window, document, performance, requestAnimationFrame, PhComposerUI, phcProbeHash */
/* Loaded only by interaction_probe.rb through the development bridge. */
(function () {
  "use strict";
  if (window.PhComposerInteractionProbe) return;
  const timingLimit = 128;
  let capture = null;
  let delivery = null;
  let localRender = null;
  let receiving = false;
  let latestUpdate = null;
  let latestRender = null;
  let nextRepaint = 0;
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
      const active = delivery || localRender;
      if (active === mark && typeof args[0] === "string" && /^panel section ".+" failed to render$/.test(args[0])) {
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

  function report(mark, stage, elapsed, disposition, matched, includeTimings) {
    const receipt = [mark.capture, mark.sample, stage, mark.time, elapsed, document.visibilityState,
      disposition, matched];
    if (includeTimings) receipt.push([mark.timings, mark.dropped]);
    try {
      window.sketchup.ph_composer_perf(JSON.stringify(receipt));
    } catch (error) {
      // Closing the page can disconnect the development callback while a frame is queued.
    }
  }

  function begin(run, sample) {
    const mark = { capture: run, sample, renderFailed: false, timings: [], dropped: 0 };
    mark.restore = observeRenderErrors(mark);
    mark.time = performance.now();
    return mark;
  }

  function measure(mark, phase, label, work) {
    if (!mark) return work();
    const started = performance.now();
    try {
      return work();
    } finally {
      const elapsed = performance.now() - started;
      if (mark.timings.length < timingLimit) mark.timings.push([phase, label, started, elapsed]);
      else mark.dropped += 1;
    }
  }

  function afterRendering(work) {
    // The second rAF crosses a rendering opportunity when Chromium schedules frames.
    requestAnimationFrame(() => requestAnimationFrame(work));
  }

  function renderOn(mark, work) {
    latestRender = mark;
    mark.rendered = true;
    mark.renderReturned = false;
    const result = work();
    mark.renderReturned = true;
    return result;
  }

  function render(work) {
    if (delivery) {
      const mark = delivery;
      return measure(mark, "render", null, () => renderOn(mark, work));
    }
    if (receiving) latestRender = null;
    if (!capture || localRender || receiving) return work();
    const active = capture;
    const mark = localRender = begin(active.id, ++nextRepaint);
    try {
      return renderOn(mark, work);
    } finally {
      const elapsed = performance.now() - mark.time;
      localRender = null;
      if (mark.restore) mark.restore();
      const disposition = mark.renderFailed ? "render_failed" :
        !mark.renderReturned || !mark.restore ? "failed" : latestRender === mark ? "applied" : "superseded";
      const matched = disposition === "applied" && matches(currentState(), active.criteria);
      report(mark, "repaint", elapsed, disposition, matched, true);
      if (disposition === "applied") afterRendering(() => {
        if (capture !== active) return;
        const frame = latestRender === mark ? "applied" : "superseded";
        report(mark, "repaint_frame", performance.now() - mark.time,
          frame, matched && frame === "applied" && matches(currentState(), active.criteria));
      });
    }
  }

  window.PhComposerInteractionProbe = {
    activate(id, criteria, lastRepaint = 0) {
      if (capture && capture.id === id) return;
      capture = { id, criteria };
      nextRepaint = lastRepaint;
    },
    deactivate(id) { if (capture && capture.id === id) capture = null; },
    receive(work, envelope) {
      const previous = receiving;
      const mark = delivery;
      if (mark && mark.receiving) delivery = null;
      else if (mark) mark.receiving = true;
      receiving = true;
      try {
        return work(envelope);
      } finally {
        receiving = previous;
        delivery = mark;
      }
    },
    reducer(work) { return measure(delivery, "reducer", null, work); },
    render,
    section(name, work) { return measure(delivery || localRender, "section", name, work); },
    before(run, sample) {
      const state = currentState();
      const mark = begin(run, sample);
      mark.state = state;
      mark.previous = delivery;
      delivery = mark;
      return mark;
    },
    after(mark, delivered, criteria, commandResult) {
      const elapsed = performance.now() - mark.time;
      delivery = mark.previous;
      if (mark.restore) mark.restore();
      const state = currentState();
      const changed = mark.rendered && state !== mark.state;
      const ownsRender = latestRender === mark;
      if (!commandResult && changed && ownsRender) latestUpdate = mark;
      const disposition = mark.renderFailed ? "render_failed" :
        !delivered || !mark.restore ? "failed" : !changed ? "obsolete" : ownsRender ? "applied" : "superseded";
      if (commandResult) {
        report(mark, "command_result", elapsed, disposition, null, true);
        return;
      }
      const matched = disposition === "applied" && matches(state, criteria);
      report(mark, "receive", elapsed, disposition, matched, true);
      if (disposition !== "applied") return;
      afterRendering(() => {
        const current = currentState();
        const renderFailed = latestRender && (latestRender.renderFailed || !latestRender.renderReturned);
        const frame = latestUpdate !== mark ? "superseded" : renderFailed ? "render_failed" : "applied";
        report(mark, "frame", performance.now() - mark.time,
          frame, matched && frame === "applied" && matches(current, criteria));
      });
    }
  };
  // This acknowledgement comes from the executing page and runs once per bootstrap.
  window.sketchup.ph_composer_perf_ready(phcProbeHash);
}());
