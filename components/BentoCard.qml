import QtQuick
import qs.Commons

Rectangle {
  id: card
  required property var theme
  property bool active: false
  property bool clickable: false
  property real padding: 0
  default property alias content: innerHolder.data
  signal clicked()

  radius: Math.min(theme.radius, Math.min(width, height) / 2)
  color: active
    ? theme.cardActiveFill
    : (cardHover.hovered && clickable ? theme.cardHoverFill : theme.cardFill)
  border.width: 1
  border.color: active || (cardHover.hovered && clickable) ? theme.cardHoverBorder : theme.cardBorder

  Behavior on color { ColorAnimation { duration: Style.duration(130) } }
  Behavior on border.color { ColorAnimation { duration: Style.duration(130) } }

  // Subtle top highlight
  Rectangle {
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.topMargin: 1
    anchors.leftMargin: Math.max(1, parent.radius * 0.65)
    anchors.rightMargin: Math.max(1, parent.radius * 0.65)
    height: 1
    color: Qt.rgba(1, 1, 1, 0.05)
  }

  HoverHandler { id: cardHover }

  MouseArea {
    anchors.fill: parent
    enabled: card.clickable
    cursorShape: card.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: card.clicked()
  }

  Item {
    id: innerHolder
    anchors.fill: parent
    anchors.margins: card.padding
  }
}
