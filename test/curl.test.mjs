// node --test test/ -- every curl the app, the runtime and the command start
// gives -q first, so a user's ~/.curlrc (location, header, proxy...) never
// acts before the app's own checks. curl reads -q only as its first argument.

import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"

const files = ["App.qml", "owl/OwlWidget.qml", "owl/OwlSource.qml", "owl/owl-source", "bin/omarchy-widgets"]

test("every curl call starts with -q", () => {
  let calls = 0
  for (const f of files) {
    const text = readFileSync(new URL("../" + f, import.meta.url), "utf8")
    const lines = text.split("\n")
    lines.forEach((line, i) => {
      if (/^\s*(#|\/\/)/.test(line)) return
      // A curl command, in a shell line or a QML list.
      for (const m of line.matchAll(/(?:^|[\s'"(=[$])curl(?:"\s*,\s*"|\s+)([^\s"',]+)/g)) {
        // Only a command: its first argument is an option (or -q).
        if (!m[1].startsWith("-")) continue
        calls++
        assert.equal(m[1], "-q", `${f}:${i + 1} curl without -q first: ${line.trim()}`)
      }
    })
  }
  assert.ok(calls >= 8, `found ${calls} curl calls`)
})
