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

  property bool showPassword: false
  property string copiedKey: ""
  property bool confirmForget: false

  readonly property var d: root.wifiDetail || ({})
  readonly property string ssid: String(d.ssid || root.wifiDetailSsid || "")
  readonly property bool isConnected: !!d.connected
  readonly property bool isSaved: !!d.saved
  readonly property bool hasIpInfo: !!(d.ipv4 || d.gateway || d.ipv6 || d.iface)
  readonly property var dnsList: Array.isArray(d.dns) ? d.dns : []

  function copyVal(key, val) {
    var s = String(val || "").trim()
    if (!s) return
    root.copyNetText(s)
    copiedKey = key
    copiedTimer.restart()
  }

  Timer {
    id: copiedTimer
    interval: 1400
    repeat: false
    onTriggered: page.copiedKey = ""
  }

  Timer {
    id: forgetResetTimer
    interval: 3000
    repeat: false
    onTriggered: page.confirmForget = false
  }

  // Reusable click-to-copy detail row
  component InfoRow: Item {
    id: irow
    property string label: ""
    property string value: ""
    property string copyId: ""
    property bool copyable: true
    visible: value !== ""
    width: parent ? parent.width : Style.space(320)
    height: Style.space(22)

    RowLayout {
      anchors.fill: parent
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: irow.label
        color: page.theme.dimFg
        font.family: page.theme.uiFontFamily
        font.pixelSize: Style.font.caption
        Layout.alignment: Qt.AlignVCenter
      }

      Text {
        textFormat: Text.PlainText
        text: (irow.copyId !== "" && page.copiedKey === irow.copyId) ? page.root.tr("net.copied") : irow.value
        color: (irow.copyId !== "" && page.copiedKey === irow.copyId)
          ? page.theme.accent
          : (irow.copyable && rowMouse.containsMouse ? page.theme.accent : page.theme.fg)
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.caption
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideMiddle
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
      }
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      enabled: irow.copyable && irow.value !== ""
      hoverEnabled: enabled
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: page.copyVal(irow.copyId || irow.label, irow.value)
    }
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

    // --- 1. Network Hero Card ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: heroRow.implicitHeight + Style.space(20)
      padding: Style.space(10)

      RowLayout {
        id: heroRow
        width: parent.width
        spacing: Style.space(10)

        IconBadge {
          theme: page.theme
          size: Style.space(34)
          iconText: page.isConnected ? "󰤨" : "󰤥"
          active: page.isConnected
          interactive: false
          Layout.alignment: Qt.AlignVCenter
        }

        Column {
          Layout.fillWidth: true
          Layout.alignment: Qt.AlignVCenter
          spacing: 2

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: page.ssid || "Wi-Fi"
            color: theme.fg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.body
            font.weight: Font.DemiBold
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: {
              var parts = []
              if (page.isConnected) parts.push(root.tr("common.connected"))
              else if (page.isSaved) parts.push(root.tr("net.saved"))
              if (Number(page.d.signal || 0) > 0) parts.push(page.d.signal + "%")
              if (page.d.band) parts.push(page.d.band)
              return parts.join(" · ")
            }
            color: page.isConnected ? theme.accent : theme.dimFg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption - 1
            elide: Text.ElideRight
          }
        }

        IconBadge {
          visible: page.isConnected
          theme: page.theme
          size: Style.space(30)
          iconText: "󰐲"
          active: false
          Layout.alignment: Qt.AlignVCenter
          onClicked: root.openWifiQr()
        }
      }
    }

    // --- 2. Radio & Signal Card ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: radioCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: radioCol
        width: parent.width
        spacing: Style.space(4)

        Text {
          textFormat: Text.PlainText
          text: root.tr("net.radioDetails")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
          bottomPadding: Style.space(3)
        }

        InfoRow {
          label: root.tr("net.security")
          value: String(page.d.security || (page.d.keyMgmt ? String(page.d.keyMgmt).toUpperCase() : "Open"))
          copyable: false
        }

        InfoRow {
          label: root.tr("net.bandChannel")
          value: {
            var p = []
            if (page.d.band) p.push(String(page.d.band))
            if (page.d.channel) p.push("Ch " + String(page.d.channel))
            if (page.d.freq) p.push(String(page.d.freq))
            return p.join(" · ")
          }
          copyable: false
        }

        InfoRow {
          label: root.tr("net.linkRate")
          value: String(page.d.rate || "")
          copyable: false
        }

        InfoRow {
          label: root.tr("net.signal")
          value: Number(page.d.signal || 0) > 0 ? (page.d.signal + "%") : ""
          copyable: false
        }

        InfoRow {
          label: "BSSID"
          value: String(page.d.bssid || "")
          copyId: "bssid"
        }

        InfoRow {
          label: root.tr("net.lastUsed")
          value: String(page.d.lastConnected || "")
          copyable: false
        }
      }
    }

    // --- 3. IP & Interface Card ---
    BentoCard {
      visible: page.hasIpInfo
      theme: page.theme
      width: parent.width
      implicitHeight: ipCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: ipCol
        width: parent.width
        spacing: Style.space(4)

        Text {
          textFormat: Text.PlainText
          text: root.tr("net.ipRouting")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
          bottomPadding: Style.space(3)
        }

        InfoRow { label: root.tr("net.interface"); value: String(page.d.iface || ""); copyId: "iface" }
        InfoRow { label: root.tr("net.deviceMac"); value: String(page.d.hwMac || ""); copyId: "mac" }
        InfoRow { label: "IPv4"; value: String(page.d.ipv4 || ""); copyId: "ipv4" }
        InfoRow { label: root.tr("net.gateway"); value: String(page.d.gateway || ""); copyId: "gw" }
        InfoRow { label: "DNS"; value: page.dnsList.join(", "); copyId: "dns" }
        InfoRow { label: "IPv6"; value: String(page.d.ipv6 || ""); copyId: "ipv6" }
      }
    }

    // --- 4. Saved Profile Settings (Password, Auto-Connect, Metered) ---
    BentoCard {
      visible: page.isSaved
      theme: page.theme
      width: parent.width
      implicitHeight: profCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: profCol
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: root.tr("net.profileSettings")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
        }

        // Wi-Fi Password Row (fetched lazily on reveal/copy, never eagerly retained)
        RowLayout {
          visible: !!page.d.hasPassword
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: root.tr("net.password")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            Layout.alignment: Qt.AlignVCenter
          }

          Text {
            textFormat: Text.PlainText
            text: page.copiedKey === "psk"
              ? root.tr("net.copied")
              : (page.showPassword && root.wifiDetailPsk !== "" ? root.wifiDetailPsk : "••••••••••")
            color: page.copiedKey === "psk" ? theme.accent : theme.fg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
          }

          IconBadge {
            theme: page.theme
            size: Style.space(24)
            iconText: page.showPassword ? "󰈉" : "󰈈"
            active: page.showPassword
            Layout.alignment: Qt.AlignVCenter
            onClicked: {
              page.showPassword = !page.showPassword
              if (page.showPassword) root.fetchWifiDetailPsk(false)
              else root.wifiDetailPsk = ""
            }
          }

          IconBadge {
            theme: page.theme
            size: Style.space(24)
            iconText: "󰆏"
            active: false
            Layout.alignment: Qt.AlignVCenter
            onClicked: {
              root.fetchWifiDetailPsk(true)
              page.copiedKey = "psk"
              copiedTimer.restart()
            }
          }
        }

        // Auto-Connect Toggle
        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: root.tr("net.autoConnect")
            color: theme.fg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.bodySmall
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
          }

          ToggleSwitch {
            checked: !!page.d.autoConnect
            foreground: theme.fg
            Layout.alignment: Qt.AlignVCenter
            onToggled: root.setWifiDetailAutoConnect(!page.d.autoConnect)
          }
        }

        // Metered Connection Toggle
        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: root.tr("net.metered")
            color: theme.fg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.bodySmall
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
          }

          ToggleSwitch {
            checked: !!page.d.metered
            foreground: theme.fg
            Layout.alignment: Qt.AlignVCenter
            onToggled: root.setWifiDetailMetered(!page.d.metered)
          }
        }
      }
    }

    // --- 5. Connect / Disconnect + Forget Actions ---
    Row {
      width: parent.width
      spacing: Style.space(8)
      readonly property int btns: page.isSaved ? 2 : 1
      readonly property real btnW: Math.floor((width - spacing * (btns - 1)) / btns)

      Rectangle {
        width: parent.btnW
        height: Style.space(34)
        radius: Math.min(theme.radius, Style.space(4))
        color: !page.isConnected
          ? theme.badgeOnFill
          : (connBtnMouse.containsMouse ? theme.cardHoverFill : theme.cardFill)
        border.width: !page.isConnected ? 0 : 1
        border.color: connBtnMouse.containsMouse ? theme.cardHoverBorder : theme.cardBorder

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: page.isConnected ? root.tr("net.disconnect") : root.tr("bt.connect")
          color: !page.isConnected ? theme.badgeOnText : theme.fg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.bodySmall
          font.weight: Font.DemiBold
        }

        MouseArea {
          id: connBtnMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.toggleWifiDetailConnection()
        }
      }

      Rectangle {
        visible: page.isSaved
        width: parent.btnW
        height: Style.space(34)
        radius: Math.min(theme.radius, Style.space(4))
        color: page.confirmForget
          ? theme.urgent
          : (forgetBtnMouse.containsMouse ? Qt.rgba(theme.urgent.r, theme.urgent.g, theme.urgent.b, 0.16) : theme.cardFill)
        border.width: page.confirmForget ? 0 : 1
        border.color: page.confirmForget || forgetBtnMouse.containsMouse
          ? theme.urgent
          : Qt.rgba(theme.urgent.r, theme.urgent.g, theme.urgent.b, 0.40)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: page.confirmForget ? root.tr("net.confirmForget") : root.tr("net.forget")
          color: page.confirmForget ? theme.badgeOnText : theme.urgent
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.bodySmall
          font.weight: Font.DemiBold
        }

        MouseArea {
          id: forgetBtnMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (!page.confirmForget) {
              page.confirmForget = true
              forgetResetTimer.restart()
            } else {
              page.confirmForget = false
              root.forgetWifiDetail()
            }
          }
        }
      }
    }
  }
}
