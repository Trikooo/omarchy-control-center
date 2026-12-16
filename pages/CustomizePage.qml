import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Ui
import qs.Commons
import "../components"

Flickable {
  id: page
  required property var root
  required property var theme

  property string draggingKey: ""
  property var dragOrder: []
  property real dragStartMouseY: 0
  property real dragStartRowY: 0
  property real dragCurrentRowY: 0
  readonly property var effectiveOrder: draggingKey !== "" && dragOrder.length > 0 ? dragOrder : root.layoutOrder

  function sectionMeta(key) {
    if (key === "bento") return { icon: "󰀂", title: root.tr("custom.secBento"), sub: root.tr("custom.secBentoSub") }
    if (key === "system") return { icon: "󰍛", title: root.tr("custom.secSystem"), sub: root.tr("custom.secSystemSub") }
    if (key === "display") return { icon: "󰃟", title: root.tr("custom.secDisplay"), sub: root.tr("custom.secDisplaySub") }
    if (key === "sound") return { icon: "󰕾", title: root.tr("custom.secSound"), sub: root.tr("custom.secSoundSub") }
    if (key === "media") return { icon: "󰎈", title: root.tr("custom.secMedia"), sub: root.tr("custom.secMediaSub") }
    return { icon: "󰀻", title: root.tr("custom.secActions"), sub: root.tr("custom.secActionsSub") }
  }

  width: parent ? parent.width : Style.space(356)
  implicitHeight: Math.min(col.implicitHeight, Style.space(560))
  contentWidth: width
  contentHeight: col.implicitHeight
  clip: true
  interactive: draggingKey === ""
  boundsBehavior: Flickable.StopAtBounds
  ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
  TouchpadScroll { flickable: page }

  // Reusable compact toggle chip component for individual tiles
  component TileChip: Rectangle {
    id: chip
    required property string label
    required property string iconText
    required property bool checked
    signal toggled()

    height: Style.space(30)
    radius: Math.min(page.theme.radius, Style.space(4))
    color: checked
      ? page.theme.badgeOnFill
      : (chipMouse.containsMouse ? page.theme.cardHoverFill : Qt.rgba(page.theme.fg.r, page.theme.fg.g, page.theme.fg.b, 0.05))
    border.width: checked ? 0 : 1
    border.color: chipMouse.containsMouse && !checked ? page.theme.cardHoverBorder : page.theme.cardBorder

    Behavior on color { ColorAnimation { duration: Style.duration(110) } }

    Row {
      anchors.centerIn: parent
      spacing: Style.space(4)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: chip.iconText
        color: chip.checked ? page.theme.badgeOnText : page.theme.dimFg
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.caption
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: chip.label
        color: chip.checked ? page.theme.badgeOnText : page.theme.dimFg
        font.family: page.theme.uiFontFamily
        font.pixelSize: Style.font.caption
        font.weight: chip.checked ? Font.DemiBold : Font.Normal
      }
    }

    MouseArea {
      id: chipMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: chip.toggled()
    }
  }

  // Reusable behavior switch row
  component PrefSwitchRow: RowLayout {
    id: prefRow
    required property string title
    required property string subtitle
    required property bool checked
    signal toggled()

    width: parent ? parent.width : Style.space(336)
    spacing: Style.space(8)

    Column {
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignVCenter
      spacing: 1

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: prefRow.title
        color: page.theme.fg
        font.family: page.theme.uiFontFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.Medium
        elide: Text.ElideRight
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: prefRow.subtitle
        color: page.theme.dimFg
        font.family: page.theme.uiFontFamily
        font.pixelSize: Style.font.caption - 1
        elide: Text.ElideRight
      }
    }

    ToggleSwitch {
      checked: prefRow.checked
      foreground: page.theme.fg
      Layout.alignment: Qt.AlignVCenter
      onToggled: prefRow.toggled()
    }
  }

  Column {
    id: col
    width: parent.width
    spacing: Style.space(8)

    // --- 1. Main Widgets & Order (Drag-to-Reorder + Arrows + Show/Hide) ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: orderCardCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: orderCardCol
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: root.tr("custom.widgetsOrder")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.tr("custom.widgetsHint")
          color: theme.subtleFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption - 1
          elide: Text.ElideRight
        }

        Item {
          id: orderList
          width: parent.width
          readonly property int rowHeight: Style.space(42)
          readonly property int rowSpacing: Style.space(5)
          readonly property int rowStep: rowHeight + rowSpacing
          implicitHeight: Math.max(0, root.defaultSectionOrder.length * rowStep - rowSpacing)
          height: implicitHeight

          // Fixed immutable model so delegates are never destroyed mid-drag.
          Repeater {
            model: root.defaultSectionOrder
            delegate: Rectangle {
              id: secRow
              required property string modelData
              required property int index
              readonly property var meta: page.sectionMeta(modelData)
              readonly property bool enabledVal: root.isSectionEnabled(modelData)
              readonly property bool isDragging: page.draggingKey === modelData
              readonly property bool isGrabbed: dragMouse.pressed || isDragging
              readonly property int slotIndex: {
                var idx = page.effectiveOrder.indexOf(modelData)
                return idx >= 0 ? idx : index
              }

              width: orderList.width
              height: orderList.rowHeight
              z: isGrabbed ? 100 : 1
              y: isDragging ? page.dragCurrentRowY : slotIndex * orderList.rowStep
              scale: isGrabbed ? 1.02 : 1.0
              radius: Math.min(theme.radius, Style.space(4))
              color: isGrabbed
                ? Qt.tint(theme.bg, theme.cardActiveFill)
                : (dragMouse.containsMouse ? theme.cardHoverFill : Qt.rgba(theme.fg.r, theme.fg.g, theme.fg.b, 0.04))
              border.width: 1
              border.color: isGrabbed ? theme.accent : (dragMouse.containsMouse ? theme.cardHoverBorder : theme.cardBorder)
              opacity: enabledVal || isGrabbed ? 1.0 : 0.62

              Behavior on y {
                enabled: !secRow.isDragging
                NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
              }
              Behavior on scale {
                NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
              }
              Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.space(6)
                anchors.rightMargin: Style.space(8)
                spacing: Style.space(6)

                // Full-width draggable grab region (grip handle + icon + title/subtitle)
                Item {
                  Layout.fillWidth: true
                  Layout.fillHeight: true

                  RowLayout {
                    anchors.fill: parent
                    spacing: Style.space(6)

                    // Lucide grip-vertical 6-dot handle (24x24 geometry)
                    Item {
                      width: Style.space(18)
                      height: parent.height
                      Layout.alignment: Qt.AlignVCenter

                      Item {
                        id: gripIcon
                        anchors.centerIn: parent
                        width: Style.space(16)
                        height: Style.space(16)
                        readonly property int dotSize: Math.max(2, Math.round(width * 4 / 24))
                        readonly property color dotColor: (dragMouse.containsMouse || dragMouse.pressed || secRow.isDragging)
                          ? theme.fg
                          : theme.subtleFg

                        Repeater {
                          model: [
                            { cx: 9, cy: 5 },  { cx: 15, cy: 5 },
                            { cx: 9, cy: 12 }, { cx: 15, cy: 12 },
                            { cx: 9, cy: 19 }, { cx: 15, cy: 19 }
                          ]
                          delegate: Rectangle {
                            required property var modelData
                            width: gripIcon.dotSize
                            height: gripIcon.dotSize
                            radius: width / 2
                            x: Math.round(gripIcon.width * modelData.cx / 24 - width / 2)
                            y: Math.round(gripIcon.height * modelData.cy / 24 - height / 2)
                            color: gripIcon.dotColor
                          }
                        }
                      }
                    }

                    IconBadge {
                      theme: page.theme
                      size: Style.space(26)
                      iconText: secRow.meta.icon
                      active: secRow.enabledVal
                      interactive: false
                      Layout.alignment: Qt.AlignVCenter
                    }

                    Column {
                      Layout.fillWidth: true
                      Layout.alignment: Qt.AlignVCenter
                      spacing: 1

                      Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: secRow.meta.title
                        color: theme.fg
                        font.family: theme.uiFontFamily
                        font.pixelSize: Style.font.bodySmall
                        font.weight: Font.Medium
                        maximumLineCount: 1
                        elide: Text.ElideRight
                      }

                      Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: secRow.meta.sub
                        color: theme.dimFg
                        font.family: theme.uiFontFamily
                        font.pixelSize: Style.font.caption - 2
                        maximumLineCount: 1
                        elide: Text.ElideRight
                      }
                    }
                  }

                  HoverHandler {
                    cursorShape: secRow.isGrabbed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                  }

                  MouseArea {
                    id: dragMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: secRow.isGrabbed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                    property bool dragActive: false
                    property real pressMouseY: 0
                    property real pressRowY: 0

                    function orderChanged(a, b) {
                      if (!a || !b || a.length !== b.length) return true
                      for (var i = 0; i < a.length; i++) {
                        if (a[i] !== b[i]) return true
                      }
                      return false
                    }

                    onPressed: function(mouse) {
                      if (mouse.button !== Qt.LeftButton) return
                      dragActive = false
                      var startIdx = root.layoutOrder.indexOf(secRow.modelData)
                      pressRowY = Math.max(0, startIdx) * orderList.rowStep
                      pressMouseY = mapToItem(orderList, mouse.x, mouse.y).y
                    }
                    onPositionChanged: function(mouse) {
                      if (!pressed) return
                      var curMouseY = mapToItem(orderList, mouse.x, mouse.y).y
                      var dy = curMouseY - pressMouseY
                      if (!dragActive) {
                        if (Math.abs(dy) < 3) return
                        dragActive = true
                        page.dragOrder = root.layoutOrder.slice()
                        page.dragStartRowY = pressRowY
                        page.dragStartMouseY = pressMouseY
                        page.dragCurrentRowY = pressRowY
                        page.draggingKey = secRow.modelData
                      }
                      if (page.draggingKey !== secRow.modelData) return
                      var maxY = Math.max(0, (page.dragOrder.length - 1) * orderList.rowStep)
                      var nextY = Math.max(0, Math.min(maxY, page.dragStartRowY + (curMouseY - page.dragStartMouseY)))
                      page.dragCurrentRowY = nextY
                      var curIdx = page.dragOrder.indexOf(secRow.modelData)
                      var targetIdx = Math.max(0, Math.min(page.dragOrder.length - 1, Math.round(nextY / orderList.rowStep)))
                      if (curIdx >= 0 && targetIdx !== curIdx) {
                        var arr = page.dragOrder.slice()
                        var moved = arr.splice(curIdx, 1)[0]
                        arr.splice(targetIdx, 0, moved)
                        page.dragOrder = arr
                      }
                    }
                    onReleased: function(mouse) {
                      if (!dragActive) return
                      dragActive = false
                      if (page.draggingKey !== secRow.modelData) return
                      var committed = page.dragOrder.slice()
                      if (orderChanged(committed, root.layoutOrder)) {
                        root.setSectionOrder(committed)
                      }
                      page.draggingKey = ""
                      page.dragOrder = []
                    }
                    onCanceled: {
                      dragActive = false
                      if (page.draggingKey !== secRow.modelData) return
                      page.draggingKey = ""
                      page.dragOrder = []
                    }
                  }
                }

                // Up / Down reorder buttons
                Row {
                  spacing: Style.space(2)
                  Layout.alignment: Qt.AlignVCenter

                  Rectangle {
                    width: Style.space(22)
                    height: Style.space(22)
                    radius: Math.min(theme.radius, Style.space(3))
                    color: upMouse.containsMouse && secRow.slotIndex > 0 ? theme.cardHoverFill : "transparent"
                    opacity: secRow.slotIndex > 0 ? 1.0 : 0.25

                    Text {
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "󰅃"
                      color: upMouse.containsMouse && secRow.slotIndex > 0 ? theme.fg : theme.dimFg
                      font.family: theme.fontFamily
                      font.pixelSize: Style.font.bodySmall
                    }

                    MouseArea {
                      id: upMouse
                      anchors.fill: parent
                      enabled: secRow.slotIndex > 0 && page.draggingKey === ""
                      hoverEnabled: true
                      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                      onClicked: root.moveSection(secRow.slotIndex, secRow.slotIndex - 1)
                    }
                  }

                  Rectangle {
                    width: Style.space(22)
                    height: Style.space(22)
                    radius: Math.min(theme.radius, Style.space(3))
                    color: downMouse.containsMouse && secRow.slotIndex < page.effectiveOrder.length - 1 ? theme.cardHoverFill : "transparent"
                    opacity: secRow.slotIndex < page.effectiveOrder.length - 1 ? 1.0 : 0.25

                    Text {
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "󰅀"
                      color: downMouse.containsMouse && secRow.slotIndex < page.effectiveOrder.length - 1 ? theme.fg : theme.dimFg
                      font.family: theme.fontFamily
                      font.pixelSize: Style.font.bodySmall
                    }

                    MouseArea {
                      id: downMouse
                      anchors.fill: parent
                      enabled: secRow.slotIndex < page.effectiveOrder.length - 1 && page.draggingKey === ""
                      hoverEnabled: true
                      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                      onClicked: root.moveSection(secRow.slotIndex, secRow.slotIndex + 1)
                    }
                  }
                }

                ToggleSwitch {
                  checked: secRow.enabledVal
                  foreground: theme.fg
                  Layout.alignment: Qt.AlignVCenter
                  onToggled: root.setSectionVisible(secRow.modelData, !secRow.enabledVal)
                }
              }
            }
          }
        }
      }
    }

    // --- 2. Fine-Grained Tiles & Modules ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: tilesCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: tilesCol
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: root.tr("custom.tiles")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
        }

        // Connectivity tiles
        Column {
          width: parent.width
          spacing: Style.space(4)

          Text {
            textFormat: Text.PlainText
            text: root.tr("custom.connectivity")
            color: theme.subtleFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption - 1
          }

          Row {
            width: parent.width
            spacing: Style.space(5)
            readonly property real w3: Math.floor((width - spacing * 2) / 3)

            TileChip {
              width: parent.w3
              iconText: "󰤨"
              label: "Wi-Fi"
              checked: root.tileVisible("wifi")
              onToggled: root.setTileVisible("wifi", !root.tileVisible("wifi"))
            }
            TileChip {
              width: parent.w3
              iconText: "󰂯"
              label: "Bluetooth"
              checked: root.tileVisible("bluetooth")
              onToggled: root.setTileVisible("bluetooth", !root.tileVisible("bluetooth"))
            }
            TileChip {
              width: parent.w3
              iconText: "󰀂"
              label: root.tr("ls.title")
              checked: root.tileVisible("localsend")
              onToggled: root.setTileVisible("localsend", !root.tileVisible("localsend"))
            }
          }
        }

        // Focus & Modes tiles
        Column {
          width: parent.width
          spacing: Style.space(4)

          Text {
            textFormat: Text.PlainText
            text: root.tr("custom.focusModes")
            color: theme.subtleFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption - 1
          }

          Row {
            width: parent.width
            spacing: Style.space(5)
            readonly property real w3: Math.floor((width - spacing * 2) / 3)

            TileChip {
              width: parent.w3
              iconText: "󰂛"
              label: "DND"
              checked: root.tileVisible("dnd")
              onToggled: root.setTileVisible("dnd", !root.tileVisible("dnd"))
            }
            TileChip {
              width: parent.w3
              iconText: "󰔎"
              label: root.tr("nightlight.title")
              checked: root.tileVisible("nightlight")
              onToggled: root.setTileVisible("nightlight", !root.tileVisible("nightlight"))
            }
            TileChip {
              width: parent.w3
              iconText: "󰅶"
              label: root.tr("stayAwake.title")
              checked: root.tileVisible("stayawake")
              onToggled: root.setTileVisible("stayawake", !root.tileVisible("stayawake"))
            }
          }
        }

        // Quick Actions tiles
        Column {
          width: parent.width
          spacing: Style.space(4)

          Text {
            textFormat: Text.PlainText
            text: root.tr("custom.quickActions")
            color: theme.subtleFg
            font.family: theme.uiFontFamily
            font.pixelSize: Style.font.caption - 1
          }

          Row {
            width: parent.width
            spacing: Style.space(5)
            readonly property real w4: Math.floor((width - spacing * 3) / 4)

            TileChip {
              width: parent.w4
              iconText: "󰄀"
              label: "Shot"
              checked: root.tileVisible("screenshot")
              onToggled: root.setTileVisible("screenshot", !root.tileVisible("screenshot"))
            }
            TileChip {
              width: parent.w4
              iconText: "󰕧"
              label: root.tr("action.record")
              checked: root.tileVisible("record")
              onToggled: root.setTileVisible("record", !root.tileVisible("record"))
            }
            TileChip {
              width: parent.w4
              iconText: "󰸌"
              label: root.tr("action.style")
              checked: root.tileVisible("style")
              onToggled: root.setTileVisible("style", !root.tileVisible("style"))
            }
            TileChip {
              width: parent.w4
              iconText: "󰌾"
              label: root.tr("action.lock")
              checked: root.tileVisible("lock")
              onToggled: root.setTileVisible("lock", !root.tileVisible("lock"))
            }
          }
        }
      }
    }

    // --- 3. Behavior & Controls ---
    BentoCard {
      theme: page.theme
      width: parent.width
      implicitHeight: prefCol.implicitHeight + Style.space(20)
      padding: Style.space(10)

      Column {
        id: prefCol
        width: parent.width
        spacing: Style.space(9)

        Text {
          textFormat: Text.PlainText
          text: root.tr("custom.behavior")
          color: theme.dimFg
          font.family: theme.uiFontFamily
          font.pixelSize: Style.font.caption
          font.weight: Font.Bold
          font.letterSpacing: 0.8
        }

        PrefSwitchRow {
          title: root.tr("custom.keyNav")
          subtitle: root.tr("custom.keyNavSub")
          checked: root.keyboardShortcutsEnabled
          onToggled: root.setLayoutPref("keyboardShortcuts", !root.keyboardShortcutsEnabled)
        }
      }
    }
  }
}
