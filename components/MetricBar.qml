import QtQuick
import QtQuick.Layouts
import qs.Commons

// Compact btop-style telemetry row: fixed-width monospace label, squared
// progress bar, and right-aligned tabular value.
RowLayout {
  id: barRow
  required property var theme
  property string label: ""
  property real percent: 0
  property real secondaryPercent: 0
  property string valueText: ""
  property bool hot: false
  property int labelWidth: Style.space(34)
  property int valueWidth: Style.space(84)

  readonly property real clamped: Math.max(0, Math.min(100, Number(percent) || 0))
  readonly property real clampedSec: Math.max(0, Math.min(100 - clamped, Number(secondaryPercent) || 0))

  width: parent ? parent.width : Style.space(340)
  height: Style.space(18)
  spacing: Style.space(8)

  Text {
    textFormat: Text.PlainText
    text: barRow.label
    color: barRow.hot ? theme.urgent : theme.dimFg
    font.family: theme.fontFamily
    font.pixelSize: Style.font.caption
    font.weight: Font.Bold
    verticalAlignment: Text.AlignVCenter
    Layout.preferredWidth: barRow.labelWidth
    Layout.alignment: Qt.AlignVCenter
  }

  Rectangle {
    Layout.fillWidth: true
    Layout.alignment: Qt.AlignVCenter
    height: Style.space(6)
    radius: Math.min(theme.radius, height / 2)
    color: Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.12)
    clip: true

    Rectangle {
      id: primaryFill
      height: parent.height
      width: barRow.clamped > 0 ? Math.max(Style.space(3), parent.width * (barRow.clamped / 100.0)) : 0
      radius: Math.min(theme.radius, height / 2)
      color: barRow.hot ? theme.urgent : theme.accent

      Behavior on width {
        NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic }
      }
      Behavior on color {
        ColorAnimation { duration: Style.duration(180) }
      }
    }

    Rectangle {
      visible: barRow.clampedSec > 0
      anchors.left: primaryFill.right
      anchors.leftMargin: primaryFill.width > 0 ? 1 : 0
      height: parent.height
      width: Math.max(0, Math.min(parent.width - primaryFill.width - 1, parent.width * (barRow.clampedSec / 100.0)))
      radius: Math.min(theme.radius, height / 2)
      color: Qt.rgba(theme.secondaryAccent.r, theme.secondaryAccent.g, theme.secondaryAccent.b, 0.48)

      Behavior on width {
        NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic }
      }
    }
  }

  Text {
    textFormat: Text.PlainText
    text: barRow.valueText
    color: barRow.hot ? theme.urgent : theme.fg
    font.family: theme.fontFamily
    font.pixelSize: Style.font.caption
    horizontalAlignment: Text.AlignRight
    verticalAlignment: Text.AlignVCenter
    Layout.preferredWidth: barRow.valueWidth
    Layout.alignment: Qt.AlignVCenter
  }
}
