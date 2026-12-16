import QtQuick
import QtQuick.Controls
import qs.Commons
import "../components"

Flickable {
  id: page
  required property var root
  required property var theme
  required property var transfersModel

  width: parent ? parent.width : Style.space(356)
  implicitHeight: Math.min(col.implicitHeight, Style.space(560))
  contentWidth: width
  contentHeight: col.implicitHeight
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
  TouchpadScroll { flickable: page }

  Column {
    id: col
    width: parent.width
    spacing: Style.space(10)

    // Error banner
    BentoCard {
      visible: root.lsError !== ""
      theme: page.theme
      width: parent.width
      implicitHeight: lsErrTxt.implicitHeight + Style.space(14)
      padding: Style.space(7)
      border.color: theme.urgent

      Text {
        id: lsErrTxt
        width: parent.width
        textFormat: Text.PlainText
        text: root.lsError
        color: theme.urgent
        font.family: theme.uiFontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
      }
    }

    // Active Transfers Progress Section
    SectionLabel {
      visible: transfersModel.count > 0
      theme: page.theme
      accentColor: true
      text: root.tr("ls.transfers", transfersModel.count)
    }

    Repeater {
      model: transfersModel
      delegate: BentoCard {
        required property string tid
        required property string direction
        required property string peerAlias
        required property string fileName
        required property int filesDone
        required property int filesTotal
        required property real bytesTransferred
        required property real totalBytes
        required property real percent
        required property string status
        theme: page.theme
        width: col.width
        implicitHeight: lsTxCol.implicitHeight + Style.space(18)
        active: true
        padding: Style.space(9)

        Column {
          id: lsTxCol
          width: parent.width
          spacing: Style.space(6)

          Item {
            width: parent.width
            height: Style.space(18)

            Text {
              anchors.left: parent.left
              anchors.right: lsTxPct.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: (direction === "send" ? "󰒊  " : "󰇚  ")
                + root.tr(direction === "send" ? "ls.sending" : "ls.receiving", peerAlias)
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              font.weight: Font.DemiBold
              elide: Text.ElideRight
            }

            Text {
              id: lsTxPct
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: status === "waiting" ? "…" : (Math.round(percent) + "%")
              color: theme.accent
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
              font.weight: Font.Bold
            }
          }

          // Squared-corner progress bar matching Omarchy theme
          Rectangle {
            width: parent.width
            height: Style.space(6)
            radius: Math.min(theme.radius, height / 2)
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.14)
            clip: true

            Rectangle {
              height: parent.height
              width: status === "waiting"
                ? parent.width * 0.25
                : Math.max(height, parent.width * Math.max(0, Math.min(1, percent / 100.0)))
              radius: Math.min(theme.radius, height / 2)
              color: theme.accent

              Behavior on width {
                NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
              }
            }
          }

          Item {
            width: parent.width
            height: Style.space(16)

            Text {
              anchors.left: parent.left
              anchors.right: lsTxBytes.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: filesTotal > 1 ? (filesTotal + " files") : fileName
              color: theme.dimFg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideMiddle
            }

            Text {
              id: lsTxBytes
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: status === "waiting"
                ? root.tr("ls.waiting")
                : (root.lsFormatBytes(bytesTransferred) + " / " + root.lsFormatBytes(totalBytes))
              color: theme.dimFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }

    // Device Details Card
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: lsDevCardCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: lsDevCardCol
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: root.tr("ls.thisDevice")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
        }

        // Device Name + inline edit
        Item {
          width: parent.width
          height: Style.space(26)

          Row {
            visible: !root.lsEditingAlias
            anchors.fill: parent
            spacing: Style.space(6)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - lsEditBtn.width - Style.space(6)
              textFormat: Text.PlainText
              text: root.lsAlias || "Omarchy PC"
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.body
              font.weight: Font.DemiBold
              elide: Text.ElideRight
            }

            PillButton {
              id: lsEditBtn
              theme: page.theme
              anchors.verticalCenter: parent.verticalCenter
              text: "󰏫"
              onClicked: {
                root.lsAliasDraft = root.lsAlias
                root.lsEditingAlias = true
                lsAliasInput.forceActiveFocus()
              }
            }
          }

          Row {
            visible: root.lsEditingAlias
            anchors.fill: parent
            spacing: Style.space(6)

            Rectangle {
              width: parent.width - lsSaveAliasBtn.width - Style.space(6)
              height: parent.height
              radius: Math.min(theme.radius, 4)
              color: Qt.rgba(0, 0, 0, 0.25)
              border.width: 1
              border.color: theme.accent

              TextInput {
                id: lsAliasInput
                anchors.fill: parent
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                verticalAlignment: TextInput.AlignVCenter
                text: root.lsAliasDraft
                color: theme.fg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.bodySmall
                clip: true
                onAccepted: root.saveLsAlias(text)
              }
            }

            PillButton {
              id: lsSaveAliasBtn
              theme: page.theme
              height: parent.height
              active: true
              text: "󰄬"
              onClicked: root.saveLsAlias(lsAliasInput.text)
            }
          }
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: "IP: " + (root.lsIp || "—") + ":" + root.lsPort + (root.lsShortFp ? "  ·  ID: " + root.lsShortFp : "")
          color: theme.dimFg
          font.family: theme.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }

        Item {
          width: parent.width
          height: Style.space(26)

          Text {
            anchors.left: parent.left
            anchors.right: lsFolderBtns.left
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "󰉋  " + root.lsShortPath(root.lsSaveDir)
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideMiddle
          }

          Row {
            id: lsFolderBtns
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            PillButton {
              theme: page.theme
              text: root.tr("ls.open")
              onClicked: root.openLsSaveDir()
            }
            PillButton {
              theme: page.theme
              text: root.tr("ls.change")
              onClicked: root.pickLsSaveDir()
            }
          }
        }

        Row {
          width: parent.width
          topPadding: Style.space(2)
          spacing: Style.space(6)
          readonly property real halfW: Math.floor((width - spacing) / 2)

          PillButton {
            theme: page.theme
            width: parent.halfW
            height: Style.space(28)
            active: root.lsAutostart
            text: root.tr("ls.autostart")
            onClicked: root.toggleLsAutostart()
          }

          PillButton {
            theme: page.theme
            width: parent.halfW
            height: Style.space(28)
            active: root.lsAutoAcceptAll
            text: root.tr("ls.autoAcceptAll")
            onClicked: root.toggleLsAutoAcceptAll()
          }
        }
      }
    }

    // Nearby Devices
    SectionLabel {
      theme: page.theme
      text: root.tr("ls.nearby", root.lsPeers.length)
      actionVisible: root.lsRunning
      actionText: "󰑐 " + root.tr("ls.scan")
      onActionClicked: root.scanLocalSend()
    }

    Text {
      visible: root.lsPeers.length === 0
      width: parent.width
      textFormat: Text.PlainText
      text: root.lsRunning ? root.tr("ls.emptyOn") : root.tr("ls.emptyOff")
      color: theme.dimFg
      font.family: theme.uiFontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.Wrap
    }

    Repeater {
      model: root.lsPeers
      delegate: BentoCard {
        required property var modelData
        theme: page.theme
        width: col.width
        height: Style.space(48)
        active: !!modelData.isRemembered
        padding: Style.space(8)

        Row {
          anchors.fill: parent
          spacing: Style.space(8)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.lsDeviceGlyph(modelData.deviceType)
            color: modelData.isRemembered ? theme.accent : theme.fg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.title
          }

          Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Style.space(24) - lsPeerBtns.width - Style.space(16)
            spacing: 1

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: String(modelData.alias || modelData.ip || "")
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              font.weight: Font.DemiBold
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: (modelData.deviceModel ? String(modelData.deviceModel) + " · " : "") + String(modelData.ip || "")
              color: theme.dimFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          Row {
            id: lsPeerBtns
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            PillButton {
              visible: !!modelData.verified || !!modelData.isRemembered
              theme: page.theme
              active: !!modelData.isRemembered
              text: modelData.isRemembered ? "󰓎" : "󰓒"
              onClicked: {
                if (modelData.isRemembered) root.forgetLsDevice(modelData.fingerprint)
                else root.rememberLsPeer(modelData)
              }
            }

            PillButton {
              theme: page.theme
              active: true
              text: "󰒊 " + root.tr("ls.send")
              onClicked: root.sendLsToPeer(modelData)
            }
          }
        }
      }
    }

    // Remembered Devices
    SectionLabel {
      theme: page.theme
      text: root.tr("ls.remembered", root.lsRemembered.length)
    }

    Text {
      visible: root.lsRemembered.length === 0
      width: parent.width
      textFormat: Text.PlainText
      text: root.tr("ls.rememberedEmpty")
      color: theme.dimFg
      font.family: theme.uiFontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.Wrap
    }

    Repeater {
      model: root.lsRemembered
      delegate: BentoCard {
        required property var modelData
        theme: page.theme
        width: col.width
        height: Style.space(44)
        padding: Style.space(8)

        Row {
          anchors.fill: parent
          spacing: Style.space(8)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "󰕥"
            color: theme.accent
            font.family: theme.fontFamily
            font.pixelSize: Style.font.body
          }

          Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Style.space(20) - lsForgetBtn.width - Style.space(16)
            spacing: 0

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: String(modelData.alias || "Device")
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              font.weight: Font.Medium
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: (modelData.deviceModel ? String(modelData.deviceModel) + " · " : "") + String(modelData.fingerprint || "").slice(0, 8)
              color: theme.dimFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          PillButton {
            id: lsForgetBtn
            theme: page.theme
            anchors.verticalCenter: parent.verticalCenter
            text: "󰅖"
            onClicked: root.forgetLsDevice(modelData.fingerprint)
          }
        }
      }
    }

    // Recent Received
    SectionLabel {
      visible: root.lsRecent.length > 0
      theme: page.theme
      text: root.tr("ls.recent", root.lsRecent.length)
      actionVisible: true
      actionText: root.tr("ls.clear")
      onActionClicked: root.runLocalSendCli(["clear-recent"])
    }

    Repeater {
      model: root.lsRecent.slice(0, 5)
      delegate: BentoCard {
        required property var modelData
        theme: page.theme
        width: col.width
        height: Style.space(42)
        clickable: true
        padding: Style.space(8)
        onClicked: root.openLsRecentItem(modelData)

        Row {
          anchors.fill: parent
          spacing: Style.space(8)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: modelData.isText ? "󰆏" : "󰈤"
            color: theme.dimFg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.body
          }

          Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Style.space(24)
            spacing: 0

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: String(modelData.fileName || "")
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideMiddle
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: String(modelData.sender || "") + " · " + root.lsFormatBytes(modelData.size)
              color: theme.dimFg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
        }
      }
    }
  }
}
