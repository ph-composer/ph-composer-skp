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
        ArrayPattern: note("destructuring"),
        ChainExpression: note("optional chaining"),
        ClassDeclaration: note("a class"),
        ForOfStatement: note("for...of"),
        "LogicalExpression[operator='??']": note("`??`"),
        ObjectPattern: note("destructuring"),
        SpreadElement: note("spread"),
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
      const message = "Use ui.tooltip(node, text) instead of a native title (html/dom.js).";
      const text = (node) => node.type === "TemplateLiteral" || typeof node.value === "string" ||
        (node.type === "BinaryExpression" && (text(node.left) || text(node.right)));
      return {
        // `this.title = element` keeps a node; text assigned to a title is the browser's.
        "AssignmentExpression[left.property.name='title']"(node) {
          if (text(node.right)) context.report({ node, message });
        },
        CallExpression(node) {
          const name = node.callee.type === "MemberExpression" ? node.callee.property.name : node.callee.name;
          if (!["setAttribute", "svg"].includes(name) || node.arguments[0]?.value !== "title") return;
          context.report({ node, message });
        },
      };
    },
  },
};
