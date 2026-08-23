// Bounds and plain-text sanitising for everything that reaches this plugin
// from outside it. A pinball table is not a network service, but it still has
// two inputs it does not author:
//
//   * the stats file — ~/.local/state/omarchy/pinball/stats.json. Any local
//     process can grow or garble it, and both surfaces that read it (the bar
//     widget and a keepLoaded overlay) live for the whole session.
//   * summon payloads — `omarchy-shell shell summon` carries JSON from any
//     local process, so `balls`, `sound`, `restart` and `fontFamily` all
//     arrive attacker-shaped.
//
// QML loads this with `import "Safe.js" as Safe`; Node loads it with
// require() for the tests under tests/.

var LIMITS = {
  label: 120,           // an external string shown to a human
  fontFamily: 96,       // a font family name out of a summon payload
  payload: 8 * 1024,    // a summon payload
  document: 64 * 1024   // the stats file this plugin parses
}

// Values that stay data — a font family handed to Qt, a date string put back
// in the file: drop the unprintables and bound the length, keep the shape.
function bounded(text, max) {
  var value = String(text === undefined || text === null ? "" : text)
  value = value.replace(/[\u0000-\u001F\u007F]/g, "")
  var limit = typeof max === "number" ? max : LIMITS.label
  return value.length > limit ? value.substring(0, limit) : value
}

// Values that land in a text sink this plugin does not own — a notification
// body (mako and dunst render Pango markup), or a shared component's Text
// (Qt's default textFormat is AutoText, which reads HTML-ish markup and can
// load resources from it). Strip what markup needs, collapse whitespace, and
// ellipsise rather than cut without a mark.
function plainLabel(text, max) {
  var value = String(text === undefined || text === null ? "" : text)
  value = value.replace(/[\u0000-\u001F\u007F]/g, " ")
  value = value.replace(/[<>&]/g, "")
  value = value.replace(/\s+/g, " ").trim()
  var limit = typeof max === "number" ? max : LIMITS.label
  return value.length > limit ? value.substring(0, limit - 1) + "…" : value
}

// A document this plugin parses (the stats file, a summon payload) is refused
// whole above the cap. Eight scores and three counters are small by
// construction; a multi-megabyte one is either broken or hostile, and an empty
// parse falls back to defaults, which is what a broken file should do anyway.
function capDocument(raw, max) {
  var value = String(raw === undefined || raw === null ? "" : raw)
  var limit = typeof max === "number" ? max : LIMITS.document
  return value.length > limit ? "" : value
}

// QML's FileView hands the whole file to the shell before any cap in this file
// could apply, so a local process that grows the stats file would grow the
// long-lived shell with it. Reads therefore go through a helper that cannot
// produce more than the cap: `head -c` bounds what the process writes, so the
// collector on the QML side can never hold more either. One byte over the cap
// is requested on purpose — that is what lets capDocument() tell an
// at-the-limit file from an oversized one and refuse the latter.
function readCommand(path, max) {
  var limit = (typeof max === "number" ? max : LIMITS.document) + 1
  return ["head", "-c", String(limit), "--", String(path === undefined || path === null ? "" : path)]
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    LIMITS: LIMITS,
    bounded: bounded,
    plainLabel: plainLabel,
    capDocument: capDocument,
    readCommand: readCommand
  }
}
