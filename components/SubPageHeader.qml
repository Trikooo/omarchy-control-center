import QtQuick
import QtQuick.Layouts
import qs.Ui
import qs.Commons

// Unified sub-page navigation header with optically centered Back icon + label,
// centered title, and optional right-side ToggleSwitch.
Item {
  id: nav
  required property var theme
  property string title: ""
  property string backLabel: "Back"
  // Atomic { key: "wifi"|"bluetooth"|"localsend", checked: bool } or null.
  // Rebuilds ToggleSwitch only when `key` changes so opening a sub-page never
  // plays a false slide animation from another page's state.
  property var toggleState: null
  readonly property bool showToggle: toggleState !== null
  readonly property string _toggleKey: toggleState ? String(toggleState.key || "") : ""
  property string actionText: ""
  property bool actionActive: false
  signal backClicked()
  signal toggled()
  signal actionClicked()

  width: parent ? parent.width : Style.space(340)
  height: Style.space(32)

  Rectangle {
    id: backBtn
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    height: Style.space(28)
    width: backRow.implicitWidth + Style.space(14)
    radius: Math.min(theme.radius, height / 2)
    color: backMouse.containsMouse ? theme.cardHoverFill : theme.cardFill
    border.width: 1
    border.color: backMouse.containsMouse ? theme.cardHoverBorder : theme.cardBorder

    Behavior on color { ColorAnimation { duration: Style.duration(110) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(110) } }

    RowLayout {
      id: backRow
      anchors.centerIn: parent
      spacing: Style.space(3)

      Text {
        textFormat: Text.PlainText
        text: "󰅁"
        color: theme.fg
        font.family: theme.fontFamily
        font.pixelSize: Style.font.body
        verticalAlignment: Text.AlignVCenter
        Layout.alignment: Qt.AlignVCenter
      }

      Text {
        textFormat: Text.PlainText
        text: nav.backLabel
        color: theme.fg
        font.family: theme.uiFontFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.Medium
        verticalAlignment: Text.AlignVCenter
        Layout.alignment: Qt.AlignVCenter
      }
    }

    MouseArea {
      id: backMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: nav.backClicked()
    }
  }

  Text {
    anchors.centerIn: parent
    width: Math.max(0, nav.width - Math.max(backBtn.width, navActionBtn.visible ? navActionBtn.width : Style.space(48)) * 2 - Style.space(16))
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    text: nav.title
    color: theme.fg
    font.family: theme.uiFontFamily
    font.pixelSize: Style.font.subtitle
    font.weight: Font.DemiBold
    elide: Text.ElideRight
  }

  // Recreate the switch per page so switching into Wi-Fi/Bluetooth/LocalSend
  // renders its real initial state without animating from the previous page's state.
  Loader {
    id: toggleLoader
    active: nav.showToggle
    visible: active
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    sourceComponent: Component {
      ToggleSwitch {
        checked: !!(nav.toggleState && nav.toggleState.checked)
        foreground: nav.theme.fg
        onToggled: nav.toggled()
      }
    }
  }

  on_ToggleKeyChanged: {
    if (nav.showToggle && toggleLoader.active) {
      toggleLoader.active = false
      toggleLoader.active = Qt.binding(function() { return nav.showToggle })
    }
  }

  PillButton {
    id: navActionBtn
    visible: !nav.showToggle && nav.actionText !== ""
    theme: nav.theme
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    text: nav.actionText
    active: nav.actionActive
    onClicked: nav.actionClicked()
  }
}
