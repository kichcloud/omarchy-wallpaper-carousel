import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Wallpaper picker with two rows: the stock backgrounds below and an upward
// branch with wallpapers from a user folder above. Up/Down moves between rows,
// Left/Right moves inside a row, Enter applies the selection.
Item {
  id: root

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  // Injected by the shell's plugin loader.
  property var shell: null
  property var manifest: null

  readonly property string pluginDir: {
    if (manifest && manifest.__sourceDir)
      return String(manifest.__sourceDir)
    var here = String(Qt.resolvedUrl("."))
    if (here.startsWith("file://")) here = here.substring(7)
    if (here.endsWith("/")) here = here.slice(0, -1)
    return decodeURIComponent(here)
  }
  readonly property string home: Quickshell.env("HOME") || ""

  property bool opened: false
  property bool rowsReady: false
  property string branchDir: ""
  property var branchImages: []
  property var mainImages: []
  property int activeRow: 1
  property int branchIndex: 0
  property int mainIndex: 0
  property string selectedPath: ""
  // null: follow the current wallpaper; true/false: caller forced a row.
  property var requestedBranch: null

  property color dimColor: Commons.Color.background
  property color foreground: Commons.Color.imagePicker.text
  property color selectedBorder: Commons.Color.imagePicker.selectedBorder
  property color unselectedBorder: Commons.Color.imagePicker.unselectedBorder

  readonly property var activeImages: activeRow === 0 ? branchImages : mainImages
  readonly property int activeIndex: activeRow === 0 ? branchIndex : mainIndex

  function setActiveRow(row) {
    activeRow = row === 0 ? 0 : 1
  }

  function setActiveIndex(index) {
    var count = activeImages.length
    if (count === 0) return
    var next = ((index % count) + count) % count
    if (activeRow === 0) branchIndex = next
    else mainIndex = next
  }

  function step(direction) {
    setActiveIndex(activeIndex + direction)
  }

  function currentPath() {
    var list = activeImages
    return list.length > activeIndex ? list[activeIndex].filePath : ""
  }

  function applySelected() {
    var path = currentPath()
    if (!path) return
    applyProc.command = ["omarchy-theme-bg-set", path]
    applyProc.running = true
    root.opened = false
  }

  function decodeRows(encoded) {
    if (!encoded) return ""
    try {
      return Qt.atob(encoded)
    } catch (e) {
      return ""
    }
  }

  function parseOutput(text) {
    var lines = String(text || "").split("\n")
    var mainRows = ""
    var branchRows = ""
    var dir = ""

    for (var i = 0; i < lines.length; i++) {
      var splitAt = lines[i].indexOf("\t")
      if (splitAt < 0) continue
      var key = lines[i].slice(0, splitAt)
      var value = lines[i].slice(splitAt + 1)

      if (key === "branchDir") dir = value
      else if (key === "main") mainRows = decodeRows(value)
      else if (key === "branch") branchRows = decodeRows(value)
      else if (key === "selected") selectedPath = value
    }

    branchDir = dir || (home + "/Pictures/Wallpapers")
    mainImages = Model.loadRows(mainRows)
    branchImages = Model.loadRows(branchRows)

    // Land on the current wallpaper and, unless the caller picked a row,
    // open on the row that actually contains it.
    var branchMatch = Model.indexForPath(branchImages, selectedPath)
    var mainMatch = Model.indexForPath(mainImages, selectedPath)
    branchIndex = branchMatch >= 0 ? branchMatch : 0
    mainIndex = mainMatch >= 0 ? mainMatch : 0

    if (requestedBranch === null) {
      activeRow = branchMatch >= 0 && mainMatch < 0 ? 0 : 1
    } else {
      // An explicitly requested but empty row should not strand the user:
      // fall back to the other one only when it actually has wallpapers.
      var forced = requestedBranch === true ? 0 : 1
      var forcedEmpty = forced === 0 ? branchImages.length === 0 : mainImages.length === 0
      var otherEmpty = forced === 0 ? mainImages.length === 0 : branchImages.length === 0
      if (forcedEmpty && !otherEmpty) activeRow = 1 - forced
    }

    rowsReady = true
    Qt.callLater(function() { focusProxy.forceActiveFocus() })
  }

  function reload() {
    rowsReady = false
    loader.running = true
  }

  function open(payload) {
    var args = {}
    if (payload) {
      try { args = JSON.parse(payload) || {} } catch (e) { args = {} }
    }
    // An explicit folder from the caller is forwarded as an environment
    // override for this listing only.
    if (args.branchDir) {
      loader.command = ["bash", "-c",
        "OMARCHY_WALLPAPER_BRANCH_DIR=" + Util.shellQuote(String(args.branchDir)) +
        " bash " + Util.shellQuote(pluginDir + "/bin/list.sh")]
    } else {
      loader.command = ["bash", pluginDir + "/bin/list.sh"]
    }
    if (args.branch === true) {
      requestedBranch = true
      activeRow = 0
    } else if (args.branch === false) {
      requestedBranch = false
      activeRow = 1
    } else {
      requestedBranch = null
    }
    rowsReady = false
    opened = true
    loader.running = true
  }

  function close() {
    opened = false
  }

  onOpenedChanged: {
    if (opened && rowsReady)
      Qt.callLater(function() { focusProxy.forceActiveFocus() })
  }

  Process {
    id: loader
    command: ["bash", root.pluginDir + "/bin/list.sh"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.opened) root.parseOutput(String(text || ""))
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var message = String(text || "").trim()
        if (message) console.warn("wallpaper-carousel:", message)
      }
    }
  }

  Process {
    id: applyProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var message = String(text || "").trim()
        if (message) console.warn("wallpaper-carousel: bg set:", message)
      }
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: root.rowsReady ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-wallpaper-carousel"
    WlrLayershell.layer: WlrLayer.Overlay

    MouseArea {
      anchors.fill: parent
      enabled: root.opened && root.rowsReady
      onClicked: root.close()
    }

    Item {
      id: card
      anchors.fill: parent
      visible: root.opened
      opacity: root.rowsReady ? 1 : 0

      // Both rows are full-size stock carousels. The active one sits in the
      // vertical centre; the other peeks above or below the screen.
      readonly property real stripHeight: 475
      readonly property real gap: 24
      readonly property real centeredY: (parent.height - stripHeight) / 2
      readonly property real branchIdleY: centeredY - stripHeight - gap
      readonly property real mainIdleY: centeredY + stripHeight + gap

      Behavior on opacity { NumberAnimation { duration: 120 } }

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: focusProxy
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            root.close()
            event.accepted = true
          } else if (event.key === Qt.Key_Up) {
            root.setActiveRow(0)
            event.accepted = true
          } else if (event.key === Qt.Key_Down) {
            root.setActiveRow(1)
            event.accepted = true
          } else if (event.key === Qt.Key_Left ||
                     (event.key === Qt.Key_Tab && event.modifiers & Qt.ShiftModifier) ||
                     event.key === Qt.Key_Backtab) {
            root.step(-1)
            event.accepted = true
          } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
            root.step(1)
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.applySelected()
            event.accepted = true
          }
        }

        WheelHandler {
          acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
          onWheel: function(event) {
            if (event.angleDelta.y > 0 || event.pixelDelta.y > 0) root.step(-1)
            else if (event.angleDelta.y < 0 || event.pixelDelta.y < 0) root.step(1)
            event.accepted = true
          }
        }

        Component.onCompleted: forceActiveFocus()
      }

      CarouselStrip {
        id: branchStrip
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.activeRow === 0 ? card.centeredY : card.branchIdleY
        width: parent.width - 80
        height: card.stripHeight
        z: root.activeRow === 0 ? 2 : 1
        images: root.branchImages
        selectedIndex: root.branchIndex
        active: root.activeRow === 0
        mainWidth: 768
        mainHeight: 475
        sideWidth: 108
        sideHeight: 432
        spacing: -30
        skew: 28
        row: 0
        dimColor: root.dimColor
        foreground: root.foreground
        selectedBorder: root.selectedBorder
        unselectedBorder: root.unselectedBorder
        emptyText: strings.t("emptyBranch")
        videoFormat: strings.t("video")

        onCardClicked: function(index, alreadySelected) {
          root.setActiveRow(0)
          if (alreadySelected) root.applySelected()
          else root.branchIndex = index
        }
      }

      CarouselStrip {
        id: mainStrip
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.activeRow === 1 ? card.centeredY : card.mainIdleY
        width: parent.width - 80
        height: card.stripHeight
        z: root.activeRow === 1 ? 2 : 1
        images: root.mainImages
        selectedIndex: root.mainIndex
        active: root.activeRow === 1
        mainWidth: 768
        mainHeight: 475
        sideWidth: 108
        sideHeight: 432
        spacing: -30
        skew: 28
        row: 1
        dimColor: root.dimColor
        foreground: root.foreground
        selectedBorder: root.selectedBorder
        unselectedBorder: root.unselectedBorder
        emptyText: strings.t("emptyStock")
        videoFormat: strings.t("video")

        onCardClicked: function(index, alreadySelected) {
          root.setActiveRow(1)
          if (alreadySelected) root.applySelected()
          else root.mainIndex = index
        }
      }

      Rectangle {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 14
        anchors.horizontalCenter: parent.horizontalCenter
        width: hintText.width + 28
        height: 32
        radius: 16
        color: Qt.alpha(root.dimColor, 0.82)
        z: 5

        Text {
          id: hintText
          anchors.centerIn: parent
          text: strings.t("hint").arg(
                  root.activeRow === 0 ? strings.t("branch") : strings.t("stock"))
          textFormat: Text.PlainText
          color: root.foreground
          opacity: 0.85
          font.pixelSize: 14
        }
      }

      Text {
        anchors.centerIn: parent
        visible: root.rowsReady &&
                 root.branchImages.length === 0 &&
                 root.mainImages.length === 0
        text: strings.t("emptyStock")
        textFormat: Text.PlainText
        color: root.foreground
        font.pixelSize: 22
      }

      Text {
        anchors.centerIn: parent
        visible: !root.rowsReady
        text: strings.t("loading")
        textFormat: Text.PlainText
        color: root.foreground
        font.pixelSize: 22
      }
    }
  }
}
