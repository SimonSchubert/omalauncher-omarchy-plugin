.pragma library

// The widget store's catalog, as the phone reads it (Market.kt in
// omarchy-proot): index.json from the store's GitHub Pages, and what this
// machine installed from it (installed.json, written by bin/omarchy-widgets).
// Pure functions, so test/store.test.mjs runs them under node.

// What meta { category: ... } may say, in the order the store shows them (the
// launcher's Catalog.CATEGORIES).
var CATEGORIES = ["news", "dev", "productivity", "time", "world", "sport", "finance", "media", "games", "pets", "fun", "home", "system"]

// What a catalog may hold, so a big one can't hold up the shell when the store
// filters and sorts it: the first MAX_WIDGETS well-formed entries (the store has
// a few hundred), and the text the store searches and sorts cut to
// MAX_TEXT's lengths; one that isn't text is empty.
var MAX_WIDGETS = 2000
var MAX_ID = 81
var MAX_TEXT = { name: 64, author: 64, description: 500, category: 64, added: 10 }

function parse(text) {
  var value = JSON.parse(text)
  if (!value || !Array.isArray(value.widgets)) throw new Error("not a store index")
  var out = []
  for (var i = 0; i < value.widgets.length && out.length < MAX_WIDGETS; i++) {
    var w = value.widgets[i]
    if (!w || typeof w !== "object" || typeof w.id !== "string" || w.id.length > MAX_ID) continue
    if (!/^[a-z0-9][a-z0-9-]*\/[a-z0-9][a-z0-9-]*$/.test(w.id)) continue
    var e = Object.assign({}, w)
    for (var k in MAX_TEXT) {
      if (!(k in e)) continue
      e[k] = typeof e[k] === "string" ? e[k].slice(0, MAX_TEXT[k]) : ""
    }
    out.push(e)
  }
  return out
}

// A SHA-256 as the index writes it: an entry without one can't be checked, so
// it isn't installed.
function validSha(v) { return typeof v === "string" && /^[0-9a-f]{64}$/.test(v) }

// A package name as Arch allows it (bin/omarchy-widgets' valid_package): never
// one that starts with - and so could be read as an option.
function validPackage(p) { return typeof p === "string" && p.length <= 127 && /^[a-z0-9@_+][a-z0-9@._+-]*$/.test(p) }

// The packages `entry` needs, or null when its list isn't one of valid names.
function packages(entry) {
  var r = entry.requires
  if (!r || r.pacman === undefined || r.pacman === null) return []
  // Not Array.isArray: an entry that comes through a delegate's modelData, as a card's does, has its lists as
  // QML sequences, which aren't Arrays.
  if (typeof r.pacman !== "object" || typeof r.pacman.length !== "number") return null
  var list = Array.prototype.slice.call(r.pacman)
  return list.every(validPackage) ? list : null
}

// Whether the store page may offer to install `entry`: a valid digest to bind
// the download to, and packages that are valid names.
function installable(entry) { return !!entry && validSha(entry.sha256) && packages(entry) !== null }

// "1.10" > "1.9"; "1.0" == "1".
function compareVersions(a, b) {
  var x = String(a || "0").split(/[.-]/), y = String(b || "0").split(/[.-]/)
  for (var i = 0; i < Math.max(x.length, y.length); i++) {
    var p = x[i] === undefined ? "0" : x[i], q = y[i] === undefined ? "0" : y[i]
    var n = parseInt(p, 10), m = parseInt(q, 10)
    if (!isNaN(n) && !isNaN(m) && n !== m) return n < m ? -1 : 1
    if (isNaN(n) || isNaN(m)) { if (p !== q) return p < q ? -1 : 1 }
  }
  return 0
}

function same(a, b) { return JSON.stringify(a || null) === JSON.stringify(b || null) }

// Whether a runtime at owl `level` runs the entry; one without owl: is level 1.
function supported(entry, level) { return !(entry.owl > level) }

// "install", "installed", "update", or "review": an update whose commands or
// packages differ from the ones approved, which the phone asks about again.
// "newer" when the entry needs a higher owl level than this runtime's `level`:
// it is neither installed nor offered as an update, as on an older launcher.
function status(entry, record, level) {
  if (record && compareVersions(entry.version, record.version) <= 0) return "installed"
  if (level !== undefined && !supported(entry, level)) return "newer"
  if (!record) return "install"
  if (!same(entry.commands || [], record.commands || []) || !same(entry.requires || {}, record.requires || {})) return "review"
  return "update"
}

// The store's screenshot in this theme when it has one.
function preview(entry, theme) {
  if (entry.themes && theme && entry.themes[theme]) return entry.themes[theme]
  return entry.preview || ""
}

