// node --test test/ -- Store.js, QML's `.pragma library` JavaScript, loaded as a plain script.

import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"

const source = readFileSync(new URL("../Store.js", import.meta.url), "utf8").replace(/^\.pragma library\s*/, "")
const S = new Function(source + "\nreturn { parse, compareVersions, status, supported, preview, filter, tabs, tabLabel, isNew, starsByPlace, rankingModels, ratings, average, starsText, starFill, validSha, validPackage, packages, installable, DEFAULT_RANKING, MAX_WIDGETS, MAX_TEXT, MAX_RATED, MAX_RATING_KEYS, MAX_RANKINGS }")()

const entry = { id: "a/clock", name: "clock", author: "a", version: "1.2", commands: ["date"], requires: { pacman: ["coreutils"] }, category: "time" }

test("parse keeps well-formed ids only", () => {
  const w = S.parse(JSON.stringify({ format: 1, widgets: [entry, { id: "../x" }, null, { id: "Up/Case" }] }))
  assert.deepEqual(w.map((e) => e.id), ["a/clock"])
  assert.throws(() => S.parse("{}"))
})

test("parse bounds a big catalog before the store filters and sorts it", () => {
  const many = Array.from({ length: S.MAX_WIDGETS + 500 }, (_, i) => ({ id: "s/w" + i, name: "w" + i }))
  const w = S.parse(JSON.stringify({ widgets: [{ id: "a/" + "x".repeat(100) }, ...many] }))
  assert.equal(w.length, S.MAX_WIDGETS)
  assert.equal(w[0].id, "s/w0")
  const [e] = S.parse(JSON.stringify({ widgets: [{ ...entry, description: "d".repeat(100000), author: ["a"], name: { big: 1 }, added: "2026-11-20" + "x".repeat(50), category: "c".repeat(100000) }] }))
  assert.equal(e.description.length, S.MAX_TEXT.description)
  assert.equal(e.added, "2026-11-20")
  assert.equal(e.author, "")
  assert.equal(e.name, "")
  assert.deepEqual(e.commands, entry.commands)
  assert.deepEqual(S.filter([e], "", "other").map((x) => x.id), ["a/clock"])
})

test("versions compare by number", () => {
  assert.equal(S.compareVersions("1.10", "1.9"), 1)
  assert.equal(S.compareVersions("1.0", "1"), 0)
  assert.equal(S.compareVersions("2", "10"), -1)
})

test("status tells updates that need a new look apart", () => {
  assert.equal(S.status(entry, null), "install")
  assert.equal(S.status(entry, { version: "1.2", commands: ["date"] }), "installed")
  assert.equal(S.status(entry, { version: "1.1", commands: ["date"], requires: { pacman: ["coreutils"] } }), "update")
  assert.equal(S.status(entry, { version: "1.1", commands: ["date -u"], requires: { pacman: ["coreutils"] } }), "review")
  assert.equal(S.status(entry, { version: "1.1", commands: ["date"], requires: {} }), "review")
})

test("a widget above the runtime's owl level is neither installed nor an update", () => {
  const next = { ...entry, owl: 26 }
  assert.equal(S.supported(entry, 25), true)
  assert.equal(S.supported({ ...entry, owl: 25 }, 25), true)
  assert.equal(S.supported(next, 25), false)
  assert.equal(S.status(next, null, 25), "newer")
  assert.equal(S.status(next, { version: "1.1", commands: ["date"] }, 25), "newer")
  assert.equal(S.status(next, { version: "1.2", commands: ["date"] }, 25), "installed")
  assert.equal(S.status(next, null, 26), "install")
  assert.equal(S.status(next, null), "install")
})

test("preview prefers the theme's screenshot", () => {
  const e = { preview: "p.png", themes: { nord: "nord.webp" } }
  assert.equal(S.preview(e, "nord"), "nord.webp")
  assert.equal(S.preview(e, "gruvbox"), "p.png")
  assert.equal(S.preview({}, "nord"), "")
})

const ws = [
  entry,
  { id: "b/news", name: "hacker-news", author: "b", description: "Headlines", category: "news", version: "1.0", added: "2026-11-20" },
  { id: "c/x", name: "x", author: "c", version: "2.0", added: "2026-11-21" },
  { id: "d/feed", name: "feed", author: "d", category: "news", version: "1.0", added: "2026-11-18" },
  { id: "e/zoo", name: "zoo", author: "e", category: "brand-new", version: "1.0" },
  { id: "f/odd", name: "odd", author: "f", category: "other", version: "1.0" },
]
const records = { "a/clock": { version: "1.1", commands: ["date"], requires: { pacman: ["coreutils"] } }, "c/x": { version: "2.0" } }

test("new is the day it was added and the two after, in UTC", () => {
  assert.equal(S.isNew("2026-11-21", "2026-11-21"), true)
  assert.equal(S.isNew("2026-11-19", "2026-11-21"), true)
  assert.equal(S.isNew("2026-11-18", "2026-11-21"), false)
  assert.equal(S.isNew("2026-11-22", "2026-11-21"), false)
  assert.equal(S.isNew(undefined, "2026-11-21"), false)
  assert.equal(S.isNew("yesterday", "2026-11-21"), false)
})

