"use strict";

// Advisory only for new modules. Existing compact functions need no mechanical rewrite.
const { execFileSync } = require("node:child_process");
const fs = require("node:fs");
const { Linter } = require("eslint");

function inspect(text) {
  const linter = new Linter();
  const messages = linter.verify(text, { languageOptions: { ecmaVersion: 2025, sourceType: "script" } });
  if (messages.length) throw new Error(messages[0].message);
  const source = linter.getSourceCode();
  const lines = [];
  function visit(node) {
    if (node.type === "Program" || node.type === "BlockStatement") {
      node.body.slice(1).forEach((statement, i) => {
        if (node.body[i].loc.end.line === statement.loc.start.line) lines.push(statement.loc.start.line);
      });
    }
    for (const key of source.visitorKeys[node.type]) {
      const child = node[key];
      if (Array.isArray(child)) child.filter(Boolean).forEach(visit);
      else if (child) visit(child);
    }
  }
  visit(source.ast);
  // Newlines can change automatic semicolon insertion. Retain the line breaks between tokens.
  const tokens = source.ast.tokens.map((token, i, all) =>
    [token.type, token.value, i > 0 && token.loc.start.line !== all[i - 1].loc.end.line]);
  return { lines, signature: JSON.stringify(tokens) };
}

function changed(base) {
  const git = (...args) => execFileSync("git", args, { encoding: "utf8", maxBuffer: 16 * 1024 * 1024 });
  const root = "src/ph_composer/html/";
  const files = git("diff", "--no-renames", "--name-status", "-z", base, "HEAD", "--", root).split("\0");
  let run = false;
  for (let index = 0; index < files.length - 1; index += 2) {
    const status = files[index], file = files[index + 1];
    if (status === "D" || !file.endsWith(".js")) {
      run = true;
      continue;
    }
    const next = inspect(fs.readFileSync(file, "utf8"));
    if (status === "A") {
      if (file.startsWith(root + "features/") && !/\.(pure|view|section|host|dialog)\.js$/.test(file)) {
        console.error("%s: review the module role suffix (context/CODING_STANDARDS.md)", file);
      }
      for (const line of next.lines) console.error("%s:%d: separate sibling statements", file, line);
    }
    if (status !== "M" || next.signature !== inspect(git("show", base + ":" + file)).signature) run = true;
  }
  return run;
}

if (require.main === module) console.log(changed(process.argv[2]) ? "run" : "skip");
module.exports = { inspect };