// A widget is new on the day it was added and the two days after, in UTC, as
// the launcher counts it (Catalog.isNew); `today` is "YYYY-MM-DD". A missing,
// malformed or future date never is.
var NEW_DAYS = 3

function isNew(added, today) {
  var iso = /^\d{4}-\d{2}-\d{2}$/
  if (!iso.test(String(added || "")) || !iso.test(String(today || ""))) return false
  var day = Date.parse(added + "T00:00:00Z"), now = Date.parse(today + "T00:00:00Z")
  if (isNaN(day) || isNaN(now)) return false
  return day <= now && day > now - NEW_DAYS * 86400000
}

// The tab a category has: its name as the catalog writes it. An entry without
// one is under "other"; one that says "other" has no tab, as on the phone.
// A name longer than MAX_CATEGORY isn't one: the store's are a word.
var MAX_CATEGORY = 24
// The category tabs there may be, the biggest: what the catalog says decides
// how many buttons the store draws.
var MAX_CATEGORY_TABS = 32

function category(entry) {
  return typeof entry.category === "string" && entry.category && entry.category.length <= MAX_CATEGORY ? entry.category : null
}

// The store's tabs as the phone lists them (StoreScreen.kt), each { name,
// count }: all, new, the categories with the biggest first (ties in
// CATEGORIES' order, then by name; one the store added since gets a tab too),
// other for the entries without a category, and installed, which also has
// `updates`, how many of those the store has a newer version of that this
// runtime runs. new and installed are there even when empty.
function tabs(widgets, records, level, today) {
  var counts = {}, none = 0, fresh = 0, installed = 0, updates = 0
  widgets.forEach(function (w) {
    var c = category(w)
    if (c === null) none++
    else if (c !== "other") counts[c] = (counts[c] || 0) + 1
    if (isNew(w.added, today)) fresh++
    var r = records && records[w.id]
    if (r) {
      installed++
      var st = status(w, r, level)
      if (st === "update" || st === "review") updates++
    }
  })
  function known(c) { var i = CATEGORIES.indexOf(c); return i >= 0 ? i : CATEGORIES.length }
  var out = [{ name: "all", count: widgets.length }, { name: "new", count: fresh }]
  Object.keys(counts).sort(function (x, y) {
    return counts[y] - counts[x] || known(x) - known(y) || (x < y ? -1 : x > y ? 1 : 0)
  }).slice(0, MAX_CATEGORY_TABS).forEach(function (c) { out.push({ name: c, count: counts[c] }) })
  if (none > 0) out.push({ name: "other", count: none })
  out.push({ name: "installed", count: installed, updates: updates })
  return out
}

// "installed 5 · 2↑", "news 15": a tab's name as `name` writes it, how many it
// holds and, on installed, how many have an update.
function tabLabel(tab, name) {
  return name + " " + tab.count + (tab.updates > 0 ? " · " + tab.updates + "↑" : "")
}

// Lowercase, with - and _ as spaces, so "hacker-news" is found by "hacker news".
function words(s) { return String(s || "").toLowerCase().replace(/[-_]/g, " ") }

// Catalog order -- the store's own -- narrowed to a tab and a search, which
// looks in the name, the description, the author, the category and the id,
// which has the English name when the catalog is translated. new is
// newest first, a day's widgets in the catalog's order.
function filter(widgets, query, tab, records, today) {
  var q = words(String(query || "").trim())
  var out = widgets.filter(function (w) {
    if (tab === "new") { if (!isNew(w.added, today)) return false }
    else if (tab === "installed") { if (!(records && records[w.id])) return false }
    else if (tab === "other") { if (category(w) !== null) return false }
    else if (tab && tab !== "all" && category(w) !== tab) return false
    if (!q) return true
    return [w.name, w.description, w.author, w.category, w.id].some(function (t) { return words(t).indexOf(q) >= 0 })
  })
  if (tab === "new") {
    out = out.map(function (w, i) { return [w, i] })
      .sort(function (x, y) { return x[0].added < y[0].added ? 1 : x[0].added > y[0].added ? -1 : x[1] - y[1] })
      .map(function (p) { return p[0] })
  }
  return out
}

// ------------------------------------------------------------ AI rating

// The store's AI rating, as the launcher shows it (StoreRating.kt): each
// model's own ranking turned into stars by place, and their average. Not
// people's reviews. The ranking whose Elo is `elo` and whose stars CI baked
// into `stars` is Claude's; every other model's Elo is in `ratings`.
var DEFAULT_RANKING = "claude-sonnet"
var RANKING_ID = /^[a-z0-9][a-z0-9.-]{0,40}$/
var RANKING_NAMES = { "claude-sonnet": "Claude", "grok-4.7": "Grok" }
// What the rating reads at most, so a big catalog can't hold up the shell: the
// first MAX_RATED widgets in catalog order (the store has a few hundred), the
// first MAX_RATING_KEYS keys of each one's ratings, and MAX_RANKINGS models
// (Claude first, then by id). The rest go unrated. At most
// MAX_RATED * (MAX_RATING_KEYS + MAX_RANKINGS) steps, and a sort of MAX_RATED
// per model.
var MAX_RATED = MAX_WIDGETS
var MAX_RATING_KEYS = 16
var MAX_RANKINGS = 8