test("tabs are the phone's: all, new, categories by size, other, installed", () => {
  const tabs = S.tabs(ws, records, 25, "2026-11-21")
  assert.deepEqual(tabs.map((t) => [t.name, t.count]), [["all", 6], ["new", 2], ["news", 2], ["time", 1], ["brand-new", 1], ["other", 1], ["installed", 2]])
  assert.equal(tabs.at(-1).updates, 1)
  assert.deepEqual(tabs.map((t) => S.tabLabel(t, t.name)), ["all 6", "new 2", "news 2", "time 1", "brand-new 1", "other 1", "installed 2 · 1↑"])
  // new and installed are there when empty; other only when something has no category.
  assert.deepEqual(S.tabs([entry], {}, 25, "2026-11-21").map((t) => S.tabLabel(t, t.name)), ["all 1", "new 0", "time 1", "installed 0"])
  // An update this runtime can't run isn't counted.
  assert.equal(S.tabs([{ ...entry, owl: 26 }], records, 25, "2026-11-21").at(-1).updates, 0)
})

test("the catalog doesn't decide how many tabs there are, or how long one's name is", () => {
  const many = Array.from({ length: 100 }, (_, i) => ({ ...entry, id: "a/w" + i, category: "c" + i }))
  const tabs = S.tabs(many, {}, 25, "2026-11-21")
  // all, new, 32 categories, installed.
  assert.equal(tabs.length, 35)
  assert.equal(tabs[0].count, 100)
  const long = S.tabs([{ ...entry, category: "x".repeat(25) }], {}, 25, "2026-11-21")
  assert.deepEqual(long.map((t) => S.tabLabel(t, t.name)), ["all 1", "new 0", "other 1", "installed 0"])
})

test("filter narrows to a tab and a search", () => {
  const ids = (q, tab) => S.filter(ws, q, tab, records, "2026-11-21").map((w) => w.id)
  assert.deepEqual(ids("", "all"), ws.map((w) => w.id))
  assert.deepEqual(ids("head", "all"), ["b/news"])
  assert.deepEqual(ids("hacker news", "all"), ["b/news"])
  assert.deepEqual(ids("news", "all"), ["b/news", "d/feed"])
  assert.deepEqual(ids("", "news"), ["b/news", "d/feed"])
  assert.deepEqual(ids("feed", "news"), ["d/feed"])
  assert.deepEqual(ids("", "other"), ["c/x"])
  assert.deepEqual(ids("", "brand-new"), ["e/zoo"])
  assert.deepEqual(ids("", "installed"), ["a/clock", "c/x"])
  assert.deepEqual(ids("", "new"), ["c/x", "b/news"])
})

test("stars go by place, not points, as Catalog.stars places them", () => {
  // 13 rated, best first: 5.0 down to 3.8 in even steps of 0.1.
  const elos = Object.fromEntries(Array.from({ length: 13 }, (_, i) => [`s/w${i + 1}`, 2500 - (i + 1) * 10]))
  const stars = S.starsByPlace(elos)
  assert.deepEqual(Object.keys(elos).map((id) => stars[id]), Array.from({ length: 13 }, (_, i) => (50 - i) / 10))
  // More of them than tenths: neighbours share one, still from 5.0 to 3.8.
  const many = S.starsByPlace(Object.fromEntries(Array.from({ length: 340 }, (_, i) => [`s/w${i + 1}`, 3000 - i])))
  assert.equal(many["s/w1"], 5)
  assert.equal(many["s/w340"], 3.8)
  assert.equal(new Set(Object.values(many)).size, 13)
  // The same order on a wider spread gets the same stars.
  const wide = S.starsByPlace(Object.fromEntries(Array.from({ length: 13 }, (_, i) => [`s/w${i + 1}`, 3000 - (i + 1) * 90])))
  assert.deepEqual(Object.values(wide).sort(), Object.values(stars).sort())
  assert.deepEqual(S.starsByPlace({ "s/one": 1500 }), { "s/one": 5 })
  assert.deepEqual(S.starsByPlace({}), {})
})

test("a catalog from before per-model ratings is Claude's stars alone", () => {
  const ws = [{ id: "s/a", elo: 1800, stars: 5 }, { id: "s/b", elo: 1400, stars: 3.8 }, { id: "s/c" }, { id: "s/d", stars: 7 }]
  assert.deepEqual(S.rankingModels(ws), [S.DEFAULT_RANKING])
  const r = S.ratings(ws)
  assert.deepEqual(r["s/a"], { stars: 5, by: [{ model: "claude-sonnet", name: "Claude", stars: 5 }] })
  assert.equal(r["s/b"].stars, 3.8)
  // Unrated, or stars out of range: no rating.
  assert.equal(r["s/c"], undefined)
  assert.equal(r["s/d"], undefined)
  assert.deepEqual(S.rankingModels([{ id: "s/c" }]), [])
})

