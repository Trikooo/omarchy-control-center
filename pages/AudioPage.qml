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
  property var expandedApps: ({})
  readonly property var groupedStreams: Model.groupAudioStreams(root.candidateStreams, root.tr("sound.device"))

  function isAppExpanded(key) {
    return !!expandedApps[String(key || "")]
  }

  function toggleAppExpanded(key) {
    var k = String(key || "")
    var next = Object.assign({}, expandedApps)
    next[k] = !next[k]
    expandedApps = next
  }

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
  TouchpadScroll { flickable: page }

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

          ControlSlider {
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
      model: page.groupedStreams
      delegate: BentoCard {
        id: appCard
        required property var modelData
        readonly property string appKey: String(modelData && modelData.key ? modelData.key : "")
        readonly property string appName: String(modelData && modelData.appName ? modelData.appName : root.tr("sound.device"))
        // Resolve live PwNode streams directly from root.candidateStreams so
        // QML never wraps PwNode pointers or arrays in QVariantList/QVariantMap.
        readonly property var streams: {
          var out = []
          var nodes = root.candidateStreams
          if (!nodes) return out
          for (var i = 0; i < nodes.length; i++) {
            var n = nodes[i]
            if (!n || !n.audio) continue
            var name = Model.streamAppName(n, root.tr("sound.device"))
            if (name.toLowerCase() === appKey) {
              out.push({ node: n, title: Model.streamMediaTitle(n, name) })
            }
          }
          return out
        }
        readonly property bool multiStream: streams.length > 1
        readonly property bool expanded: multiStream && page.isAppExpanded(appKey)
        readonly property string singleTitle: !multiStream && streams.length === 1 ? String(streams[0].title || "") : ""

        readonly property bool allMuted: {
          if (streams.length === 0) return false
          for (var i = 0; i < streams.length; i++) {
            var a = streams[i].node ? streams[i].node.audio : null
            if (a && !a.muted) return false
          }
          return true
        }

        readonly property real masterVolume: {
          if (streams.length === 0) return 1
          var sum = 0
          var count = 0
          var unmutedSum = 0
          var unmutedCount = 0
          for (var i = 0; i < streams.length; i++) {
            var a = streams[i].node ? streams[i].node.audio : null
            if (!a) continue
            var v = Math.max(0, Math.min(1, Number(a.volume) || 0))
            sum += v
            count++
            if (!a.muted) {
              unmutedSum += v
              unmutedCount++
            }
          }
          if (unmutedCount > 0) return unmutedSum / unmutedCount
          return count > 0 ? sum / count : 1
        }

        function setGroupVolume(v) {
          var clamped = Math.max(0, Math.min(1, Number(v) || 0))
          var shouldUnmute = clamped > 0 && allMuted
          for (var i = 0; i < streams.length; i++) {
            var a = streams[i].node ? streams[i].node.audio : null
            if (!a) continue
            a.volume = clamped
            if (shouldUnmute && a.muted) a.muted = false
          }
        }

        function toggleGroupMute() {
          var targetMute = !allMuted
          for (var i = 0; i < streams.length; i++) {
            var a = streams[i].node ? streams[i].node.audio : null
            if (a) a.muted = targetMute
          }
        }

        theme: page.theme
        width: col.width
        implicitHeight: streamCol.implicitHeight + Style.space(18)
        padding: Style.space(9)

        Column {
          id: streamCol
          width: parent.width
          spacing: Style.space(6)

          // --- App Header (click to expand/collapse tabs when multiple streams) ---
          Item {
            width: parent.width
            implicitHeight: appHeaderRow.implicitHeight
            height: implicitHeight

            RowLayout {
              id: appHeaderRow
              width: parent.width
              spacing: Style.space(6)

              Column {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 1

                RowLayout {
                  width: parent.width
                  spacing: Style.space(6)

                  Text {
                    Layout.fillWidth: !appCard.multiStream
                    Layout.maximumWidth: parent.width - (appCard.multiStream ? countPill.implicitWidth + Style.space(8) : 0)
                    text: appCard.appName
                    textFormat: Text.PlainText
                    color: theme.fg
                    font.family: theme.uiFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.weight: Font.Medium
                    maximumLineCount: 1
                    elide: Text.ElideRight
                  }

                  Rectangle {
                    id: countPill
                    visible: appCard.multiStream
                    implicitWidth: countPillRow.implicitWidth + Style.space(10)
                    implicitHeight: Style.space(18)
                    radius: Math.min(theme.radius, height / 2)
                    color: headerMouse.containsMouse || appCard.expanded ? theme.cardActiveFill : theme.cardHoverFill
                    border.width: 1
                    border.color: appCard.expanded ? theme.accent : theme.cardBorder
                    Layout.alignment: Qt.AlignVCenter

                    Behavior on color { ColorAnimation { duration: Style.duration(110) } }

                    Row {
                      id: countPillRow
                      anchors.centerIn: parent
                      spacing: Style.space(3)

                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: appCard.streams.length
                        color: appCard.expanded ? theme.accent : theme.dimFg
                        font.family: theme.uiFontFamily
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.DemiBold
                      }

                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: "󰅀"
                        color: appCard.expanded ? theme.accent : theme.dimFg
                        font.family: theme.fontFamily
                        font.pixelSize: Style.font.caption
                        rotation: appCard.expanded ? 180 : 0
                        Behavior on rotation { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
                      }
                    }
                  }

                  Item { Layout.fillWidth: appCard.multiStream }
                }

                Text {
                  visible: appCard.singleTitle !== ""
                  width: parent.width
                  text: appCard.singleTitle
                  textFormat: Text.PlainText
                  color: theme.dimFg
                  font.family: theme.uiFontFamily
                  font.pixelSize: Style.font.caption - 1
                  maximumLineCount: 1
                  elide: Text.ElideRight
                }
              }

              Text {
                id: streamPct
                Layout.alignment: Qt.AlignVCenter
                textFormat: Text.PlainText
                text: appCard.allMuted ? root.tr("common.off") : Math.round(appCard.masterVolume * 100) + "%"
                color: appCard.allMuted ? theme.dimFg : theme.accent
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            MouseArea {
              id: headerMouse
              anchors.fill: parent
              enabled: appCard.multiStream
              hoverEnabled: enabled
              cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: page.toggleAppExpanded(appCard.appKey)
            }
          }

          // --- Master App Volume Slider ---
          Row {
            width: parent.width
            spacing: Style.space(8)

            IconBadge {
              id: streamMuteBtn
              theme: page.theme
              anchors.verticalCenter: parent.verticalCenter
              size: Style.space(24)
              iconText: appCard.allMuted ? "󰖁" : "󰕾"
              active: !appCard.allMuted && appCard.masterVolume > 0
              onClicked: appCard.toggleGroupMute()
            }

            ControlSlider {
              bar: root.bar
              width: parent.width - streamMuteBtn.width - parent.spacing
              anchors.verticalCenter: parent.verticalCenter
              minimum: 0
              maximum: 1
              step: 0.05
              value: appCard.masterVolume
              onMoved: function(v) { appCard.setGroupVolume(v) }
              onRightClicked: appCard.toggleGroupMute()
            }
          }

          // --- Expandable Per-Tab / Per-Stream Sliders ---
          Column {
            visible: appCard.expanded
            width: parent.width
            spacing: Style.space(6)
            topPadding: Style.space(2)

            Rectangle {
              width: parent.width
              height: 1
              color: theme.cardBorder
            }

            Repeater {
              model: appCard.expanded ? appCard.streams.length : 0
              delegate: Column {
                id: tabItem
                required property int index
                readonly property var entry: index < appCard.streams.length ? appCard.streams[index] : null
                readonly property var streamNode: entry ? entry.node : null
                readonly property string tabTitle: entry && entry.title !== ""
                  ? entry.title
                  : (appCard.appName + " #" + (index + 1))

                width: parent.width
                spacing: Style.space(4)

                Item {
                  width: parent.width
                  height: Style.space(18)

                  Text {
                    anchors.left: parent.left
                    anchors.right: tabPct.left
                    anchors.rightMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    text: tabItem.tabTitle
                    textFormat: Text.PlainText
                    color: theme.dimFg
                    font.family: theme.uiFontFamily
                    font.pixelSize: Style.font.caption
                    maximumLineCount: 1
                    elide: Text.ElideRight
                  }

                  Text {
                    id: tabPct
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: tabItem.streamNode && tabItem.streamNode.audio
                      ? (tabItem.streamNode.audio.muted ? root.tr("common.off") : Math.round(tabItem.streamNode.audio.volume * 100) + "%")
                      : ""
                    color: tabItem.streamNode && tabItem.streamNode.audio && tabItem.streamNode.audio.muted ? theme.subtleFg : theme.dimFg
                    font.family: theme.fontFamily
                    font.pixelSize: Style.font.caption - 1
                  }
                }

                Row {
                  width: parent.width
                  spacing: Style.space(8)

                  IconBadge {
                    id: tabMuteBtn
                    theme: page.theme
                    anchors.verticalCenter: parent.verticalCenter
                    size: Style.space(22)
                    iconText: tabItem.streamNode && tabItem.streamNode.audio && tabItem.streamNode.audio.muted ? "󰖁" : "󰕾"
                    active: !!(tabItem.streamNode && tabItem.streamNode.audio && !tabItem.streamNode.audio.muted && tabItem.streamNode.audio.volume > 0)
                    onClicked: {
                      if (tabItem.streamNode && tabItem.streamNode.audio) {
                        tabItem.streamNode.audio.muted = !tabItem.streamNode.audio.muted
                      }
                    }
                  }

                  ControlSlider {
                    bar: root.bar
                    width: parent.width - tabMuteBtn.width - parent.spacing
                    anchors.verticalCenter: parent.verticalCenter
                    minimum: 0
                    maximum: 1
                    step: 0.05
                    value: tabItem.streamNode && tabItem.streamNode.audio ? tabItem.streamNode.audio.volume : 1
                    onMoved: function(v) {
                      if (tabItem.streamNode && tabItem.streamNode.audio) {
                        tabItem.streamNode.audio.volume = v
                        if (v > 0 && tabItem.streamNode.audio.muted) tabItem.streamNode.audio.muted = false
                      }
                    }
                    onRightClicked: {
                      if (tabItem.streamNode && tabItem.streamNode.audio) {
                        tabItem.streamNode.audio.muted = !tabItem.streamNode.audio.muted
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
