import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Ui
import qs.Commons
import "../components"
import "../ControlCenterModel.js" as Model

Flickable {
  id: page
  required property var root
  required property var theme

  property bool editingScale: false
  property string scaleDraft: ""

  readonly property var activeMon: root.selectedMonitorSegment
  readonly property var activeHdr: activeMon && root.monitorHdrMap && root.monitorHdrMap[activeMon.name]
    ? root.monitorHdrMap[activeMon.name]
    : ({ capable: false, enabled: false })
  readonly property int curTextPx: Style.font.baseSize
  readonly property var textLockstep: Model.textSizeLockstepInfo(textSlider.dragging ? textSlider.liveValue : curTextPx)

  readonly property bool matchesRecommendedScale: !!(activeMon && activeMon.recommendedScale && activeMon.scale === activeMon.recommendedScale)
  readonly property bool matchesRecommendedText: !!(activeMon && curTextPx === activeMon.recommendedTextPx)
  readonly property bool isOptimal: matchesRecommendedScale && matchesRecommendedText

  readonly property var resolutionItems: {
    var m = activeMon
    if (!m || !m.resolutions || m.resolutions.length === 0) return []
    var out = []
    for (var i = 0; i < m.resolutions.length; i++) {
      var res = String(m.resolutions[i])
      out.push({ label: Model.resolutionLabel(res), value: res })
    }
    return out
  }
  readonly property var refreshItems: {
    var m = activeMon
    if (!m || !m.refreshes || m.refreshes.length === 0) return []
    var out = []
    for (var i = 0; i < m.refreshes.length; i++) {
      out.push({
        label: String(m.refreshes[i].label),
        value: String(m.refreshes[i].rate),
        whole: Number(m.refreshes[i].whole)
      })
    }
    return out
  }
  readonly property int activeRefreshIndex: {
    var m = activeMon
    if (!m || refreshItems.length === 0) return -1
    var cur = Math.round(Number(m.refreshRate || 0))
    var best = -1
    var bestDiff = 999
    for (var i = 0; i < refreshItems.length; i++) {
      var d = Math.abs(refreshItems[i].whole - cur)
      if (d < bestDiff) { bestDiff = d; best = i }
    }
    return bestDiff <= 2 ? best : -1
  }
  readonly property var scaleTiles: {
    var m = activeMon
    var list = m && m.scales && m.scales.length > 0 ? m.scales : ["1", "1.25", "1.5", "1.6", "2"]
    var w = m ? m.width : 3840
    var h = m ? m.height : 2160
    var t = m ? m.transform : 0
    var rec = m ? String(m.recommendedScale || "") : ""
    var out = []
    for (var i = 0; i < list.length; i++) {
      var sv = String(list[i])
      var lr = Model.logicalResolution(w, h, sv, t)
      out.push({
        value: sv,
        label: sv + "×",
        logicalShort: lr.h + "p",
        logicalFull: lr.label,
        recommended: rec !== "" && sv === rec
      })
    }
    return out
  }
  readonly property var textQuickStops: {
    var rec = activeMon ? Number(activeMon.recommendedTextPx || 12) : 12
    var base = [10, 12, 13, 14, 16]
    if (base.indexOf(rec) < 0) base.push(rec)
    base.sort(function(a, b) { return a - b })
    return base
  }
  readonly property var rotationItems: [
    { label: "0°", value: "0" },
    { label: "90°", value: "90" },
    { label: "180°", value: "180" },
    { label: "270°", value: "270" }
  ]
  readonly property var monitorPickerItems: {
    var segs = root.monitorSegments || []
    var out = []
    for (var i = 0; i < segs.length; i++) {
      out.push({
        label: segs[i].title,
        value: segs[i].name,
        icon: segs[i].builtIn ? "󰌢" : "󰍹"
      })
    }
    return out
  }

  function submitCustomScale(raw) {
    page.editingScale = false
    var s = parseFloat(String(raw || "").replace(/[^0-9.]/g, ""))
    if (!isFinite(s)) return
    // Allow users typing either "150" (percent) or "1.5" (multiplier)
    if (s >= 100 && s <= 400) s = s / 100.0
    s = Math.max(1.0, Math.min(4.0, s))
    var m = page.activeMon
    var clean = m ? (Model.cleanScale(s, m.width, m.height) || String(s)) : String(s)
    root.setDisplayScale(clean, m ? m.name : "")
  }

  function stepScale(delta) {
    var m = page.activeMon
    var cur = m ? m.scale : root.monitorScale
    var next = Model.stepCleanScale(m ? m.cleanScales : [], cur, delta)
    if (next && next !== cur) root.setDisplayScale(next, m ? m.name : "")
  }

  function applyRecommended() {
    var m = page.activeMon
    if (!m) return
    if (m.recommendedScale && m.scale !== m.recommendedScale) {
      root.setDisplayScale(m.recommendedScale, m.name)
    }
    if (m.recommendedTextPx && page.curTextPx !== m.recommendedTextPx) {
      root.setTextSizePx(m.recommendedTextPx)
    }
  }

  width: parent ? parent.width : Style.space(356)
  implicitHeight: Math.min(col.implicitHeight, Style.space(560))
  contentWidth: width
  contentHeight: col.implicitHeight
  clip: true
  interactive: !dispBrightSlider.dragging && !textSlider.dragging && !nlSlider.dragging
  boundsBehavior: Flickable.StopAtBounds
  ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
  TouchpadScroll { flickable: page }

  Column {
    id: col
    width: parent.width
    spacing: Style.space(10)

    // --- 1. Smart Monitor Hero + Ergonomic Recommendation Card ---
    BentoCard {
      visible: page.activeMon !== null
      theme: page.theme
      width: parent.width
      implicitHeight: heroCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: heroCol
        width: parent.width
        spacing: Style.space(8)

        RowLayout {
          width: parent.width
          spacing: Style.space(10)

          IconBadge {
            theme: page.theme
            size: Style.space(34)
            iconText: page.activeMon && page.activeMon.builtIn ? "󰌢" : "󰍹"
            active: true
            interactive: false
            Layout.alignment: Qt.AlignVCenter
          }

          Column {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            RowLayout {
              width: parent.width
              spacing: Style.space(6)

              Text {
                textFormat: Text.PlainText
                text: page.activeMon ? page.activeMon.title : root.tr("display.screen")
                color: theme.fg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.body
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                Layout.fillWidth: true
              }

              Text {
                visible: !!(page.activeMon && page.activeMon.hasEdid)
                textFormat: Text.PlainText
                text: page.activeMon && page.activeMon.hasEdid
                  ? (page.activeMon.diagonal + "\" · " + page.activeMon.nativePpi + " PPI")
                  : ""
                color: theme.accent
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                font.weight: Font.DemiBold
              }
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: page.activeMon
                ? (page.activeMon.name + " · " + page.activeMon.currentRes + " @ " + page.activeMon.refreshWhole + " Hz")
                : ""
              color: theme.dimFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption - 1
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: page.activeMon
                ? (root.tr("display.looksLike", page.activeMon.logicalLabel)
                  + (page.activeMon.effectivePpi > 0 ? (" · " + page.activeMon.effectivePpi + " eff. PPI") : ""))
                : ""
              color: theme.subtleFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption - 1
              elide: Text.ElideRight
            }
          }
        }

        Rectangle {
          width: parent.width
          height: 1
          color: theme.cardBorder
        }

        // Smart Ergonomic Recommendation Strip
        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: page.isOptimal ? "󰄬" : "󰌵"
            color: page.isOptimal ? theme.secondaryAccent : theme.accent
            font.family: theme.fontFamily
            font.pixelSize: Style.font.body
            Layout.alignment: Qt.AlignVCenter
          }

          Text {
            textFormat: Text.PlainText
            text: !page.activeMon ? "" : (
              page.isOptimal
                ? root.tr("display.optimal", page.activeMon.recommendedScale + "×", page.activeMon.recommendedTextPx)
                : root.tr("display.recommended",
                    page.activeMon.recommendedScale + "× (" + page.activeMon.recommendedLogical + ")",
                    page.activeMon.recommendedTextPx)
            )
            color: page.isOptimal ? theme.dimFg : theme.fg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: page.isOptimal ? Font.Normal : Font.Medium
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
          }

          PillButton {
            visible: !page.isOptimal && page.activeMon !== null
            theme: page.theme
            text: root.tr("display.apply")
            active: true
            Layout.alignment: Qt.AlignVCenter
            onClicked: page.applyRecommended()
          }
        }

        SegmentedPills {
          visible: page.monitorPickerItems.length > 1
          theme: page.theme
          width: parent.width
          items: page.monitorPickerItems
          currentValue: page.activeMon ? page.activeMon.name : ""
          onSelected: function(idx, val) { root.selectedMonitorName = String(val) }
        }
      }
    }

    // --- 2. Brightness Slider Card ---
    BentoCard {
      visible: page.activeMon ? page.activeMon.brightnessAvailable : root.brightnessAvailable
      theme: page.theme
      width: parent.width
      implicitHeight: brCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: brCol
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: root.tr("display.brightness", Math.round(dispBrightSlider.dragging ? dispBrightSlider.liveValue : root.activeMonitorBrightness))
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
        }

        Row {
          width: parent.width
          spacing: Style.space(10)

          IconBadge {
            id: brBadge
            theme: page.theme
            anchors.verticalCenter: parent.verticalCenter
            size: Style.space(28)
            iconText: "󰃟"
            active: root.activeMonitorBrightness >= 50
            onClicked: root.setBrightness(root.activeMonitorBrightness >= 75 ? 35 : 100, page.activeMon ? page.activeMon.name : "")
          }

          ControlSlider {
            id: dispBrightSlider
            bar: root.bar
            width: parent.width - brBadge.width - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            minimum: 1
            maximum: 100
            step: 5
            integer: true
            value: root.activeMonitorBrightness
            onMoved: function(v) { root.setBrightness(v, page.activeMon ? page.activeMon.name : "") }
          }
        }
      }
    }

    // --- 3. Smart Display Scale Card (macOS "Looks like" + Custom Clean-Grid Stepper) ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: scaleCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: scaleCol
        width: parent.width
        spacing: Style.space(8)

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: root.tr("display.scale", page.activeMon ? page.activeMon.scale : root.monitorScale)
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            Layout.fillWidth: true
          }

          Text {
            visible: page.activeMon !== null
            textFormat: Text.PlainText
            text: page.activeMon ? root.tr("display.looksLike", page.activeMon.logicalLabel) : ""
            color: theme.dimFg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption - 1
          }
        }

        // 2-Line "Looks like" Scale Preset Tiles
        Row {
          id: scaleTilesRow
          width: parent.width
          spacing: Style.space(5)
          readonly property int count: Math.max(1, page.scaleTiles.length)
          readonly property real tileW: Math.floor((width - spacing * (count - 1)) / count)

          Repeater {
            model: page.scaleTiles
            delegate: Rectangle {
              required property var modelData
              readonly property bool isCurrent: page.activeMon
                ? (page.activeMon.scale === modelData.value)
                : (root.monitorScale === modelData.value)

              width: scaleTilesRow.tileW
              height: Style.space(40)
              radius: Math.min(theme.radius, Style.space(4))
              color: isCurrent
                ? theme.badgeOnFill
                : (stMouse.containsMouse ? theme.cardHoverFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.06))
              border.width: isCurrent ? 0 : 1
              border.color: stMouse.containsMouse && !isCurrent
                ? theme.cardHoverBorder
                : (modelData.recommended && !isCurrent ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.45) : theme.cardBorder)

              Behavior on color { ColorAnimation { duration: Style.duration(110) } }

              // Subtle recommended indicator dot in top-right corner
              Rectangle {
                visible: modelData.recommended
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Style.space(4)
                width: Style.space(4)
                height: Style.space(4)
                radius: 2
                color: isCurrent ? theme.badgeOnText : theme.accent
              }

              Column {
                anchors.centerIn: parent
                spacing: 1

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: isCurrent ? theme.badgeOnText : theme.fg
                  font.family: theme.fontFamily
                  font.pixelSize: Style.font.caption
                  font.weight: isCurrent ? Font.Bold : Font.DemiBold
                }

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: modelData.logicalShort
                  color: isCurrent ? Qt.rgba(theme.badgeOnText.r, theme.badgeOnText.g, theme.badgeOnText.b, 0.78) : theme.subtleFg
                  font.family: theme.fontFamily
                  font.pixelSize: Style.font.caption - 2
                }
              }

              MouseArea {
                id: stMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.setDisplayScale(modelData.value, page.activeMon ? page.activeMon.name : "")
              }
            }
          }
        }

        // Fine Custom Scale Stepper + Editable Input (every Hyprland clean 120-grid step)
        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Rectangle {
            width: Style.space(28)
            height: Style.space(26)
            radius: Math.min(theme.radius, Style.space(4))
            color: scaleDecMouse.containsMouse ? theme.cardHoverFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.06)
            border.width: 1
            border.color: scaleDecMouse.containsMouse ? theme.cardHoverBorder : theme.cardBorder

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "−"
              color: theme.fg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.body
              font.weight: Font.Bold
            }
            MouseArea {
              id: scaleDecMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: page.stepScale(-1)
            }
          }

          Rectangle {
            Layout.fillWidth: true
            height: Style.space(26)
            radius: Math.min(theme.radius, Style.space(4))
            color: page.editingScale ? Qt.rgba(0, 0, 0, 0.28) : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04)
            border.width: 1
            border.color: page.editingScale ? theme.accent : (scaleEditMouse.containsMouse ? theme.cardHoverBorder : theme.cardBorder)

            Text {
              visible: !page.editingScale
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: {
                var s = Number(page.activeMon ? page.activeMon.scale : root.monitorScale) || 1
                return root.tr("display.customScale", s + "×", Math.round(s * 100))
              }
              color: theme.dimFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption - 1
            }

            MouseArea {
              id: scaleEditMouse
              visible: !page.editingScale
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.IBeamCursor
              onClicked: {
                page.scaleDraft = String(page.activeMon ? page.activeMon.scale : root.monitorScale)
                page.editingScale = true
                customScaleInput.forceActiveFocus()
                customScaleInput.selectAll()
              }
            }

            TextInput {
              id: customScaleInput
              visible: page.editingScale
              anchors.fill: parent
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
              text: page.scaleDraft
              color: theme.fg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
              selectByMouse: true
              onAccepted: page.submitCustomScale(text)
              Keys.onEscapePressed: page.editingScale = false
              onActiveFocusChanged: if (!activeFocus && page.editingScale) page.editingScale = false
            }
          }

          Rectangle {
            width: Style.space(28)
            height: Style.space(26)
            radius: Math.min(theme.radius, Style.space(4))
            color: scaleIncMouse.containsMouse ? theme.cardHoverFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.06)
            border.width: 1
            border.color: scaleIncMouse.containsMouse ? theme.cardHoverBorder : theme.cardBorder

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "+"
              color: theme.fg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.body
              font.weight: Font.Bold
            }
            MouseArea {
              id: scaleIncMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: page.stepScale(1)
            }
          }
        }
      }
    }

    // --- 4. Smart Interface Text Size Card (Full 9-20 px Precision Stepper + Slider) ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: fontCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: fontCol
        width: parent.width
        spacing: Style.space(8)

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: root.tr("display.font", page.textLockstep.px)
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            Layout.fillWidth: true
          }

          Text {
            textFormat: Text.PlainText
            text: page.textLockstep.termPt + "pt term · " + page.textLockstep.gtkFactor + "× GTK"
            color: theme.subtleFg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption - 1
          }
        }

        // Precision 9..20 px Stepper + Slider
        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          Rectangle {
            width: Style.space(26)
            height: Style.space(26)
            radius: Math.min(theme.radius, Style.space(4))
            color: txtDecMouse.containsMouse ? theme.cardHoverFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.06)
            border.width: 1
            border.color: txtDecMouse.containsMouse ? theme.cardHoverBorder : theme.cardBorder
            opacity: page.curTextPx > 9 ? 1.0 : 0.4

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "−"
              color: theme.fg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.body
              font.weight: Font.Bold
            }
            MouseArea {
              id: txtDecMouse
              anchors.fill: parent
              hoverEnabled: true
              enabled: page.curTextPx > 9
              cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: root.setTextSizePx(Math.max(9, page.curTextPx - 1))
            }
          }

          ControlSlider {
            id: textSlider
            bar: root.bar
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            minimum: 9
            maximum: 20
            step: 1
            integer: true
            value: page.curTextPx
            onMoved: function(v) { root.setTextSizePx(Math.round(v)) }
          }

          Rectangle {
            width: Style.space(26)
            height: Style.space(26)
            radius: Math.min(theme.radius, Style.space(4))
            color: txtIncMouse.containsMouse ? theme.cardHoverFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.06)
            border.width: 1
            border.color: txtIncMouse.containsMouse ? theme.cardHoverBorder : theme.cardBorder
            opacity: page.curTextPx < 20 ? 1.0 : 0.4

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "+"
              color: theme.fg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.body
              font.weight: Font.Bold
            }
            MouseArea {
              id: txtIncMouse
              anchors.fill: parent
              hoverEnabled: true
              enabled: page.curTextPx < 20
              cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: root.setTextSizePx(Math.min(20, page.curTextPx + 1))
            }
          }
        }

        // Quick-jump stops with recommended indicator
        Row {
          id: txtStopsRow
          width: parent.width
          spacing: Style.space(5)
          readonly property int count: Math.max(1, page.textQuickStops.length)
          readonly property real pillW: Math.floor((width - spacing * (count - 1)) / count)

          Repeater {
            model: page.textQuickStops
            delegate: Rectangle {
              required property int modelData
              readonly property bool isCurrent: page.curTextPx === modelData
              readonly property bool isRec: !!(page.activeMon && page.activeMon.recommendedTextPx === modelData)

              width: txtStopsRow.pillW
              height: Style.space(26)
              radius: Math.min(theme.radius, Style.space(4))
              color: isCurrent
                ? theme.badgeOnFill
                : (tsMouse.containsMouse ? theme.cardHoverFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.06))
              border.width: isCurrent ? 0 : 1
              border.color: tsMouse.containsMouse && !isCurrent
                ? theme.cardHoverBorder
                : (isRec && !isCurrent ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.45) : theme.cardBorder)

              Behavior on color { ColorAnimation { duration: Style.duration(110) } }

              Rectangle {
                visible: isRec
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Style.space(3)
                width: Style.space(4)
                height: Style.space(4)
                radius: 2
                color: isCurrent ? theme.badgeOnText : theme.accent
              }

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData + " px"
                color: isCurrent ? theme.badgeOnText : theme.fg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                font.weight: isCurrent ? Font.Bold : Font.Medium
              }

              MouseArea {
                id: tsMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.setTextSizePx(modelData)
              }
            }
          }
        }
      }
    }

    // --- 5. Resolution & Refresh Rate Card ---
    BentoCard {
      visible: page.resolutionItems.length > 1 || page.refreshItems.length > 1
      theme: page.theme
      width: parent.width
      implicitHeight: modeCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: modeCol
        width: parent.width
        spacing: Style.space(8)

        Column {
          visible: page.resolutionItems.length > 1
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: root.tr("display.resolution", page.activeMon ? page.activeMon.currentRes : "")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
          }

          SegmentedPills {
            theme: page.theme
            width: parent.width
            monospace: true
            itemHeight: Style.space(28)
            items: page.resolutionItems
            currentValue: page.activeMon ? page.activeMon.currentRes : ""
            onSelected: function(idx, val) {
              if (page.activeMon) root.setMonitorResolution(page.activeMon.name, String(val))
            }
          }
        }

        Rectangle {
          visible: page.resolutionItems.length > 1 && page.refreshItems.length > 1
          width: parent.width
          height: 1
          color: theme.cardBorder
        }

        Column {
          visible: page.refreshItems.length > 1
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: root.tr("display.refreshRate", page.activeMon ? page.activeMon.refreshWhole : 60)
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
          }

          SegmentedPills {
            theme: page.theme
            width: parent.width
            monospace: true
            itemHeight: Style.space(28)
            items: page.refreshItems
            currentIndex: page.activeRefreshIndex
            onSelected: function(idx, val) {
              if (page.activeMon) root.setMonitorResolution(page.activeMon.name, page.activeMon.currentRes + "@" + String(val))
            }
          }
        }

        Rectangle {
          visible: !!page.activeHdr.capable
          width: parent.width
          height: 1
          color: theme.cardBorder
        }

        // HDR 10-bit Row (opens HDR & Color configuration sub-page)
        Item {
          visible: !!page.activeHdr.capable
          width: parent.width
          implicitHeight: hdrTextCol.implicitHeight + Style.space(4)

          Rectangle {
            anchors.fill: parent
            anchors.margins: -Style.space(4)
            radius: Math.min(theme.radius, Style.space(4))
            color: hdrNavMouse.containsMouse ? theme.cardHoverFill : "transparent"
            Behavior on color { ColorAnimation { duration: Style.duration(110) } }
          }

          RowLayout {
            id: hdrTextRow
            anchors.fill: parent
            spacing: Style.space(6)

            Column {
              id: hdrTextCol
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignVCenter
              spacing: 1

              Text {
                textFormat: Text.PlainText
                text: root.tr("display.hdr")
                color: theme.fg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.bodySmall
                font.weight: Font.Medium
              }

              Text {
                textFormat: Text.PlainText
                text: page.activeHdr.enabled
                  ? root.tr("display.hdrOn", page.activeHdr.cm === "hdr" ? "HDR" : "EDID", Math.round(Number(page.activeHdr.sdrMaxLuminance || 220)))
                  : (root.hdrAutoMode > 0 ? root.tr("display.hdrAuto") : root.tr("display.hdrOff"))
                color: (page.activeHdr.enabled || root.hdrAutoMode > 0) ? theme.accent : theme.dimFg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
              }
            }

            Text {
              textFormat: Text.PlainText
              text: "󰅂"
              color: hdrNavMouse.containsMouse ? theme.fg : theme.subtleFg
              font.family: theme.fontFamily
              font.pixelSize: Style.font.bodySmall
              Layout.alignment: Qt.AlignVCenter
            }
          }

          MouseArea {
            id: hdrNavMouse
            anchors.fill: parent
            anchors.margins: -Style.space(4)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.navigateTo("display-hdr")
          }
        }
      }
    }

    // --- 5b. Night Light Warmth Card ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: nlCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: nlCol
        width: parent.width
        spacing: Style.space(8)

        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: root.nightlightEnabled
              ? root.tr("display.nightLightOn", Math.round(nlSlider.dragging ? nlSlider.liveValue : root.nightlightTemp))
              : root.tr("display.nightLightOff")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
          }

          ToggleSwitch {
            checked: root.nightlightEnabled
            foreground: theme.fg
            Layout.alignment: Qt.AlignVCenter
            onToggled: root.toggleNightlight()
          }
        }

        ControlSlider {
          id: nlSlider
          bar: root.bar
          width: parent.width
          minimum: 2500
          maximum: 5500
          step: 100
          integer: true
          value: Math.max(2500, Math.min(5500, root.nightlightEnabled ? root.nightlightTemp : 4000))
          onReleased: function(v) { root.setNightlightTemp(Math.round(v / 100) * 100) }
        }

        SegmentedPills {
          theme: page.theme
          width: parent.width
          monospace: true
          itemHeight: Style.space(26)
          items: [
            { label: "2800K", value: "2800" },
            { label: "3500K", value: "3500" },
            { label: "4000K", value: "4000" },
            { label: "5000K", value: "5000" }
          ]
          currentValue: root.nightlightEnabled ? String(Math.round(root.nightlightTemp / 100) * 100) : ""
          onSelected: function(idx, val) { root.setNightlightTemp(Number(val)) }
        }
      }
    }

    // --- 6. Rotation Card ---
    BentoCard {
      visible: page.activeMon !== null
      theme: page.theme
      width: parent.width
      implicitHeight: rotCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: rotCol
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: root.tr("display.rotation", page.activeMon ? page.activeMon.rotation : 0)
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
        }

        SegmentedPills {
          theme: page.theme
          width: parent.width
          monospace: true
          itemHeight: Style.space(28)
          items: page.rotationItems
          currentValue: page.activeMon ? String(page.activeMon.rotation) : "0"
          onSelected: function(idx, val) {
            if (page.activeMon) root.setMonitorRotation(page.activeMon.name, String(val))
          }
        }
      }
    }
  }
}
