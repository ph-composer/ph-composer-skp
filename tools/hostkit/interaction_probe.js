/* global window, document, performance, requestAnimationFrame */
/* Loaded only by interaction_probe.rb through the development bridge. */
(function () {
  "use strict";
  if (window.PhComposerInteractionProbe) return;
  let started = 0;

  function report(capture, message, stage, time, elapsed) {
    try {
      window.sketchup.ph_composer_perf(JSON.stringify([
        capture, message, stage, time, elapsed, document.visibilityState
      ]));
    } catch (error) {
      // Closing the page can disconnect the development callback while a frame is queued.
    }
  }

  window.PhComposerInteractionProbe = {
    before() { started = performance.now(); },
    after(capture, message) {
      const time = started;
      report(capture, message, "receive", time, performance.now() - time);
      // The second rAF crosses a rendering opportunity when Chromium schedules frames.
      requestAnimationFrame(() => {
        requestAnimationFrame(() => report(capture, message, "frame", time, performance.now() - time));
      });
    }
  };
}());
