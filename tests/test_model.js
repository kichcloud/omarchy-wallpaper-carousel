// Tests for Model.js: row parsing, dedup, video flags and carousel windowing.
// Run with: node tests/test_model.js

const assert = require("node:assert/strict");
const Model = require("../Model.js");

const rows = [
  "/stock/foo.png\t/thumb/1.jpg",
  "/user/foo.png\t/thumb/2.jpg", // same basename: custom dir shadows stock
  "/user/clip.mp4\t/thumb/3.jpg\t1:32",
  "/user/bar.png\t/thumb/4.jpg",
].join("\n");

const images = Model.loadRows(rows);
assert.equal(images.length, 3, "dedup must be by file name, like the stock picker");
assert.equal(images[0].filePath, "/stock/foo.png");
assert.equal(images[1].filePath, "/user/clip.mp4");
assert.equal(images[1].isVideo, true);
assert.equal(images[1].duration, "1:32");
assert.equal(images[2].label, "Bar");

assert.equal(Model.indexForPath(images, "/user/bar.png"), 2);
assert.equal(Model.indexForPath(images, "/missing.png"), -1, "missing path must be -1");
assert.equal(Model.indexForPath(images, ""), -1);

assert.deepEqual(
  Model.windowAround(images, 1, 1).map((item) => item.imageIndex),
  [0, 1, 2],
);
assert.deepEqual(
  Model.windowAround(images, 0, 2).map((item) => item.relativeIndex),
  [0, 1, 2],
);
assert.deepEqual(Model.windowAround([], 0, 2), []);

console.log("test_model.js: ok");
