/* A refused, failed or withheld answer from the synthetic host, for checks of what the panel then says. It sits
   outside the check glob, so make ui-checks does not run it as a check. */

/* An unexpected failure as the host words it (shell/outcome.rb), and an ordinary refusal. */
const FAILED = Object.freeze({ status: "failed", code: "operation.failed",
  message: "The change could not be prepared.", detail: { incident: "PHC-3FA9C1", error_class: "ArgumentError" } });
const REFUSED = Object.freeze({ status: "refused", code: "target.locked", message: "That record is locked." });

/* Replaces the host's next answer to the command or read `name` with `outcome`; null withholds it. */
function answerNext(page, name, outcome) {
  return page.evaluate(([wanted, result]) => {
    const host = window.previewHost, receive = host.receive;
    host.receive = function (message) {
      if (!message.payload || message.payload.name !== wanted) return receive.call(this, message);
      host.receive = receive;
      if (!result) return undefined;
      setTimeout(() => host.publish(message.type.replace(".invoke", ".result"), {
        request_id: message.payload.request_id, session: message.payload.session,
        outcome: Object.assign({ revision: host.revision, effect: "none" }, result) }), 0);
      return undefined;
    };
  }, [name, outcome]);
}

module.exports = { FAILED, REFUSED, answerNext };
