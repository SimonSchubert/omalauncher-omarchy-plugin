import QtQuick

// The app's text: the theme's font and foreground, small unless it says
// otherwise (font.pixelSize: ui.fs.title, color: ui.muted). Plain text: what
// it shows can come from the catalog, and rich text would fetch its images.
Text {
  id: root

  property var ui

  color: root.ui.fg
  font.family: root.ui.font
  font.pixelSize: root.ui.fs.small
  textFormat: Text.PlainText
}
