import QtQuick
import Quickshell
import Quickshell.Io
import "I18n.js" as I18n

// The app's text in the language picked under Omarchy's Setup > Region >
// Language, changing with it. Read here and not through the shell's
// Commons.Translations: the app also runs in a window without the shell.
QtObject {
  id: root

  // Omarchy without the file is in English; another desktop has its locale.
  readonly property string fallback: Quickshell.env("OMARCHY_PATH") ? "en" : Qt.locale().name
  property string picked: root.fallback
  readonly property string language: I18n.language(root.picked)

  property var english: ({})
  property var translated: ({})

  // Called in a binding, it follows the language. English for a string the
  // translation lacks.
  function t(key, args) {
    var text = root.language !== "en" && root.translated[key] || root.english[key]
    return typeof text === "string" ? I18n.fill(text, args || []) : key
  }

  function path(lang) {
    return decodeURIComponent(Qt.resolvedUrl("i18n/" + lang + ".json").toString().replace(/^file:\/\//, ""))
  }

  // All read before the first frame, so none is drawn with its keys.
  readonly property FileView languageFile: FileView {
    path: Quickshell.env("OMARCHY_LANGUAGE_FILE")
      || (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/language"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.picked = text().trim() || root.fallback
    onLoadFailed: root.picked = root.fallback
  }
  readonly property FileView englishFile: FileView {
    path: root.path("en")
    blockLoading: true
    onLoaded: root.english = I18n.parse(text())
  }
  readonly property FileView translatedFile: FileView {
    path: root.language === "en" ? "" : root.path(root.language)
    blockLoading: true
    onLoaded: root.translated = I18n.parse(text())
  }
}
