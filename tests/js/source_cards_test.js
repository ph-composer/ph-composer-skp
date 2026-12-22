"use strict";

/* Cards a feature adds to another feature's source-card page (context/EXTENSIBILITY.md, "Source cards"). */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function sourceCards() {
  var context = { document: dom.buildDocument("") };
  context.window = context;
  return panelSource.start(context, ["source_cards"]).source_cards;
}
function card(id) {
  return { id: id, title: id, create: function () { return {}; } };
}

test("a page lists the cards contributed to it, in order, and a page with none lists none", function () {
  var SourceCards = sourceCards();
  SourceCards.contribute("climate", card("one"));
  SourceCards.contribute("climate", card("two"));
  SourceCards.contribute("other", card("one"));

  var ids = SourceCards.contributed("climate").map(function (entry) { return entry.id; });
  assert.strictEqual(ids.join(), "one,two");
  assert.strictEqual(SourceCards.contributed("empty").length, 0);
});

test("an incomplete card and a repeated id on one page are refused", function () {
  var SourceCards = sourceCards();
  SourceCards.contribute("climate", card("one"));

  assert.throws(function () { SourceCards.contribute("climate", card("one")); }, /Duplicate source card one/);
  assert.throws(function () { SourceCards.contribute("climate", { id: "two", title: "Two" }); }, /needs a page/);
});

test("a page refuses a contributed card whose id is one of its own", function () {
  var SourceCards = sourceCards();
  var cards = [{ id: "site", title: "Site" }, { id: "site", title: "Contributed" }];

  assert.throws(function () { new SourceCards({ label: "Page", groups: [{ cards: cards }] }); },
    /Duplicate source card site/);
});

test("project details joins the Climate page", function () {
  var context = { document: dom.buildDocument("") };
  context.window = context;
  var modules = panelSource.start(context, ["features/project/details", "source_cards"]);

  assert.strictEqual(modules.source_cards.contributed("climate")[0].id, "project");
});
