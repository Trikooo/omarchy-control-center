import QtQuick
import QtQuick.Layouts
import qs.Commons

// Unified segmented control row used for Power Profiles, DNS, Monitors,
// Resolution, Refresh Rate, Scale, Rotation, and Text Size.
Row {
  id: seg
  required property var theme
  // Array of strings OR objects { label, value, icon, sublabel }
  property var items: []
  property int currentIndex: -1
  property string currentValue: ""
  property int itemHeight: Style.space(30)
  property bool monospace: false
  signal selected(int index, var value, var item)

  width: parent ? parent.width : Style.space(340)
  spacing: Style.space(6)
  readonly property int count: items ? items.length : 0
  readonly property real pillW: count > 0 ? Math.floor((width - spacing * (count - 1)) / count) : width

  Repeater {
    model: seg.items
    delegate: Rectangle {
      required property var modelData
      required property int index
      readonly property bool isObj: modelData !== null && typeof modelData === "object"
      readonly property string itemVal: isObj ? String(modelData.value !== undefined ? modelData.value : modelData.label) : String(modelData)
      readonly property string itemLbl: isObj ? String(modelData.label !== undefined ? modelData.label : itemVal) : String(modelData)
      readonly property string itemIcon: isObj && modelData.icon ? String(modelData.icon) : ""
      readonly property bool isCurrent: seg.currentIndex >= 0
        ? (index === seg.currentIndex)
        : (seg.currentValue !== "" && itemVal.toLowerCase() === seg.currentValue.toLowerCase())

      width: seg.pillW
      height: seg.itemHeight
      radius: Math.min(theme.radius, height / 2)
      color: isCurrent
        ? theme.badgeOnFill
        : (segMouse.containsMouse ? theme.cardHoverFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.06))
      border.width: isCurrent ? 0 : 1
      border.color: segMouse.containsMouse && !isCurrent ? theme.cardHoverBorder : theme.cardBorder

      Behavior on color { ColorAnimation { duration: Style.duration(110) } }

      RowLayout {
        anchors.centerIn: parent
        width: Math.min(implicitWidth, parent.width - Style.space(8))
        spacing: Style.space(5)

        Text {
          visible: itemIcon !== ""
          textFormat: Text.PlainText
          text: itemIcon
          color: isCurrent ? theme.badgeOnText : theme.fg
          font.family: theme.fontFamily
          font.pixelSize: Style.font.bodySmall
          verticalAlignment: Text.AlignVCenter
          Layout.alignment: Qt.AlignVCenter
        }

        Text {
          textFormat: Text.PlainText
          text: itemLbl
          color: isCurrent ? theme.badgeOnText : theme.fg
          font.family: seg.monospace ? theme.fontFamily : theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: isCurrent ? Font.DemiBold : Font.Medium
          verticalAlignment: Text.AlignVCenter
          elide: Text.ElideRight
          Layout.alignment: Qt.AlignVCenter
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignHCenter
        }
      }

      MouseArea {
        id: segMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: seg.selected(index, itemVal, modelData)
      }
    }
  }
}
