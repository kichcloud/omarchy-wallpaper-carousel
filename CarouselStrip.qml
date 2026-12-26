import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs.Commons
import "Model.js" as Model

// One full-size carousel row. The branch and the stock row are identical;
// only their vertical position changes when the active row switches.
Item {
  id: strip

  required property var images
  required property int selectedIndex
  required property bool active
  // Stock picker geometry; both rows always use the same values.
  property real mainWidth: 768
  property real mainHeight: 475
  property real sideWidth: 108
  property real sideHeight: 432
  property int spacing: -30
  property int skew: 28
  required property color dimColor
  required property color foreground
  required property color selectedBorder
  required property color unselectedBorder
  required property string emptyText
  required property string videoFormat
  property int previewRadius: 4

  signal cardClicked(int index, bool alreadySelected)

  // Row changes are a single keystroke repeated often: snap between rows
  // rather than animating the switch.

  Item {
    id: track
    anchors.fill: parent

    readonly property real itemStep: strip.sideWidth + strip.spacing
    readonly property real centerX: (width - strip.mainWidth) / 2

    Text {
      anchors.centerIn: parent
      visible: strip.images.length === 0
      text: strip.emptyText
      textFormat: Text.PlainText
      color: strip.foreground
      opacity: 0.8
      font.pixelSize: 16
    }

    Repeater {
      model: Model.windowAround(strip.images, strip.selectedIndex, strip.previewRadius)

      delegate: Item {
        id: item

        required property int imageIndex
        required property int relativeIndex

        readonly property var imageData: strip.images[imageIndex]
        readonly property string thumbPath: imageData && imageData.thumbnailPath
                                            ? imageData.thumbnailPath
                                            : (imageData ? imageData.filePath : "")
        readonly property string label: imageData ? imageData.label : ""
        readonly property bool isVideo: imageData ? imageData.isVideo === true : false
        readonly property string duration: imageData ? imageData.duration : ""
        readonly property bool selected: imageIndex === strip.selectedIndex

        readonly property real readingX: selected
          ? track.centerX
          : (relativeIndex < 0
             ? track.centerX + relativeIndex * track.itemStep
             : track.centerX + strip.mainWidth + strip.spacing + (relativeIndex - 1) * track.itemStep)

        x: readingX
        width: selected ? strip.mainWidth : strip.sideWidth
        height: selected ? strip.mainHeight : strip.sideHeight
        y: selected ? 0 : (strip.mainHeight - strip.sideHeight) / 2
        z: selected ? 100 : 50 - Math.min(Math.abs(relativeIndex), 20)
        opacity: strip.active ? (selected ? 1 : 0.9) : (selected ? 0.72 : 0.38)

        Behavior on x {
          NumberAnimation { duration: Style.duration(170); easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
          NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
        }

        readonly property real skAbs: Math.abs(strip.skew)
        readonly property real topLeft: strip.skew >= 0 ? skAbs : 0
        readonly property real topRight: strip.skew >= 0 ? width : width - skAbs
        readonly property real bottomRight: strip.skew >= 0 ? width - skAbs : width
        readonly property real bottomLeft: strip.skew >= 0 ? 0 : skAbs

        Item {
          id: maskShape
          anchors.fill: parent
          visible: false
          layer.enabled: true

          Shape {
            anchors.fill: parent
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
              fillColor: "white"
              strokeColor: "transparent"
              startX: item.topLeft; startY: 0
              PathLine { x: item.topRight; y: 0 }
              PathLine { x: item.bottomRight; y: item.height }
              PathLine { x: item.bottomLeft; y: item.height }
              PathLine { x: item.topLeft; y: 0 }
            }
          }
        }

        Item {
          anchors.fill: parent
          layer.enabled: true
          layer.smooth: true
          layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: maskShape
            maskThresholdMin: 0.3
            maskSpreadAtMin: 0.3
          }

          Rectangle { anchors.fill: parent; color: strip.dimColor }

          Image {
            anchors.fill: parent
            source: item.thumbPath ? "file://" + encodeURI(item.thumbPath) : ""
            // Decode at the expanded card's size, as the stock picker does,
            // instead of holding a full 5K original in memory for every slice.
            sourceSize.width: Math.ceil(strip.mainWidth * Screen.devicePixelRatio)
            sourceSize.height: Math.ceil(strip.mainHeight * Screen.devicePixelRatio)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            smooth: true
            opacity: status === Image.Ready ? 1 : 0
          }

          Rectangle {
            anchors.fill: parent
            color: Qt.alpha(strip.dimColor, item.selected ? (strip.active ? 0 : 0.16) : 0.5)
          }
        }

        Shape {
          anchors.fill: parent
          antialiasing: true
          preferredRendererType: Shape.CurveRenderer

          ShapePath {
            fillColor: "transparent"
            strokeColor: item.selected && strip.active ? strip.selectedBorder : strip.unselectedBorder
            strokeWidth: item.selected ? 3 : 1
            startX: item.topLeft; startY: 0
            PathLine { x: item.topRight; y: 0 }
            PathLine { x: item.bottomRight; y: item.height }
            PathLine { x: item.bottomLeft; y: item.height }
            PathLine { x: item.topLeft; y: 0 }
          }
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: strip.cardClicked(item.imageIndex, item.selected)
        }

        Text {
          visible: item.isVideo
          anchors.top: parent.top
          anchors.topMargin: 10 + strip.skew
          anchors.right: parent.right
          anchors.rightMargin: 18 + strip.skew
          text: strip.videoFormat.arg(item.duration)
          textFormat: Text.PlainText
          color: strip.foreground
          style: Text.Outline
          styleColor: Qt.alpha(strip.dimColor, 0.85)
          font.pixelSize: item.selected ? 16 : 12
          font.weight: Font.DemiBold
        }

        Text {
          visible: item.selected && strip.active && item.label !== ""
          anchors.bottom: parent.bottom
          anchors.bottomMargin: 10
          anchors.horizontalCenter: parent.horizontalCenter
          width: parent.width - 40
          text: item.label
          textFormat: Text.PlainText
          color: strip.foreground
          style: Text.Outline
          styleColor: Qt.alpha(strip.dimColor, 0.8)
          font.pixelSize: 18
          font.weight: Font.DemiBold
          horizontalAlignment: Text.AlignHCenter
          elide: Text.ElideRight
        }
      }
    }
  }
}
