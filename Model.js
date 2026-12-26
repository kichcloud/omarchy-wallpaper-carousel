// Row parsing and carousel windowing for the wallpaper carousel.
// Rows are the same TSV shape omarchy-menu-images --print-rows emits:
// <image path>\t<thumbnail path>, one image per line.

function nameForPath(path) {
  return String(path || "").split("/").pop().replace(/\.[^/.]+$/, "")
}

function labelForPath(path) {
  return nameForPath(path).replace(/[-_]+/g, " ").replace(/\b\w/g, function(match) {
    return match.toUpperCase()
  })
}

// Bounds live at ingestion: a malformed or hostile listing must not turn into
// an unbounded Repeater model or a huge rich-text sink in the shell.
// Matches list.sh's per-row ceiling so a large but valid folder is not
// silently truncated here.
var MAX_IMAGES = 4096
var MAX_STRING = 4096

function loadRows(rows) {
  var images = []
  // A null-prototype map cannot be poisoned by file names such as __proto__.
  var seen = Object.create(null)
  var lines = String(rows || "").split("\n")

  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    if (!line || line.length > MAX_STRING) continue
    if (line.indexOf("\r") >= 0 || line.indexOf("\u001b") >= 0) continue
    var columns = line.split("\t")
    var path = columns[0]
    var thumb = columns[1] || path
    if (!path || path.charAt(0) !== "/" || thumb.charAt(0) !== "/") continue

    // Like the stock picker: a custom theme dir shadows a stock dir with the
    // same file name, so show one card, not two identical ones.
    var fileName = path.split("/").pop()
    if (seen[fileName]) continue
    seen[fileName] = true

    images.push({
      filePath: path,
      label: labelForPath(path).slice(0, 200),
      thumbnailPath: thumb,
      isVideo: /\.(mp4|m4v|mov|webm|mkv|avi)$/i.test(path),
      duration: (columns[2] || "").slice(0, 32)
    })
    if (images.length >= MAX_IMAGES) break
  }

  return images
}

// -1 means "not in this row"; callers decide which row to activate from that.
function indexForPath(images, path) {
  var values = Array.isArray(images) ? images : []
  if (!path) return -1
  for (var i = 0; i < values.length; i++) {
    if (values[i].filePath === path) return i
  }
  return -1
}

// Only render the cards near the selection, plus one prefetch on each side.
function windowAround(images, index, radius) {
  var values = Array.isArray(images) ? images : []
  if (values.length === 0) return []

  var center = Math.max(0, Math.min(values.length - 1, Number(index) || 0))
  var safeRadius = Math.max(0, Math.min(32, Number(radius) || 0))
  var out = []
  var from = Math.max(0, center - safeRadius)
  var to = Math.min(values.length, center + safeRadius + 1)

  for (var i = from; i < to; i++) {
    out.push({ imageIndex: i, relativeIndex: i - center })
  }
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    labelForPath: labelForPath,
    loadRows: loadRows,
    indexForPath: indexForPath,
    windowAround: windowAround
  }
}
