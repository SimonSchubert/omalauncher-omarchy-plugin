import QtQuick
import "Share.js" as Share

// Sharing a widget, as the phone's share screen has it: its source, its QR code
// to scan with the phone's camera, the link, and, for your own widgets, the way
// into the store. What the buttons do is the board's.
Item {
  id: root

  property var ui
  // The board's `sharing`; null when nothing is being shared.
  property var sharing: null
  // Your own widget, not one from the store: it can be published.
  property bool own: true

  signal dismissed()
  signal copyLink()
  signal copyCode()
  signal upload()
  signal checkSecrets()
  signal publish()

  readonly property string source: root.sharing ? root.sharing.text : ""
  readonly property string link: root.sharing ? root.sharing.link : ""
  readonly property bool hasCode: !!root.sharing && root.sharing.png !== ""
  // Uploaded, but without a code: its link is all there is of it.
  readonly property string uploaded: root.sharing ? root.sharing.uploaded : ""
  readonly property bool sendable: Share.sendable(root.link)
  property bool showSource: false
  readonly property int shareId: root.sharing ? root.sharing.id : 0
  onShareIdChanged: { root.showSource = false; scroll.contentY = 0 }

  visible: !!root.sharing

  Rectangle {
    anchors.fill: parent
    color: root.ui.alpha(root.ui.bg, 0.7)
    MouseArea { anchors.fill: parent; onClicked: root.dismissed() }
  }

  Rectangle {
    id: card
    readonly property real pad: 2 * root.ui.space
    anchors.centerIn: parent
    width: Math.min(root.width - 2 * root.ui.space, root.showSource ? 900 : 480 + 2 * card.pad)
    height: Math.min(root.height - 2 * root.ui.space, head.height + scroll.contentHeight + close.height + 2 * root.ui.space + 2 * card.pad)
    color: root.ui.bg
    border.width: 2
    border.color: root.ui.border

    MouseArea { anchors.fill: parent }

    Label {
      id: head
      ui: root.ui
      anchors { top: parent.top; left: parent.left; right: parent.right; margins: card.pad }
      text: root.sharing ? root.ui.t("share.title", [root.sharing.name]) : ""
      elide: Text.ElideRight
      font.pixelSize: root.ui.fs.title
    }

    Flickable {
      id: scroll
      anchors { top: head.bottom; bottom: close.top; left: parent.left; right: parent.right
        topMargin: root.ui.space; bottomMargin: root.ui.space; leftMargin: card.pad; rightMargin: card.pad }
      contentWidth: width
      contentHeight: body.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: body
        width: scroll.width
        spacing: root.ui.space

        Row {
          spacing: 6
          visible: root.source !== ""
          Btn { ui: root.ui; text: root.ui.t(root.showSource ? "share.hideFile" : "share.showFile"); onClicked: root.showSource = !root.showSource }
          Btn { ui: root.ui; visible: root.showSource; text: root.ui.t("share.checkSecrets"); onClicked: root.checkSecrets() }
        }

        Rectangle {
          visible: root.showSource
          width: parent.width
          height: Math.min(code.implicitHeight + 12, Math.max(160, root.height * 0.5))
          color: root.ui.surface
          Flickable {
            anchors.fill: parent
            anchors.margins: 6
            contentWidth: code.implicitWidth
            contentHeight: code.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            TextEdit {
              id: code
              text: root.showSource ? Share.shown(root.source) : ""
              textFormat: TextEdit.PlainText
              readOnly: true
              selectByMouse: true
              color: root.ui.fg
              selectionColor: root.ui.accent
              selectedTextColor: root.ui.onAccent
              font.family: root.ui.font
              font.pixelSize: root.ui.fs.small
            }
          }
        }

        Label {
          ui: root.ui
          width: parent.width
          visible: !!root.sharing && !root.sharing.error && root.link === ""
          text: root.ui.t("share.making")
          color: root.ui.muted
        }

        Label {
          ui: root.ui
          width: parent.width
          visible: text !== ""
          text: !root.sharing ? "" : root.sharing.error || (root.uploaded ? root.sharing.uploadError : "")
          color: root.ui.red
          wrapMode: Text.Wrap
        }

        // Black on white whatever the theme: what phone cameras read best.
        Rectangle {
          visible: root.hasCode
          anchors.horizontalCenter: parent.horizontalCenter
          // As large as fits: a long widget makes a dense code.
          width: Math.max(160, Math.min(480, root.height - 360, parent.width))
          height: width
          color: "white"
          Image {
            anchors.fill: parent
            anchors.margins: 8
            source: root.sharing ? root.sharing.png : ""
            fillMode: Image.PreserveAspectFit
            smooth: false
            cache: false
          }
        }

        // Too big for one code: uploading it is yours to ask for.
        Rectangle {
          visible: root.link !== "" && !root.hasCode && root.uploaded === ""
          width: parent.width
          height: offer.implicitHeight + 4 * root.ui.space
          color: "transparent"
          border.width: 1
          border.color: root.ui.border
          Column {
            id: offer
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: root.ui.space }
            spacing: root.ui.space / 2
            Btn {
              ui: root.ui
              anchors.horizontalCenter: parent.horizontalCenter
              primary: true
              enabled: !(root.sharing && root.sharing.uploading)
              text: root.ui.t(root.sharing && root.sharing.uploading ? "share.uploading" : "share.getCode")
              onClicked: root.upload()
            }
            Label {
              ui: root.ui
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: root.ui.t("share.uploadOffer")
              color: root.ui.muted
              wrapMode: Text.Wrap
            }
            Label {
              ui: root.ui
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              visible: text !== ""
              text: root.sharing ? root.sharing.uploadError : ""
              color: root.ui.red
              wrapMode: Text.Wrap
            }
          }
        }

        Label {
          ui: root.ui
          width: parent.width
          visible: root.link !== ""
          text: root.uploaded ? root.ui.t("share.uploaded", [root.uploaded]) : root.ui.t(!root.hasCode ? (root.sendable ? "share.sendLink" : "share.tooBigLink")
            : root.sharing && root.sharing.pasted ? (root.sendable ? "share.pastedLink" : "share.pasted")
            : "share.scan")
          color: root.ui.muted
          wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        }

        Row {
          spacing: 6
          visible: root.hasCode || root.sendable || root.uploaded !== ""
          Btn { ui: root.ui; visible: root.hasCode; text: root.ui.t("share.copyCode"); onClicked: root.copyCode() }
          Btn { ui: root.ui; visible: root.sendable || root.uploaded !== ""; text: root.ui.t("share.copyLink"); onClicked: root.copyLink() }
        }

        // For everyone, as the phone's Share has it: your own widgets only.
        Column {
          width: parent.width
          spacing: root.ui.space / 2
          visible: root.own

          Rectangle { width: parent.width; height: 1; color: root.ui.border }
          Label {
            ui: root.ui
            text: root.ui.t("share.inStore")
            color: root.ui.accent
            font.pixelSize: root.ui.fs.title
          }
          Label {
            ui: root.ui
            width: parent.width
            text: root.ui.t("share.publishHint")
            color: root.ui.muted
            wrapMode: Text.Wrap
          }
          Btn { ui: root.ui; primary: true; text: root.ui.t("share.publish"); onClicked: root.publish() }
        }
      }
    }

    Btn {
      id: close
      ui: root.ui
      anchors { left: parent.left; bottom: parent.bottom; margins: card.pad }
      text: root.ui.t("common.close")
      onClicked: root.dismissed()
    }
  }
}
