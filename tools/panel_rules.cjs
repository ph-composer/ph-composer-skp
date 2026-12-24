"use strict";

// ESLint rules for the shipped panel that no core rule expresses.
module.exports = {
  // One syntax style per file: a file that declares with `var` stays ES5 throughout.
  "one-style": {
    create(context) {
      let declared = null;
      const newer = [];
      const note = (name) => (node) => newer.push({ node, name });
      return {
        VariableDeclaration(node) {
          if (node.kind === "var") declared = declared || node;
          else newer.push({ node, name: "`" + node.kind + "`" });
        },
        ArrowFunctionExpression: note("an arrow function"),
        TemplateLiteral: note("a template literal"),
        "Program:exit"() {
          if (!declared) return;
          newer.forEach(({ node, name }) => context.report({ node,
            message: "This file declares with `var`, so " + name + " mixes two styles. Write it in the file's ES5, or " +
              "convert the whole file (context/CODING_STANDARDS.md, \"JavaScript\")." }));
        },
      };
    },
  },
  // The panel draws its own tooltip. A browser title would cover it after a long hover.
  "no-native-title": {
    create(context) {
      return {
        CallExpression(node) {
          const name = node.callee.type === "MemberExpression" ? node.callee.property.name : node.callee.name;
          if (!["setAttribute", "svg"].includes(name) || node.arguments[0]?.value !== "title") return;
          context.report({ node, message: "Use ui.tooltip(node, text) instead of a native title (html/dom.js)." });
        },
      };
    },
  },
};
