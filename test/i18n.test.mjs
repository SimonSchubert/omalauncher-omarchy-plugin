// node --test test/ -- I18n.js, and the catalogs against each other and the QML that reads them.

import assert from "node:assert/strict"
import { readdirSync, readFileSync } from "node:fs"
import { test } from "node:test"

const root = new URL("../", import.meta.url)
const read = (f) => readFileSync(new URL(f, root), "utf8")
const I = new Function(read("I18n.js").replace(/^\.pragma library\s*/, "") + "\nreturn { LANGUAGES, language, parse, fill }")()
const en = JSON.parse(read("i18n/en.json"))
const holes = (s) => [...new Set(s.match(/%[1-9]/g) || [])].sort()

test("a language is found without its region, and is English without a translation", () => {
  assert.equal(I.language("de"), "de")
  assert.equal(I.language("pt-BR"), "pt")
  assert.equal(I.language("pt_BR.UTF-8"), "pt")
  assert.equal(I.language("zh-TW\n"), "zh")
  for (const other of ["en", "da", "C", "", undefined]) assert.equal(I.language(other), "en")
})

test("fill puts every argument in at once", () => {
  assert.equal(I.fill("%1 needs %2", ["a %2", "b"]), "a %2 needs b")
  assert.equal(I.fill("%1 of %2", [0]), "0 of %2")
  assert.equal(I.fill("%1", ["$&"]), "$&")
})

test("a broken catalog is an empty one", () => {
  for (const bad of ["", "{", "[]", "null"]) assert.deepEqual(I.parse(bad), {})
})

test("every language has a catalog, with English's keys and holes", () => {
  assert.deepEqual(readdirSync(new URL("i18n/", root)).sort(), ["en", ...I.LANGUAGES].map((l) => l + ".json").sort())
  for (const lang of I.LANGUAGES) {
    const strings = JSON.parse(read(`i18n/${lang}.json`))
    assert.deepEqual(Object.keys(strings), Object.keys(en), lang)
    for (const key in en) {
      assert.ok(strings[key].trim(), `${lang} ${key}`)
      assert.deepEqual(holes(strings[key]), holes(en[key]), `${lang} ${key}`)
    }
  }
})

test("the app reads the strings there are, and all of them", () => {
  const qml = readdirSync(root).filter((f) => f.endsWith(".qml")).map(read).join("\n")
  const used = new Set(qml.match(/"(app|common|board|share|store)\.[A-Za-z]+"/g).map((s) => s.slice(1, -1)))
  // withAgent() puts these together from its command.
  for (const command of ["edit", "check", "publish"]) used.add(`board.${command}Failed`)
  assert.deepEqual([...used].sort(), Object.keys(en).sort())
})
