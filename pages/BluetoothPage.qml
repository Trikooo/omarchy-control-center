import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import qs.Ui
import qs.Commons
import "../components"

Flickable {
  id: page
  required property var root
  required property var theme

  readonly property int totalCount: root.btConnected.length + root.btPaired.length + root.btDiscovered.length
  property var expandedAddrs: ({})
  property string copiedAddr: ""

  function isExpanded(addr) {
    var k = String(addr || "").toUpperCase()
    if (Object.prototype.hasOwnProperty.call(expandedAddrs, k)) return !!expandedAddrs[k]
    return root.btConnected.length === 1
  }

  function toggleExpanded(addr) {
    var k = String(addr || "").toUpperCase()
    var next = Object.assign({}, expandedAddrs)
    next[k] = !isExpanded(k)
    expandedAddrs = next
  }

  function detailFor(addr) {
    var k = String(addr || "").toUpperCase()
    return root.btDetails && root.btDetails[k] ? root.btDetails[k] : null
  }

  Timer {
    id: copyToastTimer
    interval: 1600
    repeat: false
    onTriggered: page.copiedAddr = ""
  }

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
    spacing: Style.space(8)

    // Top Scan Bar with clean animated spinner (replaces heavy solid-fill badge)
    Item {
      width: parent.width
      height: Style.space(26)

      Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.btEnabled
          ? (root.btConnected.length > 0 ? root.tr("bt.connected", root.btConnected.length) : root.tr("bt.devices", page.totalCount))
          : root.tr("bt.off")
        color: theme.dimFg
        font.family: theme.uiFontFamily
        font.pixelSize: Style.font.caption
        font.weight: Font.Bold
        font.letterSpacing: 0.8
        verticalAlignment: Text.AlignVCenter
      }

      Rectangle {
        id: scanBtn
        visible: root.btEnabled
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: Style.space(24)
        width: scanRow.implicitWidth + Style.space(16)
        radius: Math.min(theme.radius, height / 2)
        color: scanMouse.containsMouse
          ? theme.cardHoverFill
          : (root.btDiscovering ? theme.cardFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.06))
        border.width: 1
        border.color: root.btDiscovering
          ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.55)
          : (scanMouse.containsMouse ? theme.cardHoverBorder : theme.cardBorder)

        Behavior on color { ColorAnimation { duration: Style.duration(110) } }
        Behavior on border.color { ColorAnimation { duration: Style.duration(130) } }

        Row {
          id: scanRow
          anchors.centerIn: parent
          spacing: Style.space(6)

          // Crisp minimal rotating arc loader while scanning
          Item {
            visible: root.btDiscovering
            width: Style.space(12)
            height: width
            anchors.verticalCenter: parent.verticalCenter

            Shape {
              id: scanSpinner
              anchors.fill: parent
              antialiasing: true
              layer.enabled: true
              layer.samples: 4

              // Subtle full ring track
              ShapePath {
                fillColor: "transparent"
                strokeColor: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.18)
                strokeWidth: 1.6
                PathAngleArc {
                  centerX: scanSpinner.width / 2
                  centerY: scanSpinner.height / 2
                  radiusX: scanSpinner.width / 2 - 1.2
                  radiusY: scanSpinner.height / 2 - 1.2
                  startAngle: 0
                  sweepAngle: 360
                }
              }

              // Active spinning arc
              ShapePath {
                fillColor: "transparent"
                strokeColor: theme.accent
                strokeWidth: 1.8
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                  centerX: scanSpinner.width / 2
                  centerY: scanSpinner.height / 2
                  radiusX: scanSpinner.width / 2 - 1.2
                  radiusY: scanSpinner.height / 2 - 1.2
                  startAngle: -90
                  sweepAngle: 110
                }
              }

              RotationAnimator on rotation {
                from: 0
                to: 360
                duration: 850
                loops: Animation.Infinite
                running: root.btDiscovering && root.opened && root.currentPage === "bluetooth"
              }
            }
          }

          Text {
            visible: !root.btDiscovering
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "󰂯"
            color: theme.dimFg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.btDiscovering ? root.tr("bt.searching") : root.tr("bt.search")
            color: root.btDiscovering ? theme.accent : theme.fg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
          }
        }

        MouseArea {
          id: scanMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.toggleBtScan()
        }
      }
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

    // --- 1. Connected Devices (rich telemetry, battery bar, codec/link, trust, forget) ---
    Repeater {
      model: root.btEnabled ? root.btConnected : []
      delegate: BentoCard {
        id: btCard
        required property var modelData
        readonly property var info: page.detailFor(modelData.address)
        readonly property string pendingTxt: root.btPending[modelData.address] ? String(root.btPending[modelData.address]) : ""
        readonly property int effectiveBattery: {
          if (modelData.batteryAvailable && Number(modelData.batteryPercent) >= 0) return Number(modelData.batteryPercent)
          if (info && info.battery !== undefined && Number(info.battery) >= 0) return Number(info.battery)
          return -1
        }
        readonly property bool hasBattery: effectiveBattery >= 0
        readonly property bool lowBatt: hasBattery && effectiveBattery <= 20
        readonly property bool expanded: page.isExpanded(modelData.address)
        readonly property string profileSummary: {
          if (!info) return ""
          if (info.profile && info.codec) return info.profile + " · " + info.codec
          if (info.profile) return String(info.profile)
          return ""
        }
        readonly property string typeSummary: {
          if (!info) return ""
          var parts = []
          if (info.deviceType) parts.push(info.deviceType)
          if (info.transport) parts.push(info.transport)
          return parts.join(" · ")
        }
        readonly property string statusSummary: {
          if (pendingTxt !== "") return pendingTxt
          var parts = [root.tr("common.connected")]
          if (hasBattery) parts.push(effectiveBattery + "%")
          else if (profileSummary !== "") parts.push(profileSummary)
          else if (info && info.transport) parts.push(info.transport)
          return parts.join(" · ")
        }

        theme: page.theme
        width: col.width
        implicitHeight: connCol.implicitHeight + Style.space(20)
        padding: Style.space(10)
        active: true

        Column {
          id: connCol
          width: parent.width
          spacing: Style.space(8)

          // Header row (click to expand/collapse details; Disconnect button disconnects)
          Item {
            width: parent.width
            implicitHeight: headerRow.implicitHeight
            height: implicitHeight

            RowLayout {
              id: headerRow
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

                RowLayout {
                  width: parent.width
                  spacing: Style.space(4)

                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: modelData.name
                    color: theme.fg
                    font.family: theme.uiFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.weight: Font.DemiBold
                    maximumLineCount: 1
                    elide: Text.ElideRight
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: "󰅀"
                    color: theme.dimFg
                    font.family: theme.fontFamily
                    font.pixelSize: Style.font.caption
                    rotation: btCard.expanded ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
                  }
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: btCard.statusSummary
                  color: btCard.lowBatt ? theme.urgent : theme.accent
                  font.family: theme.fontFamily
                  font.pixelSize: Style.font.caption - 1
                  maximumLineCount: 1
                  elide: Text.ElideRight
                }
              }

              PillButton {
                id: discBtn
                theme: page.theme
                text: root.tr("net.disconnect")
                Layout.alignment: Qt.AlignVCenter
                onClicked: root.toggleBtDevice(modelData)
              }
            }

            MouseArea {
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              anchors.right: headerRow.right
              anchors.rightMargin: discBtn.width + Style.space(10)
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: page.toggleExpanded(modelData.address)
            }
          }

          // Live battery bar (when BlueZ or UPower reports battery)
          Rectangle {
            visible: btCard.hasBattery
            width: parent.width
            height: Style.space(4)
            radius: Math.min(theme.radius, 2)
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.12)
            clip: true

            Rectangle {
              height: parent.height
              width: Math.max(Style.space(3), parent.width * Math.max(0, Math.min(1, btCard.effectiveBattery / 100.0)))
              color: btCard.lowBatt ? theme.urgent : theme.accent
              Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
            }
          }

          // Expandable device info & quick controls
          Column {
            visible: btCard.expanded
            width: parent.width
            spacing: Style.space(7)

            Rectangle {
              width: parent.width
              height: 1
              color: theme.cardBorder
            }

            // 2-column metadata grid
            GridLayout {
              width: parent.width
              columns: 2
              columnSpacing: Style.space(10)
              rowSpacing: Style.space(6)

              // Type / Transport
              Column {
                Layout.fillWidth: true
                spacing: 1
                Text {
                  textFormat: Text.PlainText
                  text: "DEVICE"
                  color: theme.subtleFg
                  font.family: theme.uiFontFamily
                  font.pixelSize: Style.font.caption - 2
                  font.weight: Font.Bold
                  font.letterSpacing: 0.6
                }
                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: btCard.typeSummary !== "" ? btCard.typeSummary : "Bluetooth"
                  color: theme.fg
                  font.family: theme.uiFontFamily
                  font.pixelSize: Style.font.caption
                  maximumLineCount: 1
                  elide: Text.ElideRight
                }
              }

              // Battery / Profile
              Column {
                Layout.fillWidth: true
                spacing: 1
                Text {
                  textFormat: Text.PlainText
                  text: "BATTERY"
                  color: theme.subtleFg
                  font.family: theme.uiFontFamily
                  font.pixelSize: Style.font.caption - 2
                  font.weight: Font.Bold
                  font.letterSpacing: 0.6
                }
                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: btCard.hasBattery ? (btCard.effectiveBattery + "%") : "Not reported"
                  color: btCard.hasBattery ? (btCard.lowBatt ? theme.urgent : theme.fg) : theme.dimFg
                  font.family: theme.uiFontFamily
                  font.pixelSize: Style.font.caption
                  maximumLineCount: 1
                  elide: Text.ElideRight
                }
              }

              // Profile / Codec (or Signal if RSSI available)
              Column {
                Layout.fillWidth: true
                spacing: 1
                Text {
                  textFormat: Text.PlainText
                  text: btCard.info && btCard.info.codec ? "AUDIO CODEC" : "PROFILE"
                  color: theme.subtleFg
                  font.family: theme.uiFontFamily
                  font.pixelSize: Style.font.caption - 2
                  font.weight: Font.Bold
                  font.letterSpacing: 0.6
                }
                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: btCard.profileSummary !== ""
                    ? btCard.profileSummary
                    : (btCard.info && btCard.info.rssi !== null && btCard.info.rssi !== undefined
                        ? (btCard.info.rssi + " dBm")
                        : "Standard")
                  color: theme.fg
                  font.family: theme.uiFontFamily
                  font.pixelSize: Style.font.caption
                  maximumLineCount: 1
                  elide: Text.ElideRight
                }
              }

              // MAC Address (click to copy)
              Column {
                Layout.fillWidth: true
                spacing: 1
                Text {
                  textFormat: Text.PlainText
                  text: page.copiedAddr === modelData.address ? "COPIED" : "ADDRESS"
                  color: page.copiedAddr === modelData.address ? theme.accent : theme.subtleFg
                  font.family: theme.uiFontFamily
                  font.pixelSize: Style.font.caption - 2
                  font.weight: Font.Bold
                  font.letterSpacing: 0.6
                }
                Item {
                  width: parent.width
                  height: addrText.implicitHeight
                  Text {
                    id: addrText
                    width: parent.width
                    textFormat: Text.PlainText
                    text: modelData.address
                    color: addrMouse.containsMouse ? theme.accent : theme.dimFg
                    font.family: theme.fontFamily
                    font.pixelSize: Style.font.caption - 1
                    maximumLineCount: 1
                    elide: Text.ElideRight
                  }
                  MouseArea {
                    id: addrMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      root.copyTextToClipboard(modelData.address)
                      page.copiedAddr = modelData.address
                      copyToastTimer.restart()
                    }
                  }
                }
              }
            }

            // Signal row when BOTH profile/codec AND live RSSI are present
            RowLayout {
              visible: btCard.profileSummary !== "" && btCard.info && btCard.info.rssi !== null && btCard.info.rssi !== undefined
              width: parent.width
              spacing: Style.space(6)
              Text {
                textFormat: Text.PlainText
                text: "SIGNAL"
                color: theme.subtleFg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.caption - 2
                font.weight: Font.Bold
                font.letterSpacing: 0.6
              }
              Text {
                textFormat: Text.PlainText
                text: btCard.info && btCard.info.rssi !== null && btCard.info.rssi !== undefined ? (btCard.info.rssi + " dBm") : ""
                color: theme.dimFg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
              }
              Item { Layout.fillWidth: true }
            }

            Rectangle {
              width: parent.width
              height: 1
              color: theme.cardBorder
            }

            // Inline actions: Auto-connect (Trusted) + Forget
            RowLayout {
              width: parent.width
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                text: "Trusted"
                color: theme.dimFg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.caption
                Layout.alignment: Qt.AlignVCenter
              }

              ToggleSwitch {
                checked: btCard.info ? !!btCard.info.trusted : true
                foreground: theme.fg
                Layout.alignment: Qt.AlignVCenter
                onToggled: root.setBtTrusted(modelData.address, !(btCard.info ? !!btCard.info.trusted : true))
              }

              Item { Layout.fillWidth: true }

              PillButton {
                theme: page.theme
                text: "Forget"
                Layout.alignment: Qt.AlignVCenter
                onClicked: root.forgetBtDevice(modelData)
              }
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
              maximumLineCount: 1
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: pendingTxt !== "" ? pendingTxt : root.tr("bt.paired")
              color: pendingTxt !== "" ? theme.accent : theme.dimFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption - 1
              maximumLineCount: 1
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