function isNum(v) { return typeof v === "number" && isFinite(v) }

// Stars for `elos`, id to Elo, by place, best first: the best gets 5.0, the
// last 3.8, those between spread evenly over that in tenths (Catalog.stars).
// Elo only means something next to the others and its spread grows with every
// vote, so the stars go by place, not by points. Ties keep the catalog's order.
function starsByPlace(elos) {
  var best = Object.keys(elos).map(function (id, i) { return [id, elos[id], i] })
    .sort(function (x, y) { return y[1] - x[1] || x[2] - y[2] })
  var last = Math.max(1, best.length - 1), out = {}
  best.forEach(function (e, i) { out[e[0]] = Math.round((5 - 1.2 * i / last) * 10) / 10 })
  return out
}

// `entry`'s Elo from `model`; a catalog from before per-model ratings keeps
// Claude's in `elo`.
function elo(entry, model) {
  var r = entry.ratings
  if (r && typeof r === "object" && RANKING_ID.test(model) && isNum(r[model])) return Math.trunc(r[model])
  if (model === DEFAULT_RANKING && isNum(entry.elo)) return Math.trunc(entry.elo)
  return null
}

// The widgets the rating reads: the first MAX_RATED.
function rated(widgets) { return widgets.length > MAX_RATED ? widgets.slice(0, MAX_RATED) : widgets }

// The first MAX_RATING_KEYS model ids in `entry`'s ratings that hold a number.
function ratingKeys(entry) {
  var r = entry.ratings, out = [], seen = 0
  if (!r || typeof r !== "object") return out
  for (var k in r) {
    if (++seen > MAX_RATING_KEYS) break
    if (RANKING_ID.test(k) && isNum(r[k])) out.push(k)
  }
  return out
}

// The models that rated something in `widgets`, Claude first, then by id; at
// most MAX_RANKINGS.
function rankingModels(widgets) {
  var ids = {}
  rated(widgets).forEach(function (w) {
    ratingKeys(w).forEach(function (k) { ids[k] = true })
    if (isNum(w.elo) || isNum(w.stars)) ids[DEFAULT_RANKING] = true
  })
  var rest = Object.keys(ids).filter(function (k) { return k !== DEFAULT_RANKING }).sort()
  return (ids[DEFAULT_RANKING] ? [DEFAULT_RANKING] : []).concat(rest).slice(0, MAX_RANKINGS)
}

// Stars for `model` across `widgets`, one catalog. Claude's are the ones CI
// baked; another model's go by its own places.
function starsFor(widgets, model) {
  var out = {}
  widgets = rated(widgets)
  if (model === DEFAULT_RANKING) {
    widgets.forEach(function (w) { if (isNum(w.stars) && w.stars >= 0 && w.stars <= 5) out[w.id] = w.stars })
    return out
  }
  var elos = {}
  widgets.forEach(function (w) { var e = elo(w, model); if (e !== null) elos[w.id] = e })
  return starsByPlace(elos)
}

// The mean of `stars` to tenths, as the store shows it: Claude's 5.0 and
// Grok's 4.0 make 4.5. null when none rated it.
function average(stars) {
  if (!stars.length) return null
  var sum = stars.reduce(function (a, b) { return a + b }, 0)
  return Math.round(sum / stars.length * 10) / 10
}

// Each widget's rating: id to { stars, by: [{ model, name, stars }] }, the
// average and each model's own, in rankingModels' order. Unrated ones are
// left out, as are those past MAX_RATED.
function ratings(widgets) {
  widgets = rated(widgets)
  var models = rankingModels(widgets)
  var per = models.map(function (m) { return starsFor(widgets, m) })
  var out = {}
  widgets.forEach(function (w) {
    var by = []
    models.forEach(function (m, i) {
      if (per[i][w.id] !== undefined) by.push({ model: m, name: RANKING_NAMES[m] || m, stars: per[i][w.id] })
    })
    if (by.length) out[w.id] = { stars: average(by.map(function (b) { return b.stars })), by: by }
  })
  return out
}

// "4.7".
function starsText(stars) { return Number(stars).toFixed(1) }

// How far the `i`th of five stars (0 to 4) is filled: 1, 0, or the tenths.
function starFill(stars, i) { return Math.max(0, Math.min(1, stars - i)) }
