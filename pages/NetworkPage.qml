import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Ui
import qs.Commons
import "../components"

Flickable {
  id: page
  required property var root
  required property var theme

  property string copiedField: ""

  readonly property var info: root.netInfo || ({})
  readonly property bool isConnected: !!(info.ip || root.connectedWifiSsid || root.isEthernetActive)
  readonly property var netRate: root.sysMetrics && root.sysMetrics.net ? root.sysMetrics.net : ({ rxKbps: 0, txKbps: 0 })

  readonly property var knownRows: {
    var out = []
    var all = root.wifiRows || []
    for (var i = 0; i < all.length; i++) {
      if (all[i].connected || all[i].known) out.push(all[i])
    }
    return out
  }

  readonly property var otherRows: {
    var out = []
    var all = root.wifiRows || []
    for (var i = 0; i < all.length; i++) {
      if (!all[i].connected && !all[i].known) out.push(all[i])
    }
    return out
  }

  readonly property var bandItems: {
    var avail = root.netBandAvailable || []
    var out = []
    for (var i = 0; i < avail.length; i++) {
      var b = String(avail[i])
      out.push({ label: b + " GHz", value: b })
    }
    return out
  }

  readonly property string bandHeaderTitle: {
    var b = root.netBandPinned ? root.netBandSelected : root.netBandCurrent
    return b ? root.tr("net.band", b + "GHZ") : "WI-FI BAND"
  }

  function formatRate(kbps) {
    var v = Number(kbps || 0)
    if (!isFinite(v) || v < 0) return "--"
    if (v >= 1024) return (v / 1024.0).toFixed(1) + " MB/s"
    if (v >= 1) return v.toFixed(1) + " KB/s"
    return Math.round(v * 1024) + " B/s"
  }

  function formatBytes(n) {
    var v = Number(n || 0)
    if (!isFinite(v) || v <= 0) return "--"
    var units = ["B", "KB", "MB", "GB", "TB"]
    var i = 0
    while (v >= 1024 && i < units.length - 1) { v /= 1024; i++ }
    return (i === 0 ? Math.round(v) : v.toFixed(1)) + " " + units[i]
  }

  function formatPing(val) {
    var n = Number(val)
    if (!isFinite(n) || n <= 0) return "--"
    return Math.round(n) + " ms"
  }

  function copyField(field, val) {
    if (!val) return
    root.copyNetText(val)
    copiedField = field
    copiedClearTimer.restart()
  }

  Timer {
    id: copiedClearTimer
    interval: 1400
    repeat: false
    onTriggered: page.copiedField = ""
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
    spacing: Style.space(10)

    // --- 1. Active Connection Hero + Live Telemetry Grid (Omarchy Native Style) ---
    BentoCard {
      visible: page.isConnected
      theme: page.theme
      width: parent.width
      implicitHeight: heroCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: heroCol
        width: parent.width
        spacing: Style.space(10)

        // Hero Row: Connection Title + Meta + Speed Test action
        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          IconBadge {
            theme: page.theme
            size: Style.space(32)
            iconText: root.wifiCardGlyph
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
              text: String(page.info.ssid || root.connectedWifiSsid || (root.isEthernetActive ? "Ethernet" : root.tr("net.wiredTunnel")))
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              font.weight: Font.DemiBold
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: {
                var parts = []
                if (page.info.bitrate) parts.push(String(page.info.bitrate).replace(/\s*MBit\/s/i, " Mbps"))
                if (root.netBandCurrent) parts.push(root.netBandCurrent + " GHz")
                if (page.info.signal_dbm) parts.push(String(page.info.signal_dbm) + " dBm")
                if (parts.length === 0 && page.info.iface) parts.push(String(page.info.iface))
                return parts.join(" · ")
              }
              color: theme.dimFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption - 1
              elide: Text.ElideRight
            }
          }

          Row {
            spacing: Style.space(6)
            Layout.alignment: Qt.AlignVCenter

            IconBadge {
              id: qrBtn
              visible: root.wifiEnabled && (String(page.info.type || "") === "wifi" || root.connectedWifiSsid !== "")
              theme: page.theme
              size: Style.space(30)
              iconText: "󰐲"
              active: false
              onClicked: root.openWifiQr()
            }

            IconBadge {
              id: speedBtn
              theme: page.theme
              size: Style.space(30)
              iconText: "󰓅"
              active: false
              onClicked: root.openSpeedTest()
            }
          }
        }

        Rectangle {
          width: parent.width
          height: 1
          color: theme.cardBorder
        }

        // 2x4 Live Network Telemetry Grid (matches omarchy.network)
        GridLayout {
          width: parent.width
          columns: 4
          columnSpacing: Style.space(10)
          rowSpacing: Style.space(5)

          // Row 1: Ping | Router
          Text { textFormat: Text.PlainText; text: root.tr("net.ping"); color: theme.dimFg; font.family: theme.uiFontFamily; font.pixelSize: Style.font.caption }
          Text {
            textFormat: Text.PlainText
            text: page.formatPing(page.info.internet_ping_ms)
            color: theme.fg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
          }
          Text { textFormat: Text.PlainText; text: root.tr("net.router"); color: theme.dimFg; font.family: theme.uiFontFamily; font.pixelSize: Style.font.caption }
          Text {
            textFormat: Text.PlainText
            text: page.formatPing(page.info.router_ping_ms)
            color: theme.fg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
          }

          // Row 2: Receiving | Sending
          Text { textFormat: Text.PlainText; text: root.tr("net.receiving"); color: theme.dimFg; font.family: theme.uiFontFamily; font.pixelSize: Style.font.caption }
          Text {
            textFormat: Text.PlainText
            text: page.formatRate(page.netRate.rxKbps)
            color: theme.accent
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
          }
          Text { textFormat: Text.PlainText; text: root.tr("net.sending"); color: theme.dimFg; font.family: theme.uiFontFamily; font.pixelSize: Style.font.caption }
          Text {
            textFormat: Text.PlainText
            text: page.formatRate(page.netRate.txKbps)
            color: theme.secondaryAccent
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
          }

          // Row 3: Downloaded | Uploaded
          Text { textFormat: Text.PlainText; text: root.tr("net.downloaded"); color: theme.dimFg; font.family: theme.uiFontFamily; font.pixelSize: Style.font.caption }
          Text {
            textFormat: Text.PlainText
            text: page.formatBytes(page.info.rx_bytes)
            color: theme.fg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
          }
          Text { textFormat: Text.PlainText; text: root.tr("net.uploaded"); color: theme.dimFg; font.family: theme.uiFontFamily; font.pixelSize: Style.font.caption }
          Text {
            textFormat: Text.PlainText
            text: page.formatBytes(page.info.tx_bytes)
            color: theme.fg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
          }

          // Row 4: IP Address (click to copy) | Gateway (click to copy)
          Text { textFormat: Text.PlainText; text: root.tr("net.ipAddress"); color: theme.dimFg; font.family: theme.uiFontFamily; font.pixelSize: Style.font.caption }
          Text {
            textFormat: Text.PlainText
            text: page.copiedField === "ip" ? root.tr("net.copied") : String(page.info.ip || "--")
            color: page.copiedField === "ip" ? theme.accent : (ipCopyMouse.containsMouse ? theme.accent : theme.fg)
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
            MouseArea {
              id: ipCopyMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: page.info.ip ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: page.copyField("ip", page.info.ip)
            }
          }
          Text { textFormat: Text.PlainText; text: root.tr("net.gateway"); color: theme.dimFg; font.family: theme.uiFontFamily; font.pixelSize: Style.font.caption }
          Text {
            textFormat: Text.PlainText
            text: page.copiedField === "gw" ? root.tr("net.copied") : String(page.info.gateway || "--")
            color: page.copiedField === "gw" ? theme.accent : (gwCopyMouse.containsMouse ? theme.accent : theme.fg)
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
            MouseArea {
              id: gwCopyMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: page.info.gateway ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: page.copyField("gw", page.info.gateway)
            }
          }
        }
      }
    }

    // --- 2. Wi-Fi Band Selector (matches omarchy.network) ---
    BentoCard {
      visible: root.canSelectNetBand
      theme: page.theme
      width: parent.width
      implicitHeight: bandCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: bandCol
        width: parent.width
        spacing: Style.space(8)

        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: page.bandHeaderTitle
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
          }

          Text {
            textFormat: Text.PlainText
            text: root.tr("net.automatic")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption - 1
            font.weight: Font.Bold
            font.letterSpacing: 0.6
            Layout.alignment: Qt.AlignVCenter
          }

          ToggleSwitch {
            checked: !root.netBandPinned
            busy: root.netBandBusy
            foreground: theme.fg
            Layout.alignment: Qt.AlignVCenter
            onToggled: root.toggleNetBandAuto()
          }
        }

        SegmentedPills {
          visible: root.netBandPinned && page.bandItems.length > 0
          theme: page.theme
          width: parent.width
          monospace: true
          itemHeight: Style.space(28)
          items: page.bandItems
          currentValue: root.netBandSelected
          onSelected: function(idx, val) { root.setNetBand(String(val)) }
        }
      }
    }

    // --- 3. DNS Provider Card (DHCP / Cloudflare / Google / Custom) ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: dnsCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: dnsCol
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: root.tr("net.dnsProvider")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
        }

        SegmentedPills {
          theme: page.theme
          width: parent.width
          itemHeight: Style.space(28)
          items: ["DHCP", "Cloudflare", "Google", "Custom"]
          currentValue: root.dnsProvider
          onSelected: function(idx, val) { root.setDnsProvider(String(val)) }
        }
      }
    }

    // --- 4. Wi-Fi Off / Empty Notice ---
    Text {
      visible: !root.wifiEnabled || root.wifiRows.length === 0
      width: parent.width
      textFormat: Text.PlainText
      text: !root.wifiEnabled ? root.tr("net.wifiOff") : root.tr("net.noNetworks")
      color: theme.dimFg
      font.family: theme.uiFontFamily
      font.pixelSize: Style.font.caption
    }

    // --- 5. Known Networks ---
    SectionLabel {
      visible: root.wifiEnabled && page.knownRows.length > 0
      theme: page.theme
      text: root.tr("net.knownNetworks")
    }

    Repeater {
      model: root.wifiEnabled ? page.knownRows : []
      delegate: BentoCard {
        required property var modelData
        theme: page.theme
        width: col.width
        height: Style.space(48)
        padding: Style.space(10)
        active: modelData.connected
        clickable: true
        onClicked: {
          if (modelData.connected) root.openWifiDetail(modelData.ssid)
          else root.connectWifiRow(modelData)
        }

        RowLayout {
          anchors.fill: parent
          spacing: Style.space(10)

          Text {
            textFormat: Text.PlainText
            text: modelData.glyph
            color: modelData.connected ? theme.accent : theme.fg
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
              text: modelData.ssid + (modelData.secure ? " 󰌾" : "")
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              font.weight: modelData.connected ? Font.DemiBold : Font.Normal
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: modelData.connected ? root.tr("common.connected") : (root.tr("net.saved") + " · " + modelData.percent + "%")
              color: theme.dimFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          IconBadge {
            theme: page.theme
            size: Style.space(26)
            iconText: "󰋼"
            active: false
            ghost: true
            Layout.alignment: Qt.AlignVCenter
            onClicked: root.openWifiDetail(modelData.ssid)
          }
        }
      }
    }

    // --- 6. Other Networks (with info inspector + inline password prompt) ---
    SectionLabel {
      visible: root.wifiEnabled && page.otherRows.length > 0
      theme: page.theme
      text: root.tr("net.otherNetworks")
    }

    Repeater {
      model: root.wifiEnabled ? page.otherRows : []
      delegate: Column {
        required property var modelData
        width: col.width
        spacing: Style.space(6)

        BentoCard {
          theme: page.theme
          width: parent.width
          height: Style.space(40)
          padding: Style.space(10)
          clickable: true
          onClicked: root.connectWifiRow(modelData)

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

            Text {
              textFormat: Text.PlainText
              text: modelData.ssid + (modelData.secure ? " 󰌾" : "")
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignVCenter
            }

            Text {
              textFormat: Text.PlainText
              text: modelData.percent + "%"
              color: theme.dimFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
              Layout.alignment: Qt.AlignVCenter
            }

            IconBadge {
              theme: page.theme
              size: Style.space(24)
              iconText: "󰋼"
              active: false
              ghost: true
              Layout.alignment: Qt.AlignVCenter
              onClicked: root.openWifiDetail(modelData.ssid)
            }
          }
        }

        // Inline password prompt for secured new networks
        BentoCard {
          visible: root.wifiPasswordSsid === modelData.ssid
          theme: page.theme
          width: parent.width
          height: Style.space(42)
          padding: Style.space(6)
          border.color: theme.cardHoverBorder

          Row {
            anchors.fill: parent
            spacing: Style.space(6)

            TextField {
              id: pskField
              width: parent.width - joinBtn.width - parent.spacing
              height: parent.height
              placeholderText: "Password for " + modelData.ssid
              echoMode: TextInput.Password
              color: theme.fg
              placeholderTextColor: theme.subtleFg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.caption
              verticalAlignment: TextInput.AlignVCenter
              background: Rectangle {
                color: Qt.rgba(0, 0, 0, 0.25)
                radius: Math.min(theme.radius, Style.space(4))
                border.width: 1
                border.color: pskField.activeFocus ? theme.accent : theme.cardBorder
              }
              onAccepted: root.submitWifiPassword(modelData, text)
              onVisibleChanged: if (visible) { text = ""; forceActiveFocus() }
            }

            Rectangle {
              id: joinBtn
              width: Style.space(60)
              height: parent.height
              radius: Math.min(theme.radius, Style.space(4))
              color: joinMouse.containsMouse ? theme.accent : theme.badgeOnFill
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.tr("net.join")
                color: theme.badgeOnText
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.caption
                font.weight: Font.DemiBold
              }
              MouseArea {
                id: joinMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.submitWifiPassword(modelData, pskField.text)
              }
            }
          }
        }
      }
    }
  }
}