test("the store shows the average of the models that rated it", () => {
  const claude = S.DEFAULT_RANKING, grok = "grok-4.7"
  const ws = [
    { id: "s/pinned", elo: 2000, stars: 5, ratings: { [claude]: 2000 } },
    { id: "s/low", elo: 1200, stars: 3.8, ratings: { [claude]: 1200, [grok]: 1900 } },
    { id: "s/high", elo: 1600, stars: 4.4, ratings: { [claude]: 1600, [grok]: 2100, "Bad Id": 9 } },
  ]
  assert.deepEqual(S.rankingModels(ws), [claude, grok])
  const r = S.ratings(ws)
  // Grok places its own two: best 5.0, last 3.8. Claude's stay the baked ones.
  assert.deepEqual(r["s/high"].by.map((b) => [b.name, b.stars]), [["Claude", 4.4], ["Grok", 5]])
  assert.equal(r["s/high"].stars, 4.7)
  assert.equal(r["s/low"].stars, 3.8)
  // Grok hasn't rated it, so it's Claude's alone.
  assert.deepEqual(r["s/pinned"].by.map((b) => b.model), [claude])
  assert.equal(r["s/pinned"].stars, 5)
  // A model the plugin doesn't know is named by its id.
  assert.equal(S.ratings([{ id: "s/x", ratings: { "gemini-9": 1500 } }])["s/x"].by[0].name, "gemini-9")
})

test("the rating reads a bounded part of a big catalog", () => {
  // Many widgets: the ones past MAX_RATED go unrated.
  const many = Array.from({ length: S.MAX_RATED + 500 }, (_, i) => ({ id: "s/w" + i, elo: 1000 + i, stars: 4 }))
  const r = S.ratings(many)
  assert.equal(Object.keys(r).length, S.MAX_RATED)
  assert.equal(r["s/w" + S.MAX_RATED], undefined)
  // Many models: Claude and the first by id, MAX_RANKINGS in all.
  const ratings = { "claude-sonnet": 1500 }
  for (let i = 0; i < 100; i++) ratings["m" + String(i).padStart(3, "0")] = 1500
  const models = S.rankingModels(Array.from({ length: 20 }, (_, i) => ({ id: "s/m" + i, ratings: { ...ratings } })))
  assert.ok(models.length <= S.MAX_RANKINGS)
  assert.equal(models[0], "claude-sonnet")
  // One widget with a huge ratings object: only its first MAX_RATING_KEYS keys are read.
  const huge = {}
  for (let i = 0; i < 10000; i++) huge["x" + i] = 1500
  huge["late-model"] = 1500
  assert.ok(!S.rankingModels([{ id: "s/h", ratings: huge }]).includes("late-model"))
})

test("only an entry with a valid digest and valid package names is installable", () => {
  const sha = "a".repeat(64)
  assert.equal(S.installable({ id: "a/b", sha256: sha }), true)
  assert.equal(S.installable({ id: "a/b", sha256: sha, requires: { pacman: ["coreutils", "python-numpy", "libc++", "foo@bar"] } }), true)
  for (const bad of [undefined, "", "0000", "A".repeat(64), "a".repeat(63), "a".repeat(65), 7])
    assert.equal(S.installable({ id: "a/b", sha256: bad }), false, String(bad))
  for (const p of ["-Syu", "--config=/tmp/x", ".hidden", "Upper", "a b", "x;y", "", 3, "a".repeat(128)])
    assert.equal(S.installable({ id: "a/b", sha256: sha, requires: { pacman: ["coreutils", p] } }), false, String(p))
  assert.equal(S.installable({ id: "a/b", sha256: sha, requires: { pacman: "coreutils" } }), false)
  assert.deepEqual(S.packages({ requires: { pacman: ["jq"] } }), ["jq"])
  assert.equal(S.packages({ requires: { pacman: ["jq", "-x"] } }), null)
  assert.deepEqual(S.packages({}), [])
})

test("averages round to tenths; stars print with one decimal and fill by tenths", () => {
  assert.equal(S.average([5, 4]), 4.5)
  assert.equal(S.average([4.2, 4.3]), 4.3)
  assert.equal(S.average([]), null)
  assert.equal(S.starsText(5), "5.0")
  assert.deepEqual([0, 1, 2, 3, 4].map((i) => S.starFill(4.3, i)).map((f) => Math.round(f * 10) / 10), [1, 1, 1, 1, 0.3])
})

test("packages are read from a list that isn't an Array, as a QML delegate hands it over", () => {
  const sequence = (...names) => Object.assign(Object.create({}), { ...names, length: names.length })
  const sha = "a".repeat(64)
  assert.deepEqual(S.packages({ requires: { pacman: sequence("jq", "curl") } }), ["jq", "curl"])
  assert.equal(S.installable({ id: "a/b", sha256: sha, requires: { pacman: sequence("jq", "curl") } }), true)
  assert.equal(S.installable({ id: "a/b", sha256: sha, requires: { pacman: sequence("jq", "-Syu") } }), false)
  assert.equal(S.installable({ id: "a/b", sha256: sha, requires: { pacman: {} } }), false)
})
