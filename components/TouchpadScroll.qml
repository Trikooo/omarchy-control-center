import QtQuick
import qs.Commons

// Boosts touchpad scrolling to match browser speed on Hyprland's low
// touchpad scroll_factor while leaving mouse wheel scrolling untouched.
WheelHandler {
  id: root

  required property Flickable flickable
  property real factor: (Style.touchpadScrollFactor > 0 ? Style.touchpadScrollFactor : 3.0) * 1.35
  property real fallbackStep: Style.spacing.popupRowHeight

  acceptedDevices: PointerDevice.TouchPad
  enabled: root.flickable ? root.flickable.interactive : true
  target: null

  onWheel: function(event) {
    if (!root.flickable || root.flickable.contentHeight <= root.flickable.height) {
      event.accepted = false
      return
    }
    var delta = event.pixelDelta.y !== 0
      ? event.pixelDelta.y * root.factor
      : (event.angleDelta.y / 120) * root.fallbackStep * root.factor
    if (delta === 0) {
      event.accepted = false
      return
    }
    var bottom = root.flickable.originY + Math.max(0, root.flickable.contentHeight - root.flickable.height)
    root.flickable.contentY = Math.max(root.flickable.originY, Math.min(bottom, root.flickable.contentY - delta))
    event.accepted = true
  }
}
