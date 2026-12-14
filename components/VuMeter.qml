import QtQuick
import QtQuick.Layouts
import qs.Commons

// Studio segmented LED VU meter with peak-hold decay, traffic-light zones,
// and clip latch. Renders in a single GPU-accelerated FBO Canvas.
RowLayout {
  id: meter
  required property var theme
  property real level: 0.0        // 0..1 normalized RMS/peak
  property real peak: 0.0         // 0..1 instantaneous peak
  property real db: -90.0
  property bool muted: false
  property bool clipping: false

  property real smoothLevel: 0.0
  property real heldPeak: 0.0
  property int peakHoldTicks: 0
  property int clipHoldTicks: 0

  function pushSample(rmsVal, peakVal, dbVal, isClip) {
    var r = Math.max(0, Math.min(1, Number(rmsVal) || 0))
    var p = Math.max(0, Math.min(1, Number(peakVal) || 0))
    level = r
    peak = p
    db = Number(dbVal)
    // Fast attack, smooth release
    var combined = Math.max(r, p * 0.85)
    smoothLevel = combined > smoothLevel ? combined : (smoothLevel * 0.72 + combined * 0.28)
    if (p >= heldPeak) {
      heldPeak = p
      peakHoldTicks = 18
    } else if (peakHoldTicks > 0) {
      peakHoldTicks--
    } else {
      heldPeak = Math.max(0, heldPeak - 0.035)
    }
    if (isClip) {
      clipping = true
      clipHoldTicks = 25
    } else if (clipHoldTicks > 0) {
      clipHoldTicks--
    } else {
      clipping = false
    }
    if (visible) vuCanvas.requestPaint()
  }

  onMutedChanged: {
    if (muted) {
      smoothLevel = 0
      heldPeak = 0
      clipping = false
    }
    if (visible) vuCanvas.requestPaint()
  }
  onVisibleChanged: if (visible) vuCanvas.requestPaint()
  onWidthChanged: if (visible) vuCanvas.requestPaint()

  width: parent ? parent.width : Style.space(320)
  height: Style.space(16)
  spacing: Style.space(8)

  Canvas {
    id: vuCanvas
    Layout.fillWidth: true
    Layout.alignment: Qt.AlignVCenter
    height: Style.space(8)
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
      if (w <= 10 || h <= 2) return

      var segs = 28
      var gap = 2
      var segW = Math.max(2, (w - gap * (segs - 1)) / segs)
      var lit = meter.muted ? 0 : Math.round(meter.smoothLevel * segs)
      var peakIdx = meter.muted ? -1 : Math.min(segs - 1, Math.round(meter.heldPeak * segs) - 1)

      var accent = meter.theme.accent
      var sec = meter.theme.secondaryAccent
      var urgent = meter.theme.urgent
      var fg = meter.theme.fg

      for (var i = 0; i < segs; i++) {
        var x = i * (segW + gap)
        var isLit = i < lit
        var isPeak = (i === peakIdx && peakIdx >= 0)
        if (isLit || isPeak) {
          var a = isPeak ? 1.0 : 0.92
          if (i >= segs - 4) ctx.fillStyle = rgbaStr(urgent, a)
          else if (i >= segs - 9) ctx.fillStyle = rgbaStr(sec, a)
          else ctx.fillStyle = rgbaStr(accent, a)
        } else {
          ctx.fillStyle = rgbaStr(fg, 0.09)
        }
        ctx.fillRect(x, 0, segW, h)
      }
    }
  }

  Text {
    textFormat: Text.PlainText
    text: meter.muted ? "MUTED"
      : (meter.clipping ? "CLIP"
      : (meter.db > -60 ? (Math.round(meter.db) + " dB") : "— dB"))
    color: meter.clipping ? meter.theme.urgent : (meter.muted ? meter.theme.subtleFg : meter.theme.dimFg)
    font.family: meter.theme.fontFamily
    font.pixelSize: Style.font.caption - 1
    font.weight: meter.clipping ? Font.Bold : Font.Normal
    horizontalAlignment: Text.AlignRight
    verticalAlignment: Text.AlignVCenter
    Layout.preferredWidth: Style.space(44)
    Layout.alignment: Qt.AlignVCenter
  }
}
