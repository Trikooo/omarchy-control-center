import QtQuick
import qs.Commons

// Unified selectable device/option row used across Wi-Fi, Bluetooth, Output Devices, and Microphones.
BentoCard {
  id: devRow
  property string iconText: ""
  property string title: ""
  property string subtitle: ""
  property string statusText: ""
  property bool showCheck: false
  clickable: true
  padding: Style.space(10)
  height: subtitle !== "" ? Style.space(48) : Style.space(40)

  Item {
    anchors.fill: parent

    Text {
      id: iconLbl
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: devRow.iconText
      color: devRow.active ? devRow.theme.accent : devRow.theme.fg
      font.family: devRow.theme.fontFamily
      font.pixelSize: Style.font.title
      verticalAlignment: Text.AlignVCenter
    }

    Column {
      anchors.left: iconLbl.right
      anchors.leftMargin: Style.space(10)
      anchors.right: rightSlot.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: 1

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: devRow.title
        color: devRow.theme.fg
        font.family: devRow.theme.uiFontFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: devRow.active ? Font.DemiBold : Font.Normal
        elide: Text.ElideRight
      }

      Text {
        visible: devRow.subtitle !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: devRow.subtitle
        color: devRow.theme.dimFg
        font.family: devRow.theme.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    Item {
      id: rightSlot
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      implicitWidth: devRow.showCheck ? checkLbl.implicitWidth : statusLbl.implicitWidth
      implicitHeight: Style.space(18)

      Text {
        id: checkLbl
        visible: devRow.showCheck
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: devRow.active ? "󰄬" : ""
        color: devRow.theme.accent
        font.family: devRow.theme.fontFamily
        font.pixelSize: Style.font.body
      }

      Text {
        id: statusLbl
        visible: !devRow.showCheck && devRow.statusText !== ""
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: devRow.statusText
        color: devRow.active ? devRow.theme.accent : devRow.theme.dimFg
        font.family: devRow.theme.uiFontFamily
        font.pixelSize: Style.font.caption
        font.weight: devRow.active ? Font.DemiBold : Font.Normal
      }
    }
  }
}
