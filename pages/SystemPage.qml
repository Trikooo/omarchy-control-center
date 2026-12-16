import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import "../components"

Flickable {
  id: page
  required property var root
  required property var theme

  property string procSort: "cpu" // "cpu" | "mem"
  property int confirmKillPid: -1
  property string confirmKillStart: ""
  property string confirmKillName: ""

  readonly property var m: root.sysMetrics || ({})
  readonly property var cpu: m.cpu || ({ percent: 0, temp: -1, freqGhz: 0, load1: 0, cores: [] })
  readonly property var gpu: m.gpu || ({ available: false, name: "", percent: 0, temp: -1, vramUsedGb: 0, vramTotalGb: 0, vramPercent: 0, powerW: 0, powerLimitW: 0, clockMhz: 0 })
  readonly property var ram: m.ram || ({ usedGb: 0, cachedGb: 0, totalGb: 0, percent: 0, cachedPercent: 0 })
  readonly property var disk: m.disk || ({
    usedGb: 0, availGb: 0, totalGb: 0, percent: 0, fsType: "", model: "", temp: -1,
    readKbps: 0, writeKbps: 0, readMbps: 0, writeMbps: 0,
    readIops: 0, writeIops: 0, iops: 0,
    readLatencyMs: 0, writeLatencyMs: 0, latencyMs: 0,
    busyPercent: 0, queueDepth: 0, mounts: []
  })
  readonly property var diskMounts: disk && disk.mounts && disk.mounts.length ? disk.mounts : []
  readonly property int diskMountsCount: diskMounts.length
  readonly property var net: m.net || ({ rxKbps: 0, txKbps: 0 })
  readonly property var cores: Array.isArray(cpu.cores) ? cpu.cores : []
  readonly property int peakCorePercent: {
    var peak = 0
    for (var i = 0; i < cores.length; i++) {
      var v = Math.round(Number(cores[i] || 0))
      if (v > peak) peak = v
    }
    return peak
  }
  readonly property var procs: {
    if (procSort === "mem" && Array.isArray(m.topProcessesMem) && m.topProcessesMem.length > 0) {
      return m.topProcessesMem
    }
    return Array.isArray(m.topProcesses) ? m.topProcesses : []
  }

  Timer {
    id: killResetTimer
    interval: 3000
    repeat: false
    onTriggered: {
      page.confirmKillPid = -1
      page.confirmKillStart = ""
      page.confirmKillName = ""
    }
  }
  readonly property string cpuModel: String(m.cpuModel || "")
  readonly property string uptimeStr: String(m.uptime || "")
  readonly property bool cpuHot: Number(cpu.percent || 0) >= 85 || Number(cpu.temp || 0) >= 80
  readonly property bool gpuHot: Number(gpu.percent || 0) >= 90 || Number(gpu.temp || 0) >= 82
  readonly property bool diskHot: Number(disk.percent || 0) >= 90 || Number(disk.latencyMs || 0) >= 20 || Number(disk.busyPercent || 0) >= 85

  function fmtGbPair(used, total, decimals) {
    var u = Number(used || 0)
    var tot = Number(total || 0)
    if (tot <= 0) return "—"
    return (decimals > 0 ? u.toFixed(decimals) : Math.round(u)) + "/" + (decimals > 0 ? tot.toFixed(decimals) : Math.round(tot)) + "G"
  }

  function fmtNetRate(kbps) {
    var v = Number(kbps || 0)
    if (v >= 1024) return (v / 1024.0).toFixed(1) + " MB/s"
    if (v >= 10) return Math.round(v) + " KB/s"
    return v.toFixed(1) + " KB/s"
  }

  function fmtLatency(ms) {
    var v = Number(ms || 0)
    if (v <= 0) return "0.0 ms"
    if (v >= 10) return Math.round(v) + " ms"
    return v.toFixed(1) + " ms"
  }

  function fmtIops(n) {
    var v = Math.max(0, Math.round(Number(n || 0)))
    if (v >= 1000) return (v / 1000.0).toFixed(1) + "k"
    return String(v)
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

    // --- 1. Live Dual-Trace Oscilloscope + Hardware Vitals ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: scopeCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: scopeCol
        width: parent.width
        spacing: Style.space(8)

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: {
              var parts = []
              if (page.cpuModel) parts.push(page.cpuModel)
              if (page.gpu.available && page.gpu.name) parts.push(page.gpu.name)
              return parts.length > 0 ? parts.join(" · ") : root.tr("sys.resources")
            }
            color: theme.fg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            Layout.fillWidth: true
          }

          Text {
            visible: page.uptimeStr !== ""
            textFormat: Text.PlainText
            text: root.tr("sys.uptime", page.uptimeStr)
            color: theme.dimFg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        TelemetryGraph {
          theme: page.theme
          width: parent.width
          height: Style.space(96)
          primaryHistory: root.sysCpuHistory
          secondaryHistory: root.sysGpuHistory
          secondaryVisible: !!page.gpu.available
          historyVersion: root.sysHistoryVersion
          primaryLabel: "CPU"
          secondaryLabel: "GPU"
          primaryColor: page.cpuHot ? theme.urgent : theme.accent
          secondaryColor: page.gpuHot ? theme.urgent : theme.secondaryAccent
          sampleIntervalSec: 1.0
          showGridLabels: true
        }

        // Compact hardware vitals strip (no duplicate % or disk info already shown below)
        Row {
          visible: !page.gpu.available
          width: parent.width
          spacing: Style.space(5)
          readonly property real tileW: Math.floor((width - spacing * 2) / 3)

          Rectangle {
            width: parent.tileW
            height: Style.space(32)
            radius: Math.min(theme.radius, Style.space(4))
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04)
            border.width: 1
            border.color: theme.cardBorder

            Column {
              anchors.centerIn: parent
              width: parent.width - Style.space(10)
              spacing: 1
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: "TEMP"
                color: theme.subtleFg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.caption - 2
                font.weight: Font.Bold
                font.letterSpacing: 0.5
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: Number(page.cpu.temp || 0) > 0 ? (Math.round(Number(page.cpu.temp)) + "°C") : "—"
                color: Number(page.cpu.temp || 0) >= 80 ? theme.urgent : theme.fg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }
            }
          }

          Rectangle {
            width: parent.tileW
            height: Style.space(32)
            radius: Math.min(theme.radius, Style.space(4))
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04)
            border.width: 1
            border.color: theme.cardBorder

            Column {
              anchors.centerIn: parent
              width: parent.width - Style.space(10)
              spacing: 1
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: "CLOCK"
                color: theme.subtleFg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.caption - 2
                font.weight: Font.Bold
                font.letterSpacing: 0.5
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: Number(page.cpu.freqGhz || 0) > 0 ? (Number(page.cpu.freqGhz).toFixed(2) + " GHz") : "—"
                color: theme.fg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }
            }
          }

          Rectangle {
            width: parent.tileW
            height: Style.space(32)
            radius: Math.min(theme.radius, Style.space(4))
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04)
            border.width: 1
            border.color: theme.cardBorder

            Column {
              anchors.centerIn: parent
              width: parent.width - Style.space(10)
              spacing: 1
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: "LOAD"
                color: theme.subtleFg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.caption - 2
                font.weight: Font.Bold
                font.letterSpacing: 0.5
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: Number(page.cpu.load1 || 0).toFixed(2)
                color: page.cores.length > 0 && Number(page.cpu.load1 || 0) >= page.cores.length ? theme.urgent : theme.fg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }
            }
          }
        }

        Row {
          visible: !!page.gpu.available
          width: parent.width
          spacing: Style.space(6)
          readonly property real tileW: Math.floor((width - spacing) / 2)

          Rectangle {
            width: parent.tileW
            height: Style.space(34)
            radius: Math.min(theme.radius, Style.space(4))
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04)
            border.width: 1
            border.color: theme.cardBorder

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)
              spacing: Style.space(6)

              Rectangle {
                width: Style.space(3)
                height: Style.space(18)
                radius: 1
                color: page.cpuHot ? theme.urgent : theme.accent
                Layout.alignment: Qt.AlignVCenter
              }

              Column {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 1

                Text {
                  textFormat: Text.PlainText
                  text: "CPU"
                  color: theme.fg
                  font.family: theme.fontFamily
                  font.pixelSize: Style.font.caption
                  font.weight: Font.Bold
                }

                Text {
                  textFormat: Text.PlainText
                  text: (Number(page.cpu.temp || 0) > 0 ? (Math.round(Number(page.cpu.temp)) + "°C") : "—")
                    + (Number(page.cpu.freqGhz || 0) > 0 ? (" · " + Number(page.cpu.freqGhz).toFixed(2) + " GHz") : "")
                  color: page.cpuHot ? theme.urgent : theme.dimFg
                  font.family: theme.fontFamily
                  font.pixelSize: Style.font.caption - 1
                }
              }
            }
          }

          Rectangle {
            width: parent.tileW
            height: Style.space(34)
            radius: Math.min(theme.radius, Style.space(4))
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04)
            border.width: 1
            border.color: theme.cardBorder

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)
              spacing: Style.space(6)

              Rectangle {
                width: Style.space(3)
                height: Style.space(18)
                radius: 1
                color: page.gpuHot ? theme.urgent : theme.secondaryAccent
                Layout.alignment: Qt.AlignVCenter
              }

              Column {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 1

                Text {
                  textFormat: Text.PlainText
                  text: "GPU"
                  color: theme.fg
                  font.family: theme.fontFamily
                  font.pixelSize: Style.font.caption
                  font.weight: Font.Bold
                }

                Text {
                  textFormat: Text.PlainText
                  text: (Number(page.gpu.temp || 0) > 0 ? (Math.round(Number(page.gpu.temp)) + "°C") : "—")
                    + (Number(page.gpu.powerW || 0) > 0 ? (" · " + Math.round(Number(page.gpu.powerW)) + "W") : "")
                  color: page.gpuHot ? theme.urgent : theme.dimFg
                  font.family: theme.fontFamily
                  font.pixelSize: Style.font.caption - 1
                }
              }
            }
          }
        }
      }
    }

    // --- 2. Per-Core LED Spectrum Matrix ---
    BentoCard {
      visible: page.cores.length > 0
      theme: page.theme
      width: parent.width
      implicitHeight: coreCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: coreCol
        width: parent.width
        spacing: Style.space(6)

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: root.tr("sys.threads", page.cores.length)
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            Layout.fillWidth: true
          }

          Text {
            visible: page.cores.length > 0
            textFormat: Text.PlainText
            text: "Peak " + page.peakCorePercent + "%"
            color: page.peakCorePercent >= 90 ? theme.urgent : theme.dimFg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        CoreMatrix {
          theme: page.theme
          width: parent.width
          cores: page.cores
          updateVersion: root.sysHistoryVersion
        }
      }
    }

    // --- 3. Mirrored Bidirectional Network I/O Scope ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: netCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: netCol
        width: parent.width
        spacing: Style.space(6)

        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: root.tr("sys.networkIo")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            Layout.fillWidth: true
          }

          Text {
            textFormat: Text.PlainText
            text: "↓ " + page.fmtNetRate(page.net.rxKbps)
            color: theme.accent
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
          }

          Text {
            textFormat: Text.PlainText
            text: "↑ " + page.fmtNetRate(page.net.txKbps)
            color: theme.secondaryAccent
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
          }
        }

        MirrorSparkline {
          theme: page.theme
          width: parent.width
          height: Style.space(54)
          upHistory: root.sysNetRxHistory
          downHistory: root.sysNetTxHistory
          historyVersion: root.sysHistoryVersion
        }
      }
    }

    // --- 4. Storage & Disk I/O (Throughput, Latency, IOPS, Busy%, Mounts) ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: storageCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: storageCol
        width: parent.width
        spacing: Style.space(7)

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: "STORAGE" + (page.disk.model ? (" · " + String(page.disk.model)) : "")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            elide: Text.ElideRight
            Layout.fillWidth: true
          }

          Text {
            textFormat: Text.PlainText
            text: "R " + page.fmtNetRate(page.disk.readKbps !== undefined ? page.disk.readKbps : (Number(page.disk.readMbps || 0) * 1024))
            color: theme.accent
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
          }

          Text {
            textFormat: Text.PlainText
            text: "W " + page.fmtNetRate(page.disk.writeKbps !== undefined ? page.disk.writeKbps : (Number(page.disk.writeMbps || 0) * 1024))
            color: theme.secondaryAccent
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
          }
        }

        MirrorSparkline {
          theme: page.theme
          width: parent.width
          height: Style.space(50)
          upHistory: root.sysDiskReadHistory
          downHistory: root.sysDiskWriteHistory
          historyVersion: root.sysHistoryVersion
          softFloorKbps: 256.0
        }

        // 4-tile Disk I/O health strip: Latency, IOPS, Busy%, Temp (or Queue)
        Row {
          width: parent.width
          spacing: Style.space(5)
          readonly property real statW: Math.floor((width - spacing * 3) / 4)

          Rectangle {
            width: parent.statW
            height: Style.space(32)
            radius: Math.min(theme.radius, Style.space(4))
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04)
            border.width: 1
            border.color: theme.cardBorder

            Column {
              anchors.centerIn: parent
              width: parent.width - Style.space(6)
              spacing: 1
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: "LATENCY"
                color: theme.subtleFg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.caption - 2
                font.weight: Font.Bold
                font.letterSpacing: 0.5
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: page.fmtLatency(page.disk.latencyMs)
                color: Number(page.disk.latencyMs || 0) >= 20 ? theme.urgent : theme.fg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }
            }
          }

          Rectangle {
            width: parent.statW
            height: Style.space(32)
            radius: Math.min(theme.radius, Style.space(4))
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04)
            border.width: 1
            border.color: theme.cardBorder

            Column {
              anchors.centerIn: parent
              width: parent.width - Style.space(6)
              spacing: 1
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: "IOPS"
                color: theme.subtleFg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.caption - 2
                font.weight: Font.Bold
                font.letterSpacing: 0.5
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: page.fmtIops(page.disk.iops) + "/s"
                color: theme.fg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }
            }
          }

          Rectangle {
            width: parent.statW
            height: Style.space(32)
            radius: Math.min(theme.radius, Style.space(4))
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04)
            border.width: 1
            border.color: theme.cardBorder

            Column {
              anchors.centerIn: parent
              width: parent.width - Style.space(6)
              spacing: 1
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: "BUSY"
                color: theme.subtleFg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.caption - 2
                font.weight: Font.Bold
                font.letterSpacing: 0.5
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: Math.round(Number(page.disk.busyPercent || 0)) + "%"
                color: Number(page.disk.busyPercent || 0) >= 85 ? theme.urgent : theme.fg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }
            }
          }

          Rectangle {
            width: parent.statW
            height: Style.space(32)
            radius: Math.min(theme.radius, Style.space(4))
            color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04)
            border.width: 1
            border.color: theme.cardBorder

            Column {
              anchors.centerIn: parent
              width: parent.width - Style.space(6)
              spacing: 1
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: Number(page.disk.temp || 0) > 0 ? "TEMP" : "QUEUE"
                color: theme.subtleFg
                font.family: theme.uiFontFamily
                font.pixelSize: Style.font.caption - 2
                font.weight: Font.Bold
                font.letterSpacing: 0.5
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: Number(page.disk.temp || 0) > 0
                  ? (Math.round(Number(page.disk.temp)) + "°C")
                  : String(Math.round(Number(page.disk.queueDepth || 0)))
                color: Number(page.disk.temp || 0) >= 70 ? theme.urgent : theme.fg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption - 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }
            }
          }
        }

        // Mounted partitions / filesystems
        Repeater {
          model: page.diskMountsCount
          delegate: MetricBar {
            required property int index
            readonly property var mnt: index < page.diskMountsCount ? page.diskMounts[index] : ({})
            readonly property string mntPath: String(mnt.mount || "/")
            readonly property string fsStr: mnt.fsType ? String(mnt.fsType) : ""
            theme: page.theme
            width: parent.width
            label: mntPath === "/" ? "/ root" : mntPath
            labelWidth: Style.space(68)
            valueWidth: Style.space(126)
            percent: Number(mnt.percent || 0)
            valueText: page.fmtGbPair(mnt.usedGb, mnt.totalGb, Number(mnt.totalGb || 0) < 10 ? 1 : 0)
              + (fsStr !== "" ? (" · " + fsStr) : "")
            hot: Number(mnt.percent || 0) >= 90
          }
        }

        MetricBar {
          visible: page.diskMountsCount === 0
          theme: page.theme
          width: parent.width
          label: "DISK"
          labelWidth: Style.space(68)
          valueWidth: Style.space(126)
          percent: Number(page.disk.percent || 0)
          valueText: page.fmtGbPair(page.disk.usedGb, page.disk.totalGb, 0)
          hot: Number(page.disk.percent || 0) >= 90
        }
      }
    }

    // --- 5. Memory Breakdown ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: memCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: memCol
        width: parent.width
        spacing: Style.space(7)

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: "MEMORY"
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            Layout.fillWidth: true
          }

          Text {
            visible: Number(page.ram.cachedGb || 0) > 0
            textFormat: Text.PlainText
            text: Number(page.ram.cachedGb || 0).toFixed(1) + "G cached"
            color: theme.subtleFg
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption - 1
          }
        }

        MetricBar {
          theme: page.theme
          width: parent.width
          label: "RAM"
          labelWidth: Style.space(42)
          valueWidth: Style.space(90)
          percent: Number(page.ram.percent || 0)
          secondaryPercent: Number(page.ram.cachedPercent || 0)
          valueText: page.fmtGbPair(page.ram.usedGb, page.ram.totalGb, 1)
          hot: Number(page.ram.percent || 0) >= 88
        }

        MetricBar {
          visible: !!page.gpu.available && Number(page.gpu.vramTotalGb || 0) > 0
          theme: page.theme
          width: parent.width
          label: "VRAM"
          labelWidth: Style.space(42)
          valueWidth: Style.space(90)
          percent: Number(page.gpu.vramPercent || 0)
          valueText: page.fmtGbPair(page.gpu.vramUsedGb, page.gpu.vramTotalGb, 1)
          hot: Number(page.gpu.vramPercent || 0) >= 90
        }
      }
    }

    // --- 5. Top Processes (Sortable CPU / MEM + Safe Quick-Kill) ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: procCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: procCol
        width: parent.width
        spacing: Style.space(5)

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: root.tr("sys.processes")
            color: theme.dimFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            Layout.fillWidth: true
          }

          Text {
            textFormat: Text.PlainText
            text: page.procSort === "cpu" ? "CPU ▼" : "CPU"
            color: page.procSort === "cpu" ? theme.accent : (cpuHdrMouse.containsMouse ? theme.fg : theme.subtleFg)
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            font.weight: page.procSort === "cpu" ? Font.Bold : Font.Normal
            horizontalAlignment: Text.AlignRight
            Layout.preferredWidth: Style.space(52)

            MouseArea {
              id: cpuHdrMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: page.procSort = "cpu"
            }
          }

          Text {
            textFormat: Text.PlainText
            text: page.procSort === "mem" ? "MEM ▼" : "MEM"
            color: page.procSort === "mem" ? theme.accent : (memHdrMouse.containsMouse ? theme.fg : theme.subtleFg)
            font.family: theme.fontFamily
            font.pixelSize: Style.font.caption
            font.weight: page.procSort === "mem" ? Font.Bold : Font.Normal
            horizontalAlignment: Text.AlignRight
            Layout.preferredWidth: Style.space(52)

            MouseArea {
              id: memHdrMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: page.procSort = "mem"
            }
          }

          Item { Layout.preferredWidth: Style.space(18) }
        }

        Repeater {
          model: page.procs
          delegate: Item {
            id: procRow
            required property var modelData
            readonly property int pidVal: Number(modelData.pid || 0)
            readonly property string startVal: String(modelData.startTime || "")
            readonly property string nameVal: String(modelData.name || "")
            readonly property bool canKill: pidVal > 1 && startVal !== "" && nameVal !== "" && modelData.own !== false
            readonly property real cpuVal: Number(modelData.cpu || 0)
            readonly property real memVal: Number(modelData.mem || 0)
            readonly property real activeMetric: page.procSort === "mem" ? memVal : cpuVal
            readonly property real barRatio: Math.max(0, Math.min(1, activeMetric / (page.procSort === "mem" ? 50.0 : 100.0)))
            readonly property bool confirming: canKill && page.confirmKillPid === pidVal && page.confirmKillStart === startVal && page.confirmKillName === nameVal

            width: procCol.width
            height: Style.space(22)

            HoverHandler { id: procRowHover }

            // Subtle proportional micro-bar behind row
            Rectangle {
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: Math.max(barRatio > 0.005 ? Style.space(3) : 0, parent.width * barRatio)
              radius: Math.min(theme.radius, Style.space(3))
              color: activeMetric >= 50
                ? Qt.rgba(theme.urgent.r, theme.urgent.g, theme.urgent.b, 0.16)
                : Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.12)
            }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: Style.space(4)
              anchors.rightMargin: Style.space(2)
              spacing: Style.space(6)

              Text {
                textFormat: Text.PlainText
                text: String(modelData.name || "")
                color: theme.fg
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
                Layout.fillWidth: true
              }

              Text {
                textFormat: Text.PlainText
                text: cpuVal.toFixed(1) + "%"
                color: cpuVal >= 50 ? theme.urgent : (page.procSort === "cpu" ? theme.accent : theme.dimFg)
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption
                horizontalAlignment: Text.AlignRight
                Layout.preferredWidth: Style.space(52)
              }

              Text {
                textFormat: Text.PlainText
                text: memVal.toFixed(1) + "%"
                color: memVal >= 25 ? theme.urgent : (page.procSort === "mem" ? theme.accent : theme.dimFg)
                font.family: theme.fontFamily
                font.pixelSize: Style.font.caption
                horizontalAlignment: Text.AlignRight
                Layout.preferredWidth: Style.space(52)
              }

              Rectangle {
                visible: procRow.canKill && (procRowHover.hovered || procRow.confirming)
                Layout.preferredWidth: procRow.confirming ? Style.space(36) : Style.space(18)
                Layout.preferredHeight: Style.space(18)
                Layout.alignment: Qt.AlignVCenter
                radius: Math.min(theme.radius, Style.space(3))
                color: procRow.confirming
                  ? theme.urgent
                  : (killMouse.containsMouse ? Qt.rgba(theme.urgent.r, theme.urgent.g, theme.urgent.b, 0.22) : "transparent")

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: procRow.confirming ? "Kill" : "×"
                  color: procRow.confirming ? theme.badgeOnText : theme.urgent
                  font.family: theme.fontFamily
                  font.pixelSize: procRow.confirming ? (Style.font.caption - 2) : Style.font.bodySmall
                  font.weight: Font.Bold
                }

                MouseArea {
                  id: killMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    if (!procRow.confirming) {
                      page.confirmKillPid = procRow.pidVal
                      page.confirmKillStart = procRow.startVal
                      page.confirmKillName = procRow.nameVal
                      killResetTimer.restart()
                    } else {
                      var p = procRow.pidVal
                      var st = procRow.startVal
                      var nm = procRow.nameVal
                      page.confirmKillPid = -1
                      page.confirmKillStart = ""
                      page.confirmKillName = ""
                      root.killProcess(p, st, nm)
                    }
                  }
                }
              }

              Item {
                visible: !(procRow.canKill && (procRowHover.hovered || procRow.confirming))
                Layout.preferredWidth: Style.space(18)
              }
            }
          }
        }

        Text {
          visible: page.procs.length === 0
          textFormat: Text.PlainText
          text: root.tr("sys.loading")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }

    // --- 6. Power Profile Card (laptops / battery devices only) ---
    BentoCard {
      visible: root.batteryPresent && root.powerProfileItems.length > 0
      theme: page.theme
      width: parent.width
      implicitHeight: pwrCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: pwrCol
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: root.tr("sys.powerProfile")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
        }

        SegmentedPills {
          theme: page.theme
          width: parent.width
          items: root.powerProfileItems
          currentValue: root.activePowerProfile
          onSelected: function(idx, val) { root.setPowerProfile(String(val)) }
        }
      }
    }
  }
}
