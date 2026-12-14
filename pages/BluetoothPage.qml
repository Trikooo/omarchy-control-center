import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import "../components"

Flickable {
  id: page
  required property var root
  required property var theme

  readonly property int totalCount: root.btConnected.length + root.btPaired.length + root.btDiscovered.length

  width: parent ? parent.width : Style.space(356)
  implicitHeight: Math.min(col.implicitHeight, Style.space(560))
  contentWidth: width
  contentHeight: col.implicitHeight
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

  Column {
    id: col
    width: parent.width
    spacing: Style.space(8)

    // Top Scan Bar
    SectionLabel {
      theme: page.theme
      text: root.btEnabled
        ? (root.btConnected.length > 0 ? root.tr("bt.connected", root.btConnected.length) : root.tr("bt.devices", page.totalCount))
        : root.tr("bt.off")
      actionVisible: root.btEnabled
      actionActive: root.btDiscovering
      actionText: root.btDiscovering ? ("󰂰 " + root.tr("bt.searching")) : ("󰂯 " + root.tr("bt.search"))
      onActionClicked: root.toggleBtScan()
    }

    Text {
      visible: root.btEnabled && page.totalCount === 0
      width: parent.width
      textFormat: Text.PlainText
      text: root.btDiscovering ? root.tr("bt.searching") : root.tr("bt.empty")
      color: theme.dimFg
      font.family: theme.uiFontFamily
      font.pixelSize: Style.font.caption
    }

    // --- 1. Connected Devices (with live battery bar + Disconnect) ---
    Repeater {
      model: root.btEnabled ? root.btConnected : []
      delegate: BentoCard {
        required property var modelData
        readonly property string pendingTxt: root.btPending[modelData.address] ? String(root.btPending[modelData.address]) : ""
        readonly property bool lowBatt: modelData.batteryAvailable && modelData.batteryPercent <= 20

        theme: page.theme
        width: col.width
        implicitHeight: connCol.implicitHeight + Style.space(20)
        padding: Style.space(10)
        active: true
        clickable: true
        onClicked: root.toggleBtDevice(modelData)

        Column {
          id: connCol
          width: parent.width
          spacing: Style.space(7)

          RowLayout {
            width: parent.width
            spacing: Style.space(10)

            IconBadge {
              theme: page.theme
              size: Style.space(30)
              iconText: modelData.glyph
              active: true
              interactive: false
              Layout.alignment: Qt.AlignVCenter
            }

            Column {
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignVCenter
              spacing: 1

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: modelData.name
                color: theme.fg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.bodySmall
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: pendingTxt !== ""
                  ? pendingTxt
                  : (root.tr("common.connected") + (modelData.batteryAvailable ? (" · " + modelData.batteryPercent + "%") : ""))
                color: lowBatt ? theme.urgent : theme.accent
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                elide: Text.ElideRight
              }
            }

            PillButton {
              theme: page.theme
              text: root.tr("net.disconnect")
              Layout.alignment: Qt.AlignVCenter
              onClicked: root.toggleBtDevice(modelData)
            }
          }

          // Live squared battery bar (when device reports battery over BlueZ)
          Rectangle {
            visible: !!modelData.batteryAvailable
            width: parent.width
            height: Style.space(4)
            radius: Math.min(theme.radius, 2)
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.12)
            clip: true

            Rectangle {
              height: parent.height
              width: Math.max(Style.space(3), parent.width * Math.max(0, Math.min(1, Number(modelData.batteryPercent || 0) / 100.0)))
              color: lowBatt ? theme.urgent : theme.accent
              Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
            }
          }
        }
      }
    }

    // --- 2. Paired Devices (click to Connect, hover × to Forget) ---
    SectionLabel {
      visible: root.btEnabled && root.btPaired.length > 0
      theme: page.theme
      text: root.tr("bt.pairedSection", root.btPaired.length)
    }

    Repeater {
      model: root.btEnabled ? root.btPaired : []
      delegate: BentoCard {
        required property var modelData
        readonly property string pendingTxt: root.btPending[modelData.address] ? String(root.btPending[modelData.address]) : ""

        theme: page.theme
        width: col.width
        height: Style.space(46)
        padding: Style.space(10)
        clickable: true
        onClicked: root.toggleBtDevice(modelData)

        RowLayout {
          anchors.fill: parent
          spacing: Style.space(10)

          Text {
            textFormat: Text.PlainText
            text: modelData.glyph
            color: theme.fg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.title
            Layout.alignment: Qt.AlignVCenter
          }

          Column {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 1

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: modelData.name
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: pendingTxt !== "" ? pendingTxt : root.tr("bt.paired")
              color: pendingTxt !== "" ? theme.accent : theme.dimFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption - 1
              elide: Text.ElideRight
            }
          }

          IconBadge {
            theme: page.theme
            size: Style.space(24)
            iconText: "󰅖"
            active: false
            Layout.alignment: Qt.AlignVCenter
            onClicked: root.forgetBtDevice(modelData)
          }
        }
      }
    }

    // --- 3. Nearby Discovered Devices ---
    SectionLabel {
      visible: root.btEnabled && root.btDiscovered.length > 0
      theme: page.theme
      text: root.tr("bt.nearbySection", root.btDiscovered.length)
    }

    Repeater {
      model: root.btEnabled ? root.btDiscovered : []
      delegate: DeviceRow {
        required property var modelData
        theme: page.theme
        width: col.width
        iconText: modelData.glyph
        title: modelData.name
        active: false
        statusText: root.btPending[modelData.address] ? String(root.btPending[modelData.address]) : root.tr("bt.pair")
        onClicked: root.toggleBtDevice(modelData)
      }
    }
  }
}
