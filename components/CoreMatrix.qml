import QtQuick
import qs.Commons

// Per-core LED equalizer spectrum matrix (inspired by btop + Teenage Engineering).
// Renders all logical CPU threads in a single GPU-accelerated FBO Canvas with
// hover inspection and thermal/load color ramp.
Rectangle {
  id: matrix
  required property var theme
  property var cores: []
  property int updateVersion: 0
  property int hoveredCore: -1
  readonly property int coreCount: cores ? cores.length : 0

  width: parent ? parent.width : Style.space(340)
  height: Style.space(62)
  radius: Math.min(theme.radius, Style.space(6))
  color: Qt.rgba(0, 0, 0, 0.26)
  border.width: 1
  border.color: hoveredCore >= 0 ? theme.cardHoverBorder : theme.cardBorder
  clip: true

  Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }

  onUpdateVersionChanged: if (visible) eqCanvas.requestPaint()
  onVisibleChanged: if (visible) eqCanvas.requestPaint()
  onWidthChanged: if (visible) eqCanvas.requestPaint()
  onHoveredCoreChanged: if (visible) eqCanvas.requestPaint()

  Canvas {
    id: eqCanvas
    anchors.fill: parent
    renderTarget: Canvas.FramebufferObject
    renderStrategy: Canvas.Cooperative

    function rgbaStr(c, a) {
      return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")"
    }

    onPaint: {
      var ctx = getContext("2d")
      var w = width
      var h = height
      ctx.clearRect(0, 0, w, h)
      var arr = matrix.cores || []
      var n = arr.length
      if (n <= 0 || w <= 12 || h <= 12) return

      var padX = 8
      var padT = 8
      var padB = 14
      var segs = 8
      var colGap = n > 12 ? 3 : 4
      var segGap = 2
      var availW = w - padX * 2
      var availH = h - padT - padB
      var colW = Math.max(3, (availW - colGap * (n - 1)) / n)
      var segH = Math.max(2, (availH - segGap * (segs - 1)) / segs)

      var accent = matrix.theme.accent
      var sec = matrix.theme.secondaryAccent
      var urgent = matrix.theme.urgent
      var fg = matrix.theme.fg

      for (var i = 0; i < n; i++) {
        var val = Math.max(0, Math.min(100, Number(arr[i]) || 0))
        var lit = Math.round((val / 100.0) * segs)
        if (val >= 4 && lit === 0) lit = 1
        var x = padX + i * (colW + colGap)
        var isHov = (i === matrix.hoveredCore)

        // Subtle highlight rail behind hovered core
        if (isHov) {
          ctx.fillStyle = rgbaStr(accent, 0.12)
          ctx.fillRect(x - 1.5, padT - 2, colW + 3, availH + 4)
        }

        for (var s = 0; s < segs; s++) {
          var y = padT + (segs - 1 - s) * (segH + segGap)
          if (s < lit) {
            if (s >= segs - 1) ctx.fillStyle = rgbaStr(urgent, isHov ? 1.0 : 0.94)
            else if (s >= segs - 3) ctx.fillStyle = rgbaStr(sec, isHov ? 1.0 : 0.92)
            else ctx.fillStyle = rgbaStr(accent, isHov ? 1.0 : (0.55 + 0.08 * s))
          } else {
            ctx.fillStyle = rgbaStr(fg, isHov ? 0.14 : 0.07)
          }
          ctx.fillRect(x, y, colW, segH)
        }

        // Bottom core tick mark
        ctx.fillStyle = isHov ? rgbaStr(accent, 0.95) : rgbaStr(fg, (i % 4 === 0) ? 0.34 : 0.14)
        ctx.fillRect(x + colW * 0.25, h - 8, colW * 0.5, 1.5)
      }
    }
  }

  // Subtle hovered core badge in top-right
  Rectangle {
    visible: matrix.hoveredCore >= 0 && matrix.hoveredCore < matrix.coreCount
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.margins: Style.space(5)
    height: Style.space(18)
    width: coreBadgeText.implicitWidth + Style.space(10)
    radius: Math.min(matrix.theme.radius, Style.space(3))
    color: Qt.rgba(matrix.theme.bg.r, matrix.theme.bg.g, matrix.theme.bg.b, 0.90)
    border.width: 1
    border.color: matrix.theme.cardHoverBorder

    Text {
      id: coreBadgeText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: matrix.hoveredCore >= 0 && matrix.hoveredCore < matrix.coreCount
        ? ("C" + matrix.hoveredCore + " · " + Math.round(Number(matrix.cores[matrix.hoveredCore] || 0)) + "%")
        : ""
      color: matrix.theme.fg
      font.family: matrix.theme.fontFamily
      font.pixelSize: Style.font.caption - 1
      font.weight: Font.Bold
    }
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    onPositionChanged: function(mouse) {
      var n = matrix.coreCount
      if (n <= 0) { matrix.hoveredCore = -1; return }
      var padX = 8
      var ratio = (mouse.x - padX) / Math.max(1, width - padX * 2)
      var idx = Math.floor(ratio * n)
      matrix.hoveredCore = (idx >= 0 && idx < n) ? idx : -1
    }
    onExited: matrix.hoveredCore = -1
  }
}
