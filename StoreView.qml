pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "Store.js" as Store
import "owl/Owl.js" as OwlJs

// The widget store: the reviewed widgets of omarchy-widgets, as the phone's
// store shows them. A widget's page lists every command it runs and every
// package it needs before Install, which is the approval; an update that
// changes them asks again. The download is checked against the reviewed
// file's SHA-256 by bin/omarchy-widgets.
Item {
  id: root

  required property var app
  readonly property var ui: root.app.ui

  signal installed()

  property var widgets: []
  property bool loading: false
  property string error: ""
  property string query: ""
  // The widget whose page is open, or null.
  property var current: null
  property bool busy: false
  // Of the current widget's packages, those not installed.
  property var missing: []

  // The tab shown, as on the phone: all, new, a category, other or installed.
  property string tab: "all"
  // The day in UTC, which is what makes a widget new; taken when the catalog is.
  property string today: new Date().toISOString().slice(0, 10)
  readonly property var tabs: Store.tabs(root.widgets, root.app.records, OwlJs.LEVEL, root.today)
  onTabsChanged: if (!root.tabs.some(function(t) { return t.name === root.tab })) root.tab = "all"

  readonly property var shown: Store.filter(root.widgets, root.query, root.tab, root.app.records, root.today)

  // Each widget's AI rating, id to { stars, by }, placed among this catalog.
  readonly property var ratings: Store.ratings(root.widgets)
  // Whether the open page explains its rating.
  property bool explaining: false

  // The language the catalog was asked for in; picking another asks again.
  readonly property string language: root.app.strings.language
  property string askedIn: ""
  onLanguageChanged: if (root.askedIn) root.load(true)

  function load(force) {
    if (root.loading || (root.widgets.length && !force)) return
    root.loading = true
    root.error = ""
    root.askedIn = root.language
    root.app.fetchCatalog(function(text, error) {
      root.loading = false
      if (root.askedIn !== root.language) return root.load(true)
      if (error) { root.error = root.ui.t("store.unreachable", [error]); return }
      root.today = new Date().toISOString().slice(0, 10)
      try { root.widgets = Store.parse(text) } catch (e) { root.error = root.ui.t("store.odd", [e]) }
      // An open page goes on with its entry in the new catalog.
      if (root.current) root.current = root.widgets.find(function(w) { return w.id === root.current.id }) || null
      root.showPending()
    })
  }

  // A widget's page by id, once the catalog is here.
  property string pendingId: ""
  function show(id) {
    root.pendingId = id
    root.load(false)
    root.showPending()
  }
  function showPending() {
    for (var i = 0; i < root.widgets.length && root.pendingId; i++)
      if (root.widgets[i].id === root.pendingId) { root.pendingId = ""; root.openPage(root.widgets[i]) }
  }

  // With the runtime's owl level: a widget above it is shown, not installed.
  function statusOf(w) { return Store.status(w, root.app.records[w.id] || null, OwlJs.LEVEL) }

  function actionLabel(s) {
    return root.ui.t({ install: "store.install", installed: "store.installed", update: "store.update", review: "store.update" }[s])
  }

  // A tab's name: the store's own words for the categories, as on the phone.
  function tabName(name) {
    var key = { all: "store.tabAll", "new": "store.tabNew", installed: "store.tabInstalled", other: "store.other" }[name]
    return key ? root.ui.t(key) : name
  }

  function openPage(w) {
    root.current = w
    root.missing = []
    root.explaining = false
    page.contentY = 0
    root.checkPackages()
  }

  function checkPackages() {
    var w = root.current
    // Only valid names reach pacman, after --, so none is read as an option.
    var pkgs = w ? Store.packages(w) || [] : []
    if (!pkgs.length) return
    root.app.run(["bash", "-c", "command -v pacman >/dev/null || { printf '%s\\n' \"$@\"; exit; }; pacman -T -- \"$@\"; true", "missing"].concat(pkgs),
      function(code, out) {
        if (root.current === w) root.missing = out.split("\n").filter(function(l) { return l !== "" })
      })
  }

  function install() {
    var w = root.current
    if (!w || root.busy || !Store.installable(w)) return
    root.busy = true
    root.app.runBin(["install", "--yes", "--sha256=" + w.sha256, w.id], function(ok, out, error) {
      root.busy = false
      if (!ok) { root.app.say(error || root.ui.t("store.installFailed", [w.id]), true); return }
      root.app.say(root.missing.length ? root.ui.t("store.didInstallNeeds", [w.name, root.missing.join(" ")])
        : root.ui.t("store.didInstall", [w.name]))
      root.installed()
    })
  }

  function uninstall() {
    var w = root.current
    if (!w || root.busy) return
    root.busy = true
    root.app.runBin(["remove", "--yes", w.id], function(ok, out, error) {
      root.busy = false
      if (!ok) { root.app.say(error || root.ui.t("common.removeFailed", [w.id]), true); return }
      root.app.say(root.ui.t("common.removed", [w.name]))
      root.installed()
    })
  }

  function installPackages() {
    var w = root.current, r = w ? root.app.records[w.id] : null
    if (!r) return
    root.app.runBin(["packages", "--terminal", root.app.dir + "/" + r.file], function() { root.checkPackages() })
  }

  // True when it stepped back; false on the bare catalog, which the app leaves.
  function back() {
    if (root.explaining) root.explaining = false
    else if (root.current) root.current = null
    else if (root.query) root.query = ""
    else if (root.tab !== "all") root.tab = "all"
    else return false
    return true
  }

  function key(event) {
    if (event.text === "/" && !search.activeFocus) { search.forceActiveFocus(); return true }
    return false
  }

  // Out of 5, the last one filled as far as its tenths go, and its number.
  component StarRow: Row {
    id: starRow
    property real stars: 0
    spacing: 8
    Row {
      anchors.verticalCenter: parent.verticalCenter
      Repeater {
        model: 5
        delegate: Item {
          required property int index
          width: empty.implicitWidth
          height: empty.implicitHeight
          Label {
            id: empty
            ui: root.ui
            text: "★"
            color: root.ui.alpha(root.ui.muted, 0.4)
            font.pixelSize: root.ui.fs.body
          }
          Item {
            width: parent.width * Store.starFill(starRow.stars, parent.index)
            height: parent.height
            clip: true
            Label {
              ui: root.ui
              text: "★"
              color: root.ui.accent
              font.pixelSize: root.ui.fs.body
            }
          }
        }
      }
    }
    Label {
      ui: root.ui
      anchors.verticalCenter: parent.verticalCenter
      text: Store.starsText(starRow.stars)
      font.pixelSize: root.ui.fs.caption
    }
  }

  // ------------------------------------------------------------ catalog

  // Back and the search, then the tabs: the catalog is one list, found by what
  // you type and narrowed to one tab.
  Item {
    id: bar
    width: parent.width
    height: 48

    Btn {
      id: back
      anchors.left: parent.left
      anchors.leftMargin: root.ui.space
      anchors.verticalCenter: parent.verticalCenter
      ui: root.ui
      text: root.ui.t("common.back")
      onClicked: root.app.setTab("board")
    }

    Rectangle {
      id: searchBox
      anchors.left: back.right
      anchors.leftMargin: 6
      anchors.right: parent.right
      anchors.rightMargin: root.ui.space
      anchors.verticalCenter: parent.verticalCenter
      height: root.ui.control
      color: "transparent"
      border.width: 1
      border.color: search.activeFocus ? root.ui.accent : root.ui.border

      TextInput {
        id: search
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        verticalAlignment: TextInput.AlignVCenter
        text: root.query
        onTextEdited: root.query = text
        color: root.ui.fg
        selectionColor: root.ui.accent
        font.family: root.ui.font
        font.pixelSize: root.ui.fs.small
        clip: true
        Keys.onEscapePressed: (event) => { root.query = ""; search.focus = false; event.accepted = true }
      }
      // The hand over the search, as over everything else here that takes a click; the click itself goes to the input.
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.PointingHandCursor
      }
      Label {
        ui: root.ui
        anchors.fill: search
        verticalAlignment: Text.AlignVCenter
        visible: !search.text
        text: (root.widgets.length ? root.ui.t("store.searchCount", [root.widgets.length]) : root.ui.t("store.search")) + "  /"
        color: root.ui.muted
      }
    }
  }

  // The phone's tabs, each with how many it holds, in one row that scrolls
  // sideways: by dragging, or with the wheel, which a mouse has only the one of.
  Flickable {
    id: cats
    anchors { top: bar.bottom; left: parent.left; right: parent.right; leftMargin: root.ui.space; rightMargin: root.ui.space }
    visible: root.widgets.length > 0
    height: visible ? root.ui.control + 6 : 0
    contentWidth: chips.implicitWidth
    contentHeight: root.ui.control
    flickableDirection: Flickable.HorizontalFlick
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    Row {
      id: chips
      spacing: 6

      Repeater {
        model: root.tabs
        delegate: Btn {
          required property var modelData
          ui: root.ui
          text: Store.tabLabel(modelData, root.tabName(modelData.name))
          selected: root.tab === modelData.name
          onClicked: { root.tab = modelData.name; cards.positionViewAtBeginning() }
        }
      }
    }

    WheelHandler {
      acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
      onWheel: (event) => {
        var d = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y) ? event.angleDelta.x : event.angleDelta.y
        cats.contentX = Math.max(0, Math.min(Math.max(0, cats.contentWidth - cats.width), cats.contentX - d))
      }
    }
  }

  GridView {
    id: cards
    // Cards keep 6 px each side, so the edges match the gaps between them.
    anchors { top: cats.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: 6; rightMargin: 6 }
    readonly property int perRow: Math.max(2, Math.floor(width / 300))
    cellWidth: Math.floor(width / cards.perRow)
    // The preview at the store's 16:10, then the name, author and two lines.
    cellHeight: Math.round((cellWidth - 14) * 0.62) + 116
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: root.shown

    delegate: Item {
      id: card
      required property var modelData
      readonly property string state_: root.statusOf(card.modelData)
      width: cards.cellWidth
      height: cards.cellHeight

      Rectangle {
        anchors.fill: parent
        anchors.margins: 6
        color: hover.containsMouse ? root.ui.alpha(root.ui.fg, 0.04) : "transparent"
        border.width: 1
        border.color: root.current && root.current.id === card.modelData.id ? root.ui.accent : root.ui.border

        Rectangle {
          id: shot
          x: 1; y: 1
          width: parent.width - 2
          height: Math.round(width * 0.62)
          color: root.ui.surface

          StorePreview {
            app: root.app
            anchors.fill: parent
            anchors.margins: 10
            url: Store.preview(card.modelData, root.app.themeName) ? root.app.store + "/" + Store.preview(card.modelData, root.app.themeName) : ""
          }
        }

        Column {
          anchors { top: shot.bottom; left: parent.left; right: parent.right; margins: 12 }
          spacing: 4

          Label {
            ui: root.ui
            width: parent.width
            text: card.modelData.name
            font.pixelSize: root.ui.fs.title
            elide: Text.ElideRight
          }
          Item {
            width: parent.width
            height: by.implicitHeight
            Label {
              id: by
              ui: root.ui
              anchors.left: parent.left
              anchors.right: rated.left
              anchors.rightMargin: 6
              text: root.ui.t("store.by", [card.modelData.author])
              color: root.ui.muted
              font.pixelSize: root.ui.fs.caption
              elide: Text.ElideRight
            }
            // As the launcher lists it: the number, then a star; the page says what rated it.
            Label {
              id: rated
              ui: root.ui
              readonly property var rating: root.ratings[card.modelData.id] || null
              anchors.right: badge.left
              anchors.rightMargin: badge.text ? 8 : 0
              text: rating ? Store.starsText(rating.stars) + " ★" : ""
              color: root.ui.muted
              font.pixelSize: root.ui.fs.caption
            }
            Label {
              id: badge
              ui: root.ui
              anchors.right: parent.right
              text: card.state_ === "install" ? "" : root.ui.t(card.state_ === "installed" ? "store.badgeInstalled" : card.state_ === "newer" ? "store.badgeNewer" : "store.badgeUpdate")
              color: card.state_ === "installed" ? root.ui.green : card.state_ === "newer" ? root.ui.muted : root.ui.yellow
              font.pixelSize: root.ui.fs.caption
            }
          }
          Label {
            ui: root.ui
            width: parent.width
            text: card.modelData.description || ""
            color: root.ui.muted
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
          }
        }

        MouseArea {
          id: hover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.openPage(card.modelData)
        }
      }
    }
  }

  Column {
    anchors.centerIn: cards
    spacing: root.ui.space
    visible: root.loading || !!root.error || (!root.shown.length && root.widgets.length)

    Label {
      ui: root.ui
      anchors.horizontalCenter: parent.horizontalCenter
      text: root.loading ? root.ui.t("store.loading") : root.error
        || (root.query && root.tab === "all" ? root.ui.t("store.noMatch", [root.query])
        : root.query ? root.ui.t("store.noMatchIn", [root.query, root.tabName(root.tab)])
        : root.tab === "new" ? root.ui.t("store.noNew") : root.tab === "installed" ? root.ui.t("store.noneInstalled")
        : root.ui.t("store.nothingIn", [root.tabName(root.tab)]))
      color: root.error ? root.ui.red : root.ui.muted
      font.pixelSize: root.ui.fs.body
    }
    Btn {
      anchors.horizontalCenter: parent.horizontalCenter
      ui: root.ui
      visible: !!root.error
      text: root.ui.t("store.tryAgain")
      onClicked: root.load(true)
    }
  }

  // ------------------------------------------------------------ a widget's page

  Rectangle {
    anchors.fill: parent
    visible: !!root.current
    color: root.ui.alpha(root.ui.bg, 0.6)
    MouseArea { anchors.fill: parent; onClicked: root.current = null }
  }

  Rectangle {
    id: panel
    // Over the whole store, its Back exactly where the catalog's is.
    anchors.fill: parent
    visible: !!root.current
    color: root.ui.bg

    MouseArea { anchors.fill: parent }

    readonly property var w: root.current || ({})
    readonly property string state_: root.current ? root.statusOf(root.current) : "install"
    readonly property var record: root.current ? root.app.records[root.current.id] || null : null

    Item {
      id: pageBar
      width: parent.width
      height: bar.height

      Btn {
        id: closeBtn
        anchors.left: parent.left
        anchors.leftMargin: root.ui.space
        anchors.verticalCenter: parent.verticalCenter
        ui: root.ui
        text: root.ui.t("common.back")
        onClicked: root.current = null
      }
      Label {
        ui: root.ui
        anchors.left: closeBtn.right
        anchors.leftMargin: root.ui.space
        anchors.right: parent.right
        anchors.rightMargin: root.ui.space
        anchors.verticalCenter: parent.verticalCenter
        text: panel.w.name || ""
        font.pixelSize: root.ui.fs.heading
        elide: Text.ElideRight
      }
    }

    Flickable {
      id: page
      anchors { top: pageBar.bottom; left: parent.left; bottom: parent.bottom }
      anchors.leftMargin: root.ui.space
      anchors.topMargin: root.ui.space / 2
      anchors.bottomMargin: actions.height + root.ui.space * 2
      width: Math.min(parent.width - 2 * root.ui.space, 640)
      contentHeight: body.height
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: body
        width: page.width
        spacing: root.ui.space


        Label {
          ui: root.ui
          width: parent.width
          text: root.ui.t("store.by", [panel.w.author || ""]) + "  ·  " + (panel.w.version || "") + "  ·  " + (panel.w.license || "")
            + "  ·  " + (panel.w.size ? panel.w.size[0] + "x" + panel.w.size[1] : "") + "  ·  " + (panel.w.category || root.ui.t("store.other"))
          color: root.ui.muted
          font.pixelSize: root.ui.fs.caption
          wrapMode: Text.Wrap
        }

        // The store's AI ranking (tools/rank.py in omarchy-widgets), not
        // people's votes; a click says so and lists each model's stars.
        Column {
          id: aiRating
          readonly property var rating: root.current ? root.ratings[root.current.id] || null : null
          visible: !!rating
          width: parent.width
          spacing: root.ui.space / 2

          Item {
            width: rateRow.implicitWidth
            height: rateRow.implicitHeight
            Row {
              id: rateRow
              spacing: 8
              StarRow { stars: aiRating.rating ? aiRating.rating.stars : 0 }
              Label {
                ui: root.ui
                anchors.verticalCenter: parent.verticalCenter
                text: root.ui.t("store.aiRating")
                color: rateHover.containsMouse ? root.ui.fg : root.ui.muted
                font.pixelSize: root.ui.fs.caption
              }
            }
            MouseArea {
              id: rateHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.explaining = !root.explaining
            }
          }
        }

        Rectangle {
          width: parent.width
          height: 220
          color: root.ui.surface
          StorePreview {
            app: root.app
            anchors.fill: parent
            anchors.margins: 12
            url: root.current && Store.preview(root.current, root.app.themeName) ? root.app.store + "/" + Store.preview(root.current, root.app.themeName) : ""
          }
        }

        Label {
          ui: root.ui
          width: parent.width
          text: panel.w.description || ""
          font.pixelSize: root.ui.fs.body
          wrapMode: Text.Wrap
        }

        Label {
          ui: root.ui
          visible: panel.state_ === "newer"
          width: parent.width
          text: root.ui.t(panel.record ? "store.updateNeedsOwl" : "store.widgetNeedsOwl", [panel.w.owl || 1, OwlJs.LEVEL])
          color: root.ui.yellow
          wrapMode: Text.Wrap
        }

        Label {
          ui: root.ui
          visible: panel.state_ === "review"
          width: parent.width
          text: root.ui.t("store.review")
          color: root.ui.yellow
          wrapMode: Text.Wrap
        }

        Label {
          ui: root.ui
          text: root.ui.t((panel.w.commands || []).length ? "store.runs" : "store.runsNothing")
          font.pixelSize: root.ui.fs.title
        }

        Repeater {
          model: panel.w.commands || []
          delegate: Rectangle {
            required property string modelData
            width: body.width
            height: cmd.implicitHeight + 16
            color: root.ui.surface
            Label {
              id: cmd
              ui: root.ui
              x: 8; y: 8
              width: parent.width - 16
              text: modelData
              font.pixelSize: root.ui.fs.caption
              wrapMode: Text.WrapAnywhere
              textFormat: Text.PlainText
            }
          }
        }

        Label {
          ui: root.ui
          visible: !!(panel.w.requires && panel.w.requires.pacman && panel.w.requires.pacman.length)
          width: parent.width
          text: root.ui.t("store.needs", [panel.w.requires && panel.w.requires.pacman ? panel.w.requires.pacman.map(function(p) {
            return root.missing.indexOf(p) >= 0 ? root.ui.t("store.notInstalled", [p]) : p
          }).join("  ") : ""])
          color: root.missing.length ? root.ui.yellow : root.ui.muted
          wrapMode: Text.Wrap
        }

        Label {
          ui: root.ui
          width: parent.width
          text: root.ui.t("store.warning")
          color: root.ui.muted
          font.pixelSize: root.ui.fs.caption
          wrapMode: Text.Wrap
        }
      }
    }

    // A second line where a language's words need it.
    Flow {
      id: actions
      anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: root.ui.space }
      spacing: 6

      Btn {
        ui: root.ui
        visible: panel.state_ !== "installed" && panel.state_ !== "newer"
        // No digest to bind the download to, or packages that aren't names: not offered.
        enabled: !root.busy && Store.installable(panel.w)
        primary: true
        text: root.busy ? root.ui.t("store.installing") : root.actionLabel(panel.state_)
        onClicked: root.install()
      }
      Btn {
        ui: root.ui
        visible: !!panel.record && root.missing.length > 0
        text: root.ui.t("store.installPackages")
        onClicked: root.installPackages()
      }
      Btn {
        ui: root.ui
        visible: !!panel.record
        enabled: !root.busy
        text: root.ui.t("store.remove")
        onClicked: root.uninstall()
      }
      Btn {
        ui: root.ui
        text: root.ui.t("store.source")
        onClicked: root.app.openUrl("https://github.com/" + root.app.repo + "/tree/main/widgets/" + (panel.w.id || ""))
      }
    }

    // What the rating is, as the phone's dialog says it: an AI's comparison,
    // not people's reviews, and each model's own stars.
    Rectangle {
      anchors.fill: parent
      visible: root.explaining && !!aiRating.rating
      color: root.ui.alpha(root.ui.bg, 0.7)
      MouseArea { anchors.fill: parent; onClicked: root.explaining = false }

      Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * root.ui.space, 440)
        height: how.implicitHeight + 2 * root.ui.space
        color: root.ui.bg
        border.width: 1
        border.color: root.ui.border
        MouseArea { anchors.fill: parent }

        Column {
          id: how
          x: root.ui.space; y: root.ui.space
          width: parent.width - 2 * root.ui.space
          spacing: root.ui.space

          Label {
            ui: root.ui
            text: root.ui.t("store.aiRating")
            font.pixelSize: root.ui.fs.title
          }
          Label {
            ui: root.ui
            width: parent.width
            text: root.ui.t("store.aiRatingHow")
            color: root.ui.muted
            wrapMode: Text.Wrap
          }
          Label {
            ui: root.ui
            text: root.ui.t("store.rankedBy")
            color: root.ui.muted
            font.pixelSize: root.ui.fs.caption
          }
          Repeater {
            model: aiRating.rating ? aiRating.rating.by : []
            delegate: Item {
              required property var modelData
              width: how.width
              height: byStars.height
              Label {
                ui: root.ui
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.name
                font.pixelSize: root.ui.fs.body
              }
              StarRow { id: byStars; anchors.right: parent.right; stars: modelData.stars }
            }
          }
          Item {
            width: parent.width
            height: closeRating.height
            Btn {
              id: closeRating
              anchors.right: parent.right
              ui: root.ui
              primary: true
              text: root.ui.t("common.close")
              onClicked: root.explaining = false
            }
          }
        }
      }
    }
  }
}
