// Neon.js — the palette, shared by the canvas painter and the QML items so
// the table and the HUD stay the same machine.

var bg      = "#04060d"
var floor0  = "#080e1c"
var floor1  = "#050810"
var grid    = "#0f2740"
var cyan    = "#22e6ff"
var magenta = "#ff2fd0"
var violet  = "#8b5cf6"
var lime    = "#a6ff3d"
var amber   = "#ffb638"
var ice     = "#dff6ff"
var red     = "#ff3b5c"
var steel   = "#8fa8bd"

// The classic table's colours: deep blue felt, yellow rubber and bumper
// caps, a red plunger, warm LED gold on the backglass.
var gold      = "#ffd23e"
var fieldHi   = "#142a52"
var fieldMid  = "#0b1a38"
var fieldLo   = "#040a18"
var steelBlue = "#7fb2e5"
var deepRed   = "#e8452c"

function rgba(hex, a) {
  var h = hex.replace("#", "")
  var r = parseInt(h.substring(0, 2), 16)
  var g = parseInt(h.substring(2, 4), 16)
  var b = parseInt(h.substring(4, 6), 16)
  return "rgba(" + r + "," + g + "," + b + "," + a + ")"
}

// Colour per collider kind, so the painter never has to special-case shapes.
function kindColor(kind) {
  switch (kind) {
  case "rubber": return gold
  case "bumper": return gold
  case "target": return amber
  case "node": return lime
  case "guide": return steelBlue
  case "gate": return steel
  case "plunger": return deepRed
  case "post": return steelBlue
  default: return steelBlue
  }
}
