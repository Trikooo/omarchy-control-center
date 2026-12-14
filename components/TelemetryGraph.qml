import QtQuick
import qs.Commons

// GPU-accelerated dual-trace smooth Bezier oscilloscope with Teenage Engineering
// dot-matrix grid, phosphor glow stroke, and interactive hover-scrubbing.
Rectangle {
  id: scope
  required property var theme
  property var primaryHistory: []
  property var secondaryHistory: []
  property bool secondaryVisible: true
  property int historyVersion: 0
  property string primaryLabel: "CPU"
  property string secondaryLabel: "GPU"
  property color primaryColor: theme.accent
  property color secondaryColor: theme.secondaryAccent
  property real sampleIntervalSec: 1.0
  property bool showLegend: true
  property bool showGridLabels: false
  property bool interactive: true

  property int hoverIndex: -1
  property int paintedVersion: -1
  readonly property bool hovering: interactive && scopeMouse.containsMouse && hoverIndex >= 0

  readonly property int pointCount: Math.max(primaryHistory ? primaryHistory.length : 0, 2)
  readonly property real latestPrimary: primaryHistory && primaryHistory.length > 0 ? Number(primaryHistory[primaryHistory.length - 1] || 0) : 0
  readonly property real latestSecondary: secondaryHistory && secondaryHistory.length > 0 ? Number(secondaryHistory[secondaryHistory.length - 1] || 0) : 0
  readonly property real inspectedPrimary: hovering && primaryHistory && hoverIndex < primaryHistory.length ? Number(primaryHistory[hoverIndex] || 0) : latestPrimary
  readonly property real inspectedSecondary: hovering && secondaryHistory && hoverIndex < secondaryHistory.length ? Number(secondaryHistory[hoverIndex] || 0) : latestSecondary
  readonly property int ageSeconds: hovering ? Math.round((pointCount - 1 - hoverIndex) * sampleIntervalSec) : 0

  width: parent ? parent.width : Style.space(340)
  height: Style.space(76)
  radius: Math.min(theme.radius, Style.space(6))
  color: Qt.rgba(0, 0, 0, 0.26)
  border.width: 1
  border.color: hovering ? theme.cardHoverBorder : theme.cardBorder
  clip: true

  Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }

  onHistoryVersionChanged: if (visible) { paintedVersion = historyVersion; canvas.requestPaint() }
  onVisibleChanged: if (visible && paintedVersion !== historyVersion) { paintedVersion = historyVersion; Qt.callLater(canvas.requestPaint) }
  onWidthChanged: if (visible) canvas.requestPaint()
  onHeightChanged: if (visible) canvas.requestPaint()
  onHoverIndexChanged: if (visible) canvas.requestPaint()
  onPrimaryColorChanged: if (visible) canvas.requestPaint()
  onSecondaryColorChanged: if (visible) canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    renderTarget: Canvas.FramebufferObject
    renderStrategy: Canvas.Cooperative

    function rgbaStr(c, a) {
      return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")"
    }

    function computePoints(arr, padL, padR, padT, padB, w, h) {
      var n = arr ? arr.length : 0
      if (n < 2) return []
      var plotW = Math.max(1, w - padL - padR)
      var plotH = Math.max(1, h - padT - padB)
      var pts = []
      for (var i = 0; i < n; i++) {
        var v = Math.max(0, Math.min(100, Number(arr[i]) || 0))
        var px = padL + (i / (n - 1)) * plotW
        var py = padT + plotH - (v / 100.0) * plotH
        pts.push({ x: px, y: py, v: v })
      }
      return pts
    }

    // Smooth Catmull-Rom spline converted to cubic Beziers, clamped to plot bounds.
    function traceSpline(ctx, pts, minY, maxY) {
      if (pts.length < 2) return
      ctx.moveTo(pts[0].x, pts[0].y)
      for (var i = 0; i < pts.length - 1; i++) {
        var p0 = pts[i > 0 ? i - 1 : i]
        var p1 = pts[i]
        var p2 = pts[i + 1]
        var p3 = pts[i + 2 < pts.length ? i + 2 : i + 1]
        var cp1x = p1.x + (p2.x - p0.x) / 6.0
        var cp1y = Math.max(minY, Math.min(maxY, p1.y + (p2.y - p0.y) / 6.0))
        var cp2x = p2.x - (p3.x - p1.x) / 6.0
        var cp2y = Math.max(minY, Math.min(maxY, p2.y - (p3.y - p1.y) / 6.0))
        ctx.bezierCurveTo(cp1x, cp1y, cp2x, cp2y, p2.x, p2.y)
      }
    }

    function drawSeries(ctx, pts, col, padT, bottomY, fillTopAlpha, glowAlpha, lineW, dashed) {
      if (pts.length < 2) return

      // Vertical gradient area fill
      ctx.save()
      ctx.beginPath()
      traceSpline(ctx, pts, padT, bottomY)
      ctx.lineTo(pts[pts.length - 1].x, bottomY)
      ctx.lineTo(pts[0].x, bottomY)
      ctx.closePath()
      var grad = ctx.createLinearGradient(0, padT, 0, bottomY)
      grad.addColorStop(0.0, rgbaStr(col, fillTopAlpha))
      grad.addColorStop(1.0, rgbaStr(col, 0.01))
      ctx.fillStyle = grad
      ctx.fill()
      ctx.restore()

      // Soft phosphor under-glow (zero shadowBlur overhead)
      if (glowAlpha > 0) {
        ctx.save()
        ctx.beginPath()
        traceSpline(ctx, pts, padT, bottomY)
        ctx.strokeStyle = rgbaStr(col, glowAlpha)
        ctx.lineWidth = lineW + 3.2
        ctx.lineJoin = "round"
        ctx.lineCap = "round"
        ctx.stroke()
        ctx.restore()
      }

      // Crisp primary waveform stroke
      ctx.save()
      ctx.beginPath()
      if (dashed && ctx.setLineDash) ctx.setLineDash([4, 2.5])
      traceSpline(ctx, pts, padT, bottomY)
      ctx.strokeStyle = rgbaStr(col, 0.96)
      ctx.lineWidth = lineW
      ctx.lineJoin = "round"
      ctx.lineCap = "round"
      ctx.stroke()
      ctx.restore()

      // Live phosphor tip dot
      var last = pts[pts.length - 1]
      ctx.save()
      ctx.beginPath()
      ctx.arc(last.x, last.y, 4.2, 0, Math.PI * 2)
      ctx.fillStyle = rgbaStr(col, 0.25)
      ctx.fill()
      ctx.beginPath()
      ctx.arc(last.x, last.y, 2.1, 0, Math.PI * 2)
      ctx.fillStyle = rgbaStr(col, 1.0)
      ctx.fill()
      ctx.restore()
    }

    onPaint: {
      var ctx = getContext("2d")
      var w = width
      var h = height
      ctx.clearRect(0, 0, w, h)
      if (w <= 8 || h <= 8) return

      var padL = 6
      var padR = 7
      var padT = scope.showLegend ? 20 : 8
      var padB = 6
      var bottomY = h - padB
      var plotW = w - padL - padR
      var plotH = Math.max(1, bottomY - padT)

      // 1. Subtle dot-matrix oscilloscope grid (3 horizontal x 8 vertical divisions)
      ctx.fillStyle = rgbaStr(scope.theme.fg, 0.16)
      for (var gy = 1; gy <= 3; gy++) {
        var yy = Math.round(padT + (plotH * gy) / 4.0)
        for (var gx = 0; gx <= 12; gx++) {
          var xx = Math.round(padL + (plotW * gx) / 12.0)
          ctx.fillRect(xx, yy, 1.2, 1.2)
        }
      }

      // Baseline hairline
      ctx.strokeStyle = rgbaStr(scope.theme.fg, 0.08)
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(padL, bottomY + 0.5)
      ctx.lineTo(w - padR, bottomY + 0.5)
      ctx.stroke()

      // Micro corner reticles (aerospace / Teenage Engineering HUD touch)
      var ret = 5
      ctx.strokeStyle = rgbaStr(scope.theme.fg, 0.22)
      ctx.lineWidth = 1
      ctx.beginPath()
      // bottom-left
      ctx.moveTo(3.5, h - 3.5 - ret); ctx.lineTo(3.5, h - 3.5); ctx.lineTo(3.5 + ret, h - 3.5)
      // bottom-right
      ctx.moveTo(w - 3.5 - ret, h - 3.5); ctx.lineTo(w - 3.5, h - 3.5); ctx.lineTo(w - 3.5, h - 3.5 - ret)
      ctx.stroke()

      var pPts = computePoints(scope.primaryHistory, padL, padR, padT, padB, w, h)
      var sPts = scope.secondaryVisible ? computePoints(scope.secondaryHistory, padL, padR, padT, padB, w, h) : []

      // 2. Secondary series first (GPU)
      if (sPts.length >= 2) {
        drawSeries(ctx, sPts, scope.secondaryColor, padT, bottomY, 0.18, 0.12, 1.5, false)
      }

      // 3. Primary series on top (CPU)
      if (pPts.length >= 2) {
        drawSeries(ctx, pPts, scope.primaryColor, padT, bottomY, 0.30, 0.18, 1.8, false)
      }

      // 4. Interactive hover crosshair + target reticles
      if (scope.hovering && pPts.length >= 2) {
        var idx = Math.max(0, Math.min(pPts.length - 1, scope.hoverIndex))
        var hx = pPts[idx].x

        ctx.save()
        ctx.strokeStyle = rgbaStr(scope.theme.fg, 0.35)
        ctx.lineWidth = 1
        if (ctx.setLineDash) ctx.setLineDash([2, 2])
        ctx.beginPath()
        ctx.moveTo(hx, padT - 2)
        ctx.lineTo(hx, bottomY)
        ctx.stroke()
        ctx.restore()

        if (sPts.length > idx) {
          ctx.beginPath()
          ctx.arc(sPts[idx].x, sPts[idx].y, 3.2, 0, Math.PI * 2)
          ctx.fillStyle = rgbaStr(scope.secondaryColor, 1.0)
          ctx.fill()
        }
        ctx.beginPath()
        ctx.arc(pPts[idx].x, pPts[idx].y, 3.4, 0, Math.PI * 2)
        ctx.fillStyle = rgbaStr(scope.primaryColor, 1.0)
        ctx.fill()
      }
    }
  }

  // Top-left live legend / hover-scrub HUD overlay
  Row {
    visible: scope.showLegend
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.topMargin: Style.space(4)
    anchors.leftMargin: Style.space(7)
    spacing: Style.space(10)

    Row {
      spacing: Style.space(4)
      Rectangle {
        width: Style.space(6)
        height: Style.space(6)
        radius: Math.min(scope.theme.radius, 3)
        color: scope.primaryColor
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        textFormat: Text.PlainText
        text: scope.primaryLabel + " " + Math.round(scope.inspectedPrimary) + "%"
        color: scope.theme.fg
        font.family: scope.theme.fontFamily
        font.pixelSize: Style.font.caption - 1
        font.weight: Font.DemiBold
      }
    }

    Row {
      visible: scope.secondaryVisible
      spacing: Style.space(4)
      Rectangle {
        width: Style.space(6)
        height: Style.space(6)
        radius: Math.min(scope.theme.radius, 3)
        color: scope.secondaryColor
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        textFormat: Text.PlainText
        text: scope.secondaryLabel + " " + Math.round(scope.inspectedSecondary) + "%"
        color: scope.theme.fg
        font.family: scope.theme.fontFamily
        font.pixelSize: Style.font.caption - 1
        font.weight: Font.DemiBold
      }
    }
  }

  // Top-right scale or scrubbed timestamp tag
  Text {
    visible: scope.showLegend && (scope.hovering || scope.showGridLabels)
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.topMargin: Style.space(4)
    anchors.rightMargin: Style.space(7)
    textFormat: Text.PlainText
    text: scope.hovering ? (scope.ageSeconds > 0 ? ("-" + scope.ageSeconds + "s") : "LIVE") : "100%"
    color: scope.hovering ? scope.theme.accent : scope.theme.subtleFg
    font.family: scope.theme.fontFamily
    font.pixelSize: Style.font.caption - 1
    font.weight: scope.hovering ? Font.Bold : Font.Normal
  }

  MouseArea {
    id: scopeMouse
    anchors.fill: parent
    enabled: scope.interactive
    hoverEnabled: scope.interactive
    cursorShape: Qt.CrossCursor
    onPositionChanged: function(mouse) {
      var n = scope.primaryHistory ? scope.primaryHistory.length : 0
      if (n < 2) { scope.hoverIndex = -1; return }
      var padL = 6
      var padR = 7
      var ratio = Math.max(0, Math.min(1, (mouse.x - padL) / Math.max(1, width - padL - padR)))
      scope.hoverIndex = Math.round(ratio * (n - 1))
    }
    onExited: scope.hoverIndex = -1
  }
}
