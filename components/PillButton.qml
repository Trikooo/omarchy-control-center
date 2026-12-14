import QtQuick
import qs.Commons

Rectangle {
  id: pill
  required property var theme
  property string text: ""
  property bool active: false
  property real maxWidth: Style.space(220)
  signal clicked()

  TextMetrics {
    id: pillMetrics
    font: pillText.font
    text: pill.text
  }

  height: Style.space(24)
  implicitWidth: Math.min(maxWidth, Math.ceil(Math.max(pillMetrics.width, pillMetrics.advanceWidth)) + Style.space(18))
  width: implicitWidth
  radius: Math.min(theme.radius, height / 2)
  color: active
    ? theme.badgeOnFill
    : (pillMouse.containsMouse ? theme.cardHoverFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.06))
  border.width: active ? 0 : 1
  border.color: pillMouse.containsMouse && !active ? theme.cardHoverBorder : theme.cardBorder

  Behavior on color { ColorAnimation { duration: Style.duration(110) } }

  Text {
    id: pillText
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(7)
    anchors.rightMargin: Style.space(7)
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    text: pill.text
    color: pill.active ? theme.badgeOnText : theme.fg
    font.family: theme.uiFontFamily
    font.pixelSize: Style.font.caption
    font.weight: pill.active ? Font.DemiBold : Font.Medium
    elide: Text.ElideMiddle
  }

  MouseArea {
    id: pillMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: pill.clicked()
  }
}
