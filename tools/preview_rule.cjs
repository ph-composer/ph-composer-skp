"use strict";

// The browser check entrypoint must actually call the collector it imports.
module.exports = {
  create(context) {
    return {
      Program(program) {
        const wrappers = new Set();
        for (const line of program.body) {
          if (line.type === "VariableDeclaration" && line.kind === "const") {
            for (const { id, init } of line.declarations) {
              if (id.type !== "ObjectPattern" || init?.type !== "CallExpression" ||
                  init.callee.name !== "require" || init.arguments[0]?.value !== "./support/browser_evidence.cjs") {
                continue;
              }
              for (const item of id.properties) {
                if (["check", "runCheck"].includes(item.key?.name)) wrappers.add(item.value.name);
              }
            }
          }
          let call = line.expression;
          while (call?.type === "CallExpression" && call.callee.type === "MemberExpression" &&
                 ["then", "catch", "finally"].includes(call.callee.property.name)) call = call.callee.object;
          if (call?.type === "CallExpression" && wrappers.has(call.callee.name) && call.arguments.length >= 2) return;
        }
        context.report({ node: program,
          message: "Run this preview through support/browser_evidence.cjs check(options, body)." });
      }
    };
  }
};
