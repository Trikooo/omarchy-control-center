import QtQuick
import qs.Commons

// Bidirectional mirrored sparkline (btop / SRE mirror chart pattern):
// RX (download) spikes UP from the central zero-axis; TX (upload) mirrors DOWN.
// Uses soft-floor auto-scaling so idle noise stays calm while bursts pop cleanly.
Rectangle {
  id: mirror
  required property var theme
  property var upHistory: []      // RX (download) KB/s
  property var downHistory: []    // TX (upload) KB/s
  property int historyVersion: 0
  property real softFloorKbps: 64.0
  property color upColor: theme.accent
  property color downColor: theme.secondaryAccent

  readonly property real peakScaleKbps: {
    var peak = softFloorKbps
    var a = upHistory || []
    var b = downHistory || []
    for (var i = 0; i < a.length; i++) peak = Math.max(peak, Number(a[i]) || 0)
    for (var j = 0; j < b.length; j++) peak = Math.max(peak, Number(b[j]) || 0)
    return peak * 1.15
  }

  function formatRate(kbps) {
    var v = Number(kbps || 0)
    if (v >= 1024) return (v / 1024.0).toFixed(1) + " MB/s"
    if (v >= 10) return Math.round(v) + " KB/s"
    return v.toFixed(1) + " KB/s"
  }

  width: parent ? parent.width : Style.space(340)
  height: Style.space(58)
  radius: Math.min(theme.radius, Style.space(6))
  color: Qt.rgba(0, 0, 0, 0.26)
  border.width: 1
  border.color: theme.cardBorder
  clip: true

  onHistoryVersionChanged: if (visible) mirrorCanvas.requestPaint()
  onVisibleChanged: if (visible) mirrorCanvas.requestPaint()
  onWidthChanged: if (visible) mirrorCanvas.requestPaint()

  Canvas {
    id: mirrorCanvas
    anchors.fill: parent
    renderTarget: Canvas.FramebufferObject
    renderStrategy: Canvas.Cooperative

    function rgbaStr(c, a) {
      return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")"
    }

    function drawHalf(ctx, arr, midY, halfH, sign, scaleMax, col, padL, plotW) {
      var n = arr ? arr.length : 0
      if (n < 2) return
      var pts = []
      for (var i = 0; i < n; i++) {
        var v = Math.max(0, Number(arr[i]) || 0)
        var norm = Math.min(1.0, v / scaleMax)
        pts.push({
          x: padL + (i / (n - 1)) * plotW,
          y: midY + sign * (norm * halfH)
        })
      }

      // Filled gradient wave
      ctx.save()
      ctx.beginPath()
      ctx.moveTo(pts[0].x, midY)
      for (var j = 0; j < pts.length; j++) ctx.lineTo(pts[j].x, pts[j].y)
      ctx.lineTo(pts[pts.length - 1].x, midY)
      ctx.closePath()
      var grad = ctx.createLinearGradient(0, midY, 0, midY + sign * halfH)
      grad.addColorStop(0.0, rgbaStr(col, 0.08))
      grad.addColorStop(1.0, rgbaStr(col, 0.42))
      ctx.fillStyle = grad
      ctx.fill()
      ctx.restore()

      // Crisp outline
      ctx.save()
      ctx.beginPath()
      ctx.moveTo(pts[0].x, pts[0].y)
      for (var k = 1; k < pts.length; k++) ctx.lineTo(pts[k].x, pts[k].y)
      ctx.strokeStyle = rgbaStr(col, 0.92)
      ctx.lineWidth = 1.4
      ctx.lineJoin = "round"
      ctx.stroke()
      ctx.restore()
    }

    onPaint: {
      var ctx = getContext("2d")
      var w = width
      var h = height
      ctx.clearRect(0, 0, w, h)
      if (w <= 12 || h <= 12) return

      var padL = 6
      var padR = 6
      var padY = 6
      var plotW = w - padL - padR
      var midY = Math.round(h / 2)
      var halfH = Math.max(4, midY - padY)
      var scaleMax = Math.max(1, mirror.peakScaleKbps)

      // Center zero-axis dotted baseline
      ctx.save()
      ctx.strokeStyle = rgbaStr(mirror.theme.fg, 0.22)
      ctx.lineWidth = 1
      if (ctx.setLineDash) ctx.setLineDash([2, 3])
      ctx.beginPath()
      ctx.moveTo(padL, midY + 0.5)
      ctx.lineTo(w - padR, midY + 0.5)
      ctx.stroke()
      ctx.restore()

      // RX upward (-1), TX downward (+1)
      drawHalf(ctx, mirror.upHistory, midY, halfH, -1, scaleMax, mirror.upColor, padL, plotW)
      drawHalf(ctx, mirror.downHistory, midY, halfH, 1, scaleMax, mirror.downColor, padL, plotW)
    }
  }

  // Subtle auto-scale ceiling readout in top-right
  Text {
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.topMargin: Style.space(3)
    anchors.rightMargin: Style.space(6)
    textFormat: Text.PlainText
    text: "±" + mirror.formatRate(mirror.peakScaleKbps)
    color: mirror.theme.subtleFg
    font.family: mirror.theme.fontFamily
    font.pixelSize: Style.font.caption - 2
  }
}
