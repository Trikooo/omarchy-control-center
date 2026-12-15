import QtQuick
import QtQuick.Effects
import qs.Ui
import qs.Commons

Rectangle {
  id: badge
  required property var theme
  property int size: Style.space(32)
  property string iconText: ""
  property url iconSource: ""
  property bool active: false
  property bool urgent: false
  property bool interactive: true
  property bool ghost: false
  readonly property bool hasSvg: String(iconSource) !== ""
  signal clicked()

  width: size
  height: size
  radius: Math.min(theme.radius, size / 2)
  color: urgent
    ? Qt.rgba(theme.urgent.r, theme.urgent.g, theme.urgent.b, 0.22)
    : (active
      ? theme.badgeOnFill
      : (badgeMouse.containsMouse && interactive
        ? Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, ghost ? 0.12 : 0.18)
        : (ghost ? "transparent" : theme.badgeOffFill)))

  Behavior on color { ColorAnimation { duration: Style.duration(120) } }

  OpticalGlyph {
    visible: !badge.hasSvg && badge.iconText !== ""
    anchors.fill: parent
    text: badge.iconText
    fontFamily: theme.fontFamily
    fontSize: Math.round(badge.size * 0.50)
    paintedSize: Math.round(badge.size * 0.52)
    color: badge.urgent
      ? theme.urgent
      : (badge.active
        ? theme.badgeOnText
        : (badge.ghost ? (badgeMouse.containsMouse ? theme.fg : theme.dimFg) : theme.badgeOffText))
  }

  Item {
    visible: badge.hasSvg
    anchors.centerIn: parent
    width: Math.round(badge.size * 0.56)
    height: width

    Image {
      id: badgeSvgImg
      anchors.fill: parent
      source: badge.iconSource
      sourceSize: Qt.size(Math.max(32, width * 2), Math.max(32, height * 2))
      smooth: true
      visible: false
      layer.enabled: badge.hasSvg
    }

    Rectangle {
      anchors.fill: parent
      color: badge.active ? theme.badgeOnText : theme.badgeOffText
      layer.enabled: badge.hasSvg
      layer.effect: MultiEffect {
        maskEnabled: true
        maskSource: badgeSvgImg
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
      }
    }
  }

  MouseArea {
    id: badgeMouse
    anchors.fill: parent
    enabled: badge.interactive
    hoverEnabled: badge.interactive
    cursorShape: badge.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: badge.clicked()
  }
}
