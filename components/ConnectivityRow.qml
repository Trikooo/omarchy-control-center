import QtQuick
import qs.Commons

Item {
  id: connRow
  required property var theme
  property string iconText: ""
  property url iconSource: ""
  property string title: ""
  property string subtitle: ""
  property bool active: false
  property bool hasChevron: true
  signal iconClicked()
  signal rowClicked()

  Rectangle {
    anchors.fill: parent
    anchors.margins: -Style.space(3)
    radius: Math.min(theme.radius, height / 2)
    color: rowMouse.containsMouse ? theme.cardHoverFill : "transparent"

    Behavior on color { ColorAnimation { duration: Style.duration(110) } }
  }

  IconBadge {
    id: rowBadge
    theme: connRow.theme
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    size: Style.space(32)
    iconText: connRow.iconText
    iconSource: connRow.iconSource
    active: connRow.active
    z: 2
    onClicked: connRow.iconClicked()
  }

  Item {
    anchors.left: rowBadge.right
    anchors.leftMargin: Style.space(10)
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: parent.bottom

    Column {
      anchors.left: parent.left
      anchors.right: chevronLabel.left
      anchors.rightMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      spacing: 0

      Text {
        width: parent.width
        text: connRow.title
        textFormat: Text.PlainText
        color: theme.fg
        font.family: theme.uiFontFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.DemiBold
        elide: Text.ElideRight
      }

      Text {
        width: parent.width
        text: connRow.subtitle
        textFormat: Text.PlainText
        color: connRow.active ? theme.accent : theme.dimFg
        font.family: theme.uiFontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    Text {
      id: chevronLabel
      visible: connRow.hasChevron
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: "󰅂"
      color: rowMouse.containsMouse ? theme.accent : theme.dimFg
      font.family: theme.fontFamily
      font.pixelSize: Style.font.body
      verticalAlignment: Text.AlignVCenter
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: connRow.rowClicked()
    }
  }
}
