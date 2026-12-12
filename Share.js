.pragma library

// What goes into a share link, as the launcher makes it (Share.kt in
// omalauncher): the file without where its widget sat on the board, and, in
// the link, without its comments and spacing. `owl` is owl/Owl.js, whose lexer
// this uses. Pure functions, so test/share.test.mjs runs them under node.

// What one QR code holds (version 40, error correction L), the longest whole-
// widget link worth sending, and the biggest file a launcher takes.
var MAX_LINK = 2953
var MAX_SENT_LINK = 100000
var MAX_BYTES = 1536 * 1024
// A line of the source on screen: an embedded picture is one of megabytes.
var MAX_SHOWN_LINE = 10000

function fits(link) { return link.length <= MAX_LINK }
function sendable(link) { return link.length > 0 && link.length <= MAX_SENT_LINK }

// A text's size in UTF-8.
function bytes(text) {
  var n = text.length
  for (var i = 0; i < text.length; i++) {
    var c = text.charCodeAt(i)
    // Each half of a surrogate pair adds one: four bytes for the two.
    if (c > 0x7f) n += c > 0x7ff && (c < 0xd800 || c > 0xdfff) ? 2 : 1
  }
  return n
}

function shown(text) {
  return text.split("\n").map(function(l) { return l.length > MAX_SHOWN_LINE ? l.slice(0, MAX_SHOWN_LINE) + "…" : l }).join("\n")
}

// The tokens, or null for a file that doesn't lex: it is shared as it is.
function lexed(owl, text) {
  try { return owl.lex(text) } catch (e) { return null }
}

function isP(t, p) { return !!t && t.type === "punct" && t.text === p }
function isId(t, name) { return t.type === "ident" && t.text === name }

// Without the widget's own page: and order:, which are this board's.
function prepare(owl, text) {
  var tokens = lexed(owl, text)
  if (!tokens) return text
  var out = ""
  var at = 0
  var depth = 0
  var k = 0
  while (k < tokens.length) {
    var t = tokens[k]
    out += text.slice(at, t.pos)
    var placement = depth === 1 && (isId(t, "page") || isId(t, "order"))
      && (t.nl || isP(tokens[k - 1], "{") || isP(tokens[k - 1], ";"))
      && isP(tokens[k + 1], ":") && !!tokens[k + 2] && tokens[k + 2].type === "num"
    if (placement) {
      var last = k + 2
      if (isP(tokens[k + 3], ";") && !tokens[k + 3].nl) last++
      at = tokens[last].pos + tokens[last].text.length
      // Alone on its line, the line goes with it, its comment too.
      if (text.slice(text.lastIndexOf("\n", t.pos - 1) + 1, t.pos).trim() === "") {
        var eol = text.indexOf("\n", at)
        var rest = text.slice(at, eol < 0 ? text.length : eol).trim()
        if (rest === "" || rest.indexOf("//") === 0) at = eol < 0 ? text.length : eol + 1
      }
      if (at === text.length || text[at] === "\n" || text[at - 1] === "\n") out = out.replace(/[ \t]+$/, "")
      k = last + 1
      continue
    }
    if (t.type === "eof") break
    if (isP(t, "{")) depth++
    if (isP(t, "}")) depth--
    at = t.pos + t.text.length
    out += text.slice(t.pos, at)
    k++
  }
  return out
}

// Without comments, indentation and spaces it can do without.
function minify(owl, text) {
  var src = prepare(owl, text)
  var tokens = lexed(owl, src)
  if (!tokens) return src
  var out = []
  for (var k = 0; k < tokens.length; k++) {
    var t = tokens[k]
    if (k > 0) out.push(t.type === "eof" || t.nl ? "\n" : apart(owl, tokens[k - 1], t) ? " " : "")
    out.push(t.text)
  }
  return out.join("")
}

// Whether two tokens would read as something else side by side.
function apart(owl, a, b) {
  var x = a.text.charAt(a.text.length - 1)
  var y = b.text.charAt(0)
  function word(c) { return owl.isLetterOrDigit(c) || c === "_" }
  return word(x) && word(y) || a.type === "num" && y === "."
    || owl.TWO.indexOf(x + y) >= 0 || x + y === "//" || x + y === "/*"
    || a.type === "str" && b.type === "str" || x === "\"" && y === "\""
}
