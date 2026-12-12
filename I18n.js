.pragma library

// The app's languages and how its strings are read (i18n/<lang>.json, flat:
// key to text, with %1, %2 for what goes in). Pure functions, so
// test/i18n.test.mjs runs them under node.

// The languages the widget store publishes besides English (languages.txt in
// omarchy-widgets), which are the app's too.
var LANGUAGES = ["de", "es", "id", "pt", "ru", "tr", "zh"]

// The app's language for a code as Omarchy ("pt-BR") or the system's locale
// ("pt_BR") writes it: the language without its region, as the launcher asks
// the store for it; "en" for one there is no translation for.
function language(code) {
  var lang = String(code || "").trim().split(/[-_.@]/)[0].toLowerCase()
  return LANGUAGES.indexOf(lang) >= 0 ? lang : "en"
}

// A catalog's strings; {} for one that can't be read.
function parse(text) {
  try {
    var value = JSON.parse(text || "{}")
    return value && typeof value === "object" && !Array.isArray(value) ? value : {}
  } catch (e) { return {} }
}

// `text` with args in place of %1, %2, …, all at once: a widget's name that
// has a %2 in it stays as it is, which chained String.arg() calls would fill.
function fill(text, args) {
  return text.replace(/%([1-9])/g, function(hole, n) { return n <= args.length ? String(args[n - 1]) : hole })
}
