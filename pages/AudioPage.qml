import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import "../components"
import "../ControlCenterModel.js" as Model

Flickable {
  id: page
  required property var root
  required property var theme

  readonly property string activeSourceName: root.source ? String(root.source.name || "") : ""
  readonly property var hwInfo: root.audioHw || ({ present: false, controls: [] })
  readonly property var hwControls: Array.isArray(hwInfo.controls) ? hwInfo.controls : []

  // Restart live VU stream cleanly whenever the default microphone changes.
  onActiveSourceNameChanged: {
    if (micMeterProc.running) {
      micMeterProc.running = false
      micMeterRestartTimer.restart()
    }
  }

  Timer {
    id: micMeterRestartTimer
    interval: 120
    repeat: false
    onTriggered: {
      if (root.opened && root.currentPage === "audio" && !root.inputMuted && !!root.source) micMeterProc.running = true
    }
  }

  // Live PipeWire VU meter — ONLY runs while AudioPage is visible and mic is unmuted.
  Process {
    id: micMeterProc
    command: page.activeSourceName
      ? ["/usr/bin/python3", root.micMeterScript, page.activeSourceName]
      : ["/usr/bin/python3", root.micMeterScript]
    running: root.opened && root.currentPage === "audio" && !root.inputMuted && !!root.source
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var d = JSON.parse(String(line || "{}"))
          if (d && d.rms !== undefined) {
            vuMeter.pushSample(d.rms, d.peak, d.db, !!d.clip)
          }
        } catch (e) {}
      }
    }
  }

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

    // --- External USB Audio Interface Hardware DSP Card (auto-detected) ---
    BentoCard {
      visible: !!page.hwInfo.present && page.hwControls.length > 0
      theme: page.theme
      width: col.width
      implicitHeight: hwCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: hwCol
        width: parent.width
        spacing: Style.space(8)

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: "󰓃"
            color: theme.accent
            font.family: theme.fontFamily
            font.pixelSize: Style.font.body
            Layout.alignment: Qt.AlignVCenter
          }

          Text {
            textFormat: Text.PlainText
            text: String(page.hwInfo.name || root.tr("sound.usbInterface"))
            color: theme.fg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.bodySmall
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
          }

          Text {
            textFormat: Text.PlainText
            text: root.tr("sound.hardwareDsp")
            color: theme.subtleFg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption - 1
            Layout.alignment: Qt.AlignVCenter
          }
        }

        Row {
          id: dspRow
          width: parent.width
          spacing: Style.space(6)
          readonly property int count: page.hwControls.length
          readonly property real pillW: count > 0 ? Math.floor((width - spacing * (count - 1)) / count) : width

          Repeater {
            model: page.hwControls
            delegate: Rectangle {
              required property var modelData
              readonly property bool isBool: modelData.kind === "bool"
              readonly property bool isOn: isBool ? !!modelData.value : (String(modelData.value).toLowerCase() === "inst")
              readonly property bool isWarn: !!modelData.warn && isOn
              readonly property string displayLbl: isBool
                ? String(modelData.label || "")
                : (String(modelData.label || "") + ": " + String(modelData.value || ""))

              width: dspRow.pillW
              height: Style.space(28)
              radius: Math.min(theme.radius, Style.space(4))
              color: isWarn
                ? theme.urgent
                : (isOn ? theme.badgeOnFill : (dspMouse.containsMouse ? theme.cardHoverFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.06)))
              border.width: isOn ? 0 : 1
              border.color: dspMouse.containsMouse && !isOn ? theme.cardHoverBorder : theme.cardBorder

              Behavior on color { ColorAnimation { duration: Style.duration(110) } }

              Text {
                anchors.centerIn: parent
                width: parent.width - Style.space(6)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: displayLbl
                color: isOn ? theme.badgeOnText : theme.fg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                font.weight: isOn ? Font.Bold : Font.Medium
                elide: Text.ElideRight
              }

              MouseArea {
                id: dspMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleAudioHwControl(modelData)
              }
            }
          }
        }
      }
    }

    // --- Output Devices Section ---
    SectionLabel {
      theme: page.theme
      text: root.tr("sound.outputs")
    }

    Text {
      visible: root.filteredSinks.length === 0
      width: parent.width
      textFormat: Text.PlainText
      text: root.tr("sound.noOutputs")
      color: theme.dimFg
      font.family: theme.uiFontFamily
      font.pixelSize: Style.font.caption
    }

    Repeater {
      model: root.filteredSinks
      delegate: DeviceRow {
        required property var modelData
        readonly property bool isDefault: !!(root.sink && modelData && root.sink.name === modelData.name)
        readonly property var meta: Model.describeAudioNode(modelData, false, page.hwInfo)
        theme: page.theme
        width: col.width
        iconText: meta.glyph
        title: meta.title
        subtitle: meta.subtitle
        active: isDefault
        opacity: meta.isVirtual && !isDefault ? 0.72 : 1.0
        showCheck: true
        onClicked: root.setDefaultSink(modelData)
      }
    }

    // --- Microphone Section ---
    SectionLabel {
      visible: root.filteredSources.length > 0 || !!root.source
      theme: page.theme
      text: root.tr("sound.mic", root.inputMuted ? root.tr("common.off") : Math.round(root.inputVolume * 100) + "%")
    }

    BentoCard {
      visible: !!root.source
      theme: page.theme
      width: col.width
      implicitHeight: micCtrlCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: micCtrlCol
        width: parent.width
        spacing: Style.space(8)

        Row {
          width: parent.width
          spacing: Style.space(10)

          IconBadge {
            id: micBadge
            theme: page.theme
            anchors.verticalCenter: parent.verticalCenter
            size: Style.space(28)
            iconText: root.inputMuted ? "󰍭" : "󰍬"
            active: !root.inputMuted
            onClicked: root.toggleInputMute()
          }

          PanelSlider {
            bar: root.bar
            width: parent.width - micBadge.width - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            minimum: 0
            maximum: 1
            step: 0.05
            value: root.inputVolume
            onMoved: function(v) { root.setInputVolume(v) }
            onRightClicked: root.toggleInputMute()
          }
        }

        VuMeter {
          id: vuMeter
          theme: page.theme
          width: parent.width
          muted: root.inputMuted
        }
      }
    }

    Text {
      visible: root.filteredSources.length === 0
      width: parent.width
      textFormat: Text.PlainText
      text: root.tr("sound.noMics")
      color: theme.dimFg
      font.family: theme.uiFontFamily
      font.pixelSize: Style.font.caption
    }

    Repeater {
      model: root.filteredSources
      delegate: DeviceRow {
        required property var modelData
        readonly property bool isDefaultSrc: !!(root.source && modelData && root.source.name === modelData.name)
        readonly property var meta: Model.describeAudioNode(modelData, true, page.hwInfo)
        theme: page.theme
        width: col.width
        iconText: meta.glyph
        title: meta.title
        subtitle: meta.subtitle
        active: isDefaultSrc
        opacity: meta.isVirtual && !isDefaultSrc ? 0.72 : 1.0
        showCheck: true
        onClicked: root.setDefaultSource(modelData)
      }
    }

    // --- Per-App Streams Section ---
    SectionLabel {
      visible: root.candidateStreams.length > 0
      theme: page.theme
      text: root.tr("sound.apps")
    }

    Repeater {
      model: root.candidateStreams
      delegate: BentoCard {
        required property var modelData
        theme: page.theme
        width: col.width
        implicitHeight: streamCol.implicitHeight + Style.space(18)
        padding: Style.space(9)

        Column {
          id: streamCol
          width: parent.width
          spacing: Style.space(6)

          Item {
            width: parent.width
            height: Style.space(20)

            Text {
              anchors.left: parent.left
              anchors.right: streamPct.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              text: Model.friendlyDeviceLabel(modelData, root.tr("sound.device"))
              textFormat: Text.PlainText
              color: theme.fg
              font.family: theme.uiFontFamily
              font.pixelSize: Style.font.caption
              font.weight: Font.Medium
              elide: Text.ElideRight
            }

            Text {
              id: streamPct
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: modelData.audio
                ? (modelData.audio.muted ? root.tr("common.off") : Math.round(modelData.audio.volume * 100) + "%")
                : ""
              color: modelData.audio && modelData.audio.muted ? theme.dimFg : theme.accent
              font.family: theme.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Row {
            width: parent.width
            spacing: Style.space(8)

            IconBadge {
              id: streamMuteBtn
              theme: page.theme
              anchors.verticalCenter: parent.verticalCenter
              size: Style.space(24)
              iconText: modelData.audio && modelData.audio.muted ? "󰖁" : "󰕾"
              active: !!(modelData.audio && !modelData.audio.muted && modelData.audio.volume > 0)
              onClicked: {
                if (modelData && modelData.audio) modelData.audio.muted = !modelData.audio.muted
              }
            }

            PanelSlider {
              bar: root.bar
              width: parent.width - streamMuteBtn.width - parent.spacing
              anchors.verticalCenter: parent.verticalCenter
              minimum: 0
              maximum: 1
              step: 0.05
              value: modelData.audio ? modelData.audio.volume : 1
              onMoved: function(v) {
                if (modelData && modelData.audio) {
                  modelData.audio.volume = v
                  if (v > 0 && modelData.audio.muted) modelData.audio.muted = false
                }
              }
            }
          }
        }
      }
    }
  }
}
