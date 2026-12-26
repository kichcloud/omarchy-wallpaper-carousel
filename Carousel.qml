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

  // Injected by the shell's plugin loader.
  property var manifest: null
  property var shell: null

  readonly property string pluginDir: {
    if (manifest && manifest.__sourceDir)
      return String(manifest.__sourceDir)
    var here = String(Qt.resolvedUrl("."))
    if (here.startsWith("file://")) here = here.substring(7)
    if (here.endsWith("/")) here = here.slice(0, -1)
    return decodeURIComponent(here)
  }
  property bool opened: false
  property bool rowsReady: false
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
    applyProc.command = ["/usr/bin/omarchy-theme-bg-set", path]
    applyProc.running = true
    root.dismiss()
  }

  function pluginId() {
    return (root.manifest && root.manifest.id) || "io.github.kichcloud.wallpaper-carousel"
  }

  // close() is the host lifecycle hook (shell.hide calls it). dismiss() is for
  // closures that start here; it also clears the shell's open state so a later
  // toggle opens the picker instead of hiding an already-closed one.
  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide(root.pluginId())
  }

  // The plugin is keepLoaded, so mounting it while enabled is enough to wire
  // the Background action into the menu. There is no separate installer: this
  // runs on shell start and after `omarchy plugin add --enable`.
  function installMenuHook() {
    if (!root.pluginDir) return
    Util.execArgv(["/usr/bin/python3", root.pluginDir + "/bin/menu_hook.py", "install"])
    Util.execArgv(["/usr/bin/bash", "-lc", "omarchy-shell -q omarchy.menu refresh"])
  }

  // The private copy under ~/.local/state survives until here, after the
  // plugin folder itself has gone away during `omarchy plugin remove`.
  function removeMenuHook() {
    Util.execArgv(["/usr/bin/bash", "-lc",
      'python3 "$HOME/.local/state/omarchy/wallpaper-carousel/menu_hook.py" uninstall 2>/dev/null; '
      + 'rm -rf -- "$HOME/.local/state/omarchy/wallpaper-carousel"; '
      + 'omarchy-shell -q omarchy.menu refresh'])
  }

  Component.onCompleted: Qt.callLater(root.installMenuHook)
  Component.onDestruction: root.removeMenuHook()

  function parseOutput(text) {
    var raw = String(text || "")
    // Defense in depth: the producer already caps its output, but a collector
    // must never be trusted to parse an arbitrarily large payload either.
    if (raw.length > 5242880) raw = ""
    var data = {}
    try {
      data = JSON.parse(raw) || {}
    } catch (e) {
      data = {}
    }

    mainImages = Model.loadRows(String(data.main || ""))
    branchImages = Model.loadRows(String(data.branch || ""))
    selectedPath = String(data.selected || "").slice(0, 4096)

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

  function open(payload) {
    var args = {}
    var raw = String(payload || "")
    if (raw.length > 8192) raw = ""
    if (raw) {
      try { args = JSON.parse(raw) || {} } catch (e) { args = {} }
    }
    // An explicit folder from the caller goes straight through argv: no shell
    // interpolation, no quoting to get wrong. The interpreter is absolute so
    // PATH cannot choose which code the shell runs.
    var branchDir = args.branchDir ? String(args.branchDir).slice(0, 4096) : ""
    loader.command = branchDir
      ? ["/usr/bin/bash", pluginDir + "/bin/list.sh", branchDir]
      : ["/usr/bin/bash", pluginDir + "/bin/list.sh"]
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
    command: ["/usr/bin/bash", root.pluginDir + "/bin/list.sh"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var output = String(text || "")
        if (output.length > 5242880) output = ""
        if (root.opened) root.parseOutput(output)
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var message = String(text || "").trim().slice(0, 4096)
        if (message) console.warn("wallpaper-carousel:", message)
      }
    }
  }

  Process {
    id: applyProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var message = String(text || "").trim().slice(0, 4096)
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
      onClicked: root.dismiss()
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
      // Same formula as the stock picker (ImagePicker.qml:66): render only
      // what fits on this display, plus one prefetch slice per side.
      readonly property int previewRadius: Math.max(1, Math.min(16,
        Math.ceil((panel.width - 768) / (2 * (108 - 30))) + 1))

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
      }

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: focusProxy
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            root.dismiss()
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

      // Row 0 is the branch, row 1 is the stock carousel. A ListModel role is
      // injected before bindings are evaluated (unlike `index` in this Qt
      // build), and the delegates still read their mutable state from root.
      ListModel {
        id: stripRows
        ListElement { row: 0 }
        ListElement { row: 1 }
      }

      Repeater {
        model: stripRows

        CarouselStrip {
          required property int row

          anchors.horizontalCenter: parent.horizontalCenter
          y: row === root.activeRow ? card.centeredY
                                    : (row === 0 ? card.branchIdleY : card.mainIdleY)
          width: parent.width - 80
          height: card.stripHeight
          z: row === root.activeRow ? 2 : 1
          images: row === 0 ? root.branchImages : root.mainImages
          selectedIndex: row === 0 ? root.branchIndex : root.mainIndex
          active: row === root.activeRow
          dimColor: root.dimColor
          foreground: root.foreground
          selectedBorder: root.selectedBorder
          unselectedBorder: root.unselectedBorder
          emptyText: row === 0 ? strings.t("emptyBranch") : strings.t("emptyStock")
          videoFormat: strings.t("video")
          previewRadius: card.previewRadius

          onCardClicked: function(index, alreadySelected) {
            root.setActiveRow(row)
            if (alreadySelected) root.applySelected()
            else if (row === 0) root.branchIndex = index
            else root.mainIndex = index
          }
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
