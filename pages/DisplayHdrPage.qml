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

  readonly property var activeMon: root.selectedMonitorSegment
  readonly property var activeHdr: {
    if (!activeMon || !activeMon.name) return ({ capable: false, enabled: false, cm: "srgb", sdrMaxLuminance: 80, sdrMinLuminance: 0.2, sdrBrightness: 1.0, sdrSaturation: 1.0 })
    return root.monitorHdrMap[activeMon.name] || ({ capable: false, enabled: false, cm: "srgb", sdrMaxLuminance: 80, sdrMinLuminance: 0.2, sdrBrightness: 1.0, sdrSaturation: 1.0 })
  }
  readonly property string currentMode: activeHdr.enabled ? "on" : (root.hdrAutoMode > 0 ? "auto" : "off")
  readonly property int liveWhiteNits: activeHdr.enabled ? Math.round(Number(activeHdr.sdrMaxLuminance || root.hdrPrefs.sdrMaxLuminance || 220)) : Math.round(Number(root.hdrPrefs.sdrMaxLuminance || 220))
  readonly property real liveBright: activeHdr.enabled ? Number(activeHdr.sdrBrightness || root.hdrPrefs.sdrBrightness || 1.0) : Number(root.hdrPrefs.sdrBrightness || 1.0)
  readonly property real liveSat: activeHdr.enabled ? Number(activeHdr.sdrSaturation || root.hdrPrefs.sdrSaturation || 1.0) : Number(root.hdrPrefs.sdrSaturation || 1.0)
  readonly property real liveMinLum: activeHdr.enabled ? Number(activeHdr.sdrMinLuminance !== undefined ? activeHdr.sdrMinLuminance : 0.005) : Number(root.hdrPrefs.sdrMinLuminance !== undefined ? root.hdrPrefs.sdrMinLuminance : 0.005)
  readonly property string liveCm: activeHdr.enabled ? (activeHdr.cm === "hdr" ? "hdr" : "hdredid") : String(root.hdrPrefs.cm || "hdredid")
  readonly property string liveEotf: String(root.hdrPrefs.sdrEotf || "gamma22")
  readonly property string liveBlackKey: liveMinLum <= 0.015 ? "0.005" : (liveMinLum <= 0.1 ? "0.05" : "0.2")

  width: parent ? parent.width : Style.space(356)
  implicitHeight: Math.min(col.implicitHeight, Style.space(560))
  contentWidth: width
  contentHeight: col.implicitHeight
  clip: true
  interactive: !whiteSlider.dragging && !brightSlider.dragging && !satSlider.dragging
  boundsBehavior: Flickable.StopAtBounds
  ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
  TouchpadScroll { flickable: page }

  Column {
    id: col
    width: parent.width
    spacing: Style.space(8)

    // --- 1. Monitor HDR Status Card ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: heroRow.implicitHeight + Style.space(20)
      padding: Style.space(10)
      active: page.currentMode !== "off"

      RowLayout {
        id: heroRow
        width: parent.width
        spacing: Style.space(10)

        IconBadge {
          theme: page.theme
          size: Style.space(32)
          iconText: "󰍹"
          active: page.currentMode !== "off"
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
            text: page.activeMon ? (page.activeMon.title || page.activeMon.name) : root.tr("display.title")
            color: theme.fg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.body
            font.weight: Font.DemiBold
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: page.currentMode === "on"
              ? ((page.liveCm === "hdredid" ? "EDID HDR" : "HDR") + " · 10-bit · " + page.liveWhiteNits + " nits SDR")
              : (page.currentMode === "auto"
                ? "SDR desktop · Auto 10-bit HDR in fullscreen"
                : "Standard sRGB · 8-bit" + (page.activeHdr.bt2020 ? " · BT.2020 ready" : ""))
            color: page.currentMode !== "off" ? theme.accent : theme.dimFg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption - 1
            elide: Text.ElideRight
          }
        }
      }
    }

    // --- 2. HDR Mode Selector Card ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: modeCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: modeCol
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: root.tr("display.hdrMode")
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
          items: [
            { label: root.tr("display.hdrModeOff"), value: "off" },
            { label: root.tr("display.hdrModeAuto"), value: "auto" },
            { label: root.tr("display.hdrModeOn"), value: "on" }
          ]
          currentValue: page.currentMode
          onSelected: function(idx, val) {
            if (!page.activeMon) return
            if (val === "off") {
              root.setHdrAutoMode(page.activeMon, 0)
            } else if (val === "auto") {
              root.setHdrAutoMode(page.activeMon, 2)
            } else if (val === "on") {
              root.applyMonitorHdr(page.activeMon, { enabled: true })
            }
          }
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          text: page.currentMode === "auto"
            ? root.tr("display.hdrAutoHint")
            : (page.currentMode === "on"
              ? "Desktop SDR apps are tone-mapped using the controls below so they stay bright and avoid washed-out blacks."
              : "Recommended for daily desktop work on edge-lit IPS displays. Choose Auto to enable HDR only for fullscreen games & video.")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption - 1
          lineHeight: 1.25
        }
      }
    }

    // --- 3. SDR Appearance Tuning Card (only shown when Always On) ---
    BentoCard {
      visible: page.currentMode === "on"
      theme: page.theme
      width: parent.width
      implicitHeight: tuneCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: tuneCol
        width: parent.width
        spacing: Style.space(10)

        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: root.tr("display.hdrSdrTuning")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
          }

          PillButton {
            theme: page.theme
            text: root.tr("display.hdrReset")
            onClicked: if (page.activeMon) root.resetMonitorHdrPrefs(page.activeMon)
          }
        }

        // SDR White Level (nits)
        Column {
          width: parent.width
          spacing: Style.space(4)

          RowLayout {
            width: parent.width
            Text {
              textFormat: Text.PlainText
              text: root.tr("display.hdrWhiteLevel")
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              Layout.fillWidth: true
            }
            Text {
              textFormat: Text.PlainText
              text: Math.round(whiteSlider.dragging ? whiteSlider.liveValue : page.liveWhiteNits) + " nits"
              color: theme.accent
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          ControlSlider {
            id: whiteSlider
            bar: root.bar
            width: parent.width
            minimum: 80
            maximum: 350
            step: 10
            integer: true
            value: Math.max(80, Math.min(350, page.liveWhiteNits))
            onReleased: function(v) {
              if (page.activeMon) root.applyMonitorHdr(page.activeMon, { enabled: true, sdrMaxLuminance: Math.round(v / 10) * 10 })
            }
          }
        }

        // SDR Brightness Multiplier
        Column {
          width: parent.width
          spacing: Style.space(4)

          RowLayout {
            width: parent.width
            Text {
              textFormat: Text.PlainText
              text: root.tr("display.hdrBrightness")
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              Layout.fillWidth: true
            }
            Text {
              textFormat: Text.PlainText
              text: (brightSlider.dragging ? brightSlider.liveValue : page.liveBright).toFixed(2) + "×"
              color: theme.fg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          ControlSlider {
            id: brightSlider
            bar: root.bar
            width: parent.width
            minimum: 0.8
            maximum: 1.8
            step: 0.05
            integer: false
            value: Math.max(0.8, Math.min(1.8, page.liveBright))
            onReleased: function(v) {
              if (page.activeMon) root.applyMonitorHdr(page.activeMon, { enabled: true, sdrBrightness: Math.round(v * 20) / 20 })
            }
          }
        }

        // SDR Saturation
        Column {
          width: parent.width
          spacing: Style.space(4)

          RowLayout {
            width: parent.width
            Text {
              textFormat: Text.PlainText
              text: root.tr("display.hdrSaturation")
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.bodySmall
              Layout.fillWidth: true
            }
            Text {
              textFormat: Text.PlainText
              text: (satSlider.dragging ? satSlider.liveValue : page.liveSat).toFixed(2) + "×"
              color: theme.fg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          ControlSlider {
            id: satSlider
            bar: root.bar
            width: parent.width
            minimum: 0.8
            maximum: 1.3
            step: 0.05
            integer: false
            value: Math.max(0.8, Math.min(1.3, page.liveSat))
            onReleased: function(v) {
              if (page.activeMon) root.applyMonitorHdr(page.activeMon, { enabled: true, sdrSaturation: Math.round(v * 20) / 20 })
            }
          }
        }

        Rectangle { width: parent.width; height: 1; color: theme.cardBorder }

        // Color Profile (EDID vs Standard)
        Column {
          width: parent.width
          spacing: Style.space(5)

          Text {
            textFormat: Text.PlainText
            text: root.tr("display.hdrProfile")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption - 1
            font.weight: Font.Bold
            font.letterSpacing: 0.6
          }

          SegmentedPills {
            theme: page.theme
            width: parent.width
            itemHeight: Style.space(26)
            items: [
              { label: root.tr("display.hdrEdid"), value: "hdredid" },
              { label: root.tr("display.hdrStandard"), value: "hdr" }
            ]
            currentValue: page.liveCm
            onSelected: function(idx, val) {
              if (page.activeMon) root.applyMonitorHdr(page.activeMon, { enabled: true, cm: String(val) })
            }
          }
        }

        // Tone Curve (Gamma 2.2 vs sRGB)
        Column {
          width: parent.width
          spacing: Style.space(5)

          Text {
            textFormat: Text.PlainText
            text: root.tr("display.hdrEotf")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption - 1
            font.weight: Font.Bold
            font.letterSpacing: 0.6
          }

          SegmentedPills {
            theme: page.theme
            width: parent.width
            itemHeight: Style.space(26)
            items: [
              { label: "Gamma 2.2", value: "gamma22" },
              { label: "sRGB", value: "srgb" }
            ]
            currentValue: page.liveEotf
            onSelected: function(idx, val) {
              if (page.activeMon) root.applyMonitorHdr(page.activeMon, { enabled: true, sdrEotf: String(val) })
            }
          }
        }

        // Black Floor (sdr_min_luminance)
        Column {
          width: parent.width
          spacing: Style.space(5)

          Text {
            textFormat: Text.PlainText
            text: root.tr("display.hdrBlackFloor")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption - 1
            font.weight: Font.Bold
            font.letterSpacing: 0.6
          }

          SegmentedPills {
            theme: page.theme
            width: parent.width
            itemHeight: Style.space(26)
            items: [
              { label: root.tr("display.hdrDeep"), value: "0.005" },
              { label: root.tr("display.hdrBalanced"), value: "0.05" },
              { label: root.tr("display.hdrDefault"), value: "0.2" }
            ]
            currentValue: page.liveBlackKey
            onSelected: function(idx, val) {
              if (page.activeMon) root.applyMonitorHdr(page.activeMon, { enabled: true, sdrMinLuminance: Number(val) })
            }
          }
        }
      }
    }
  }
}
