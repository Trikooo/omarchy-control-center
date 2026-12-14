import QtQuick
import QtQuick.Layouts
import qs.Commons

// Full-width clickable card header row (e.g., DISPLAY, SOUND) — clicking anywhere
// along the header drills into the sub-page instead of hunting for a tiny pill.
Rectangle {
  id: hdr
  required property var theme
  property string title: ""
  property string summary: ""
  property bool clickable: true
  signal clicked()

  width: parent ? parent.width : Style.space(300)
  height: Style.space(26)
  radius: Math.min(theme.radius, height / 2)
  color: clickable && hdrMouse.containsMouse ? theme.cardHoverFill : "transparent"

  Behavior on color { ColorAnimation { duration: Style.duration(110) } }

  RowLayout {
    anchors.fill: parent
    anchors.leftMargin: Style.space(4)
    anchors.rightMargin: Style.space(4)
    spacing: Style.space(8)

    Text {
      textFormat: Text.PlainText
      text: hdr.title
      color: hdrMouse.containsMouse && hdr.clickable ? theme.fg : theme.dimFg
      font.family: theme.uiFontFamily
      font.pixelSize: Style.font.caption
      font.weight: Font.Bold
      font.letterSpacing: 0.8
      verticalAlignment: Text.AlignVCenter
      Layout.alignment: Qt.AlignVCenter
    }

    Item { Layout.fillWidth: true }

    Text {
      visible: hdr.summary !== ""
      textFormat: Text.PlainText
      text: hdr.summary
      color: hdrMouse.containsMouse && hdr.clickable ? theme.fg : theme.dimFg
      font.family: theme.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideMiddle
      verticalAlignment: Text.AlignVCenter
      Layout.alignment: Qt.AlignVCenter
      Layout.maximumWidth: hdr.width * 0.65
    }

    Text {
      visible: hdr.clickable
      textFormat: Text.PlainText
      text: "󰅂"
      color: hdrMouse.containsMouse ? theme.accent : theme.dimFg
      font.family: theme.fontFamily
      font.pixelSize: Style.font.body
      verticalAlignment: Text.AlignVCenter
      Layout.alignment: Qt.AlignVCenter
    }
  }

  MouseArea {
    id: hdrMouse
    anchors.fill: parent
    enabled: hdr.clickable
    hoverEnabled: hdr.clickable
    cursorShape: hdr.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: hdr.clicked()
  }
}
