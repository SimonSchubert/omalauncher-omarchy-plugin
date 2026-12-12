// node --test test/ -- Share.js, what a share link holds, as the launcher's Share.kt has it.

import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"

const load = (file, names) => new Function(readFileSync(new URL("../" + file, import.meta.url), "utf8").replace(/^\.pragma library\s*/, "") + "\nreturn { " + names + " }")()
const owl = load("owl/Owl.js", "lex, isLetterOrDigit, TWO, compile")
const S = load("Share.js", "prepare, minify, bytes, shown, fits, sendable, MAX_LINK, MAX_SENT_LINK, MAX_SHOWN_LINE")

test("prepare drops the widget's page and order, not others'", () => {
  const src = 'widget "a" {\n  page: 2 // here\n  order: 3\n  size: 2x2\n  let page = 1\n  Text { text: "page: 2" } // kept\n}\n'
  assert.equal(S.prepare(owl, src), 'widget "a" {\n  size: 2x2\n  let page = 1\n  Text { text: "page: 2" } // kept\n}\n')
  assert.equal(S.prepare(owl, 'widget "a" { page: 2; size: 2x2 }'), 'widget "a" {  size: 2x2 }')
})

test("minify drops comments and spacing, not what's in a string", () => {
  const src = '// my key is 123\nwidget "a" {\n  /* note */\n  let x = 1 - -2\n  Text { text: "a  // b ${x + 1}"; bold: x > 1 }\n}\n'
  const min = S.minify(owl, src)
  assert.equal(min, 'widget"a"{\nlet x=1--2\nText{text:"a  // b ${x + 1}";bold:x>1}\n}\n')
  assert.equal(S.minify(owl, min), min)
})

test("a file that doesn't lex is shared as it is", () => {
  assert.equal(S.minify(owl, 'widget "a { // x'), 'widget "a { // x')
})

test("the starter widgets still compile minified", () => {
  for (const name of ["today", "fetch", "koi-pond"]) {
    const src = readFileSync(new URL(`../starter/market-simonschubert-${name}.owl`, import.meta.url), "utf8")
    const min = S.minify(owl, src)
    assert.ok(min.length < src.length)
    assert.deepEqual(owl.compile(min).commands, owl.compile(src).commands)
  }
})

test("bytes counts UTF-8", () => {
  for (const s of ["", "abc", "é", "漢字", "a😀b"]) assert.equal(S.bytes(s), Buffer.byteLength(s))
})

test("links: one code, worth sending; a long line is cut on screen only", () => {
  assert.ok(S.fits("x".repeat(S.MAX_LINK)) && !S.fits("x".repeat(S.MAX_LINK + 1)))
  assert.ok(!S.sendable("") && S.sendable("x") && !S.sendable("x".repeat(S.MAX_SENT_LINK + 1)))
  assert.equal(S.shown("a\n" + "b".repeat(S.MAX_SHOWN_LINE + 5)), "a\n" + "b".repeat(S.MAX_SHOWN_LINE) + "…")
})
