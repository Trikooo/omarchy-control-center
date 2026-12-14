import QtQuick
import qs.Commons

Item {
  id: sec
  required property var theme
  property string text: ""
  property bool accentColor: false
  property string actionText: ""
  property bool actionVisible: false
  property bool actionActive: false
  signal actionClicked()

  width: parent ? parent.width : Style.space(340)
  height: Style.space(24)

  Text {
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: sec.text
    color: sec.accentColor ? theme.accent : theme.dimFg
    font.family: theme.uiFontFamily
    font.pixelSize: Style.font.caption
    font.weight: Font.Bold
    font.letterSpacing: 0.8
    verticalAlignment: Text.AlignVCenter
  }

  PillButton {
    visible: sec.actionVisible && sec.actionText !== ""
    theme: sec.theme
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    text: sec.actionText
    active: sec.actionActive
    onClicked: sec.actionClicked()
  }
}
