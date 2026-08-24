// Neon.js — the palette, shared by the canvas painter and the QML items so
// the table and the HUD stay the same machine. Named for the project, tuned
// for the original: the colours below are sampled off the Space Cadet
// playfield, not off a synthwave poster.

var bg      = "#04060d"
var floor0  = "#080e1c"
var floor1  = "#050810"
var grid    = "#0f2740"

// Signal colours, kept for lamps and flashes but pulled back from full
// saturation -- the original reserves pure colour for lit lamps only.
var cyan    = "#58c4dc"
var magenta = "#c85aa8"
var violet  = "#7a5fd0"
var lime    = "#9fc83c"
var amber   = "#e8a832"
var ice     = "#d8ecf4"
var red     = "#e03828"
var steel   = "#8fa8bd"

// The classic table's colours: deep blue felt, yellow rubber and bumper
// caps, a red plunger, warm LED gold on the backglass.
var gold      = "#ffd23e"
var fieldHi   = "#2a3c80"
var fieldMid  = "#1c2756"
var fieldLo   = "#171a3e"
var steelBlue = "#7fa8d8"
var deepRed   = "#c22a18"

// The painted-metal vocabulary of the original's furniture: a dark navy
// body, a lighter top edge where the light catches it, and the red trim
// stripe the lower half of the table wears.
var wallBody  = "#101c46"
var wallHi    = "#6a86c0"
var trimRed   = "#b8281c"
var metal     = "#c3cfdd"
var metalDark = "#5c6c80"
var vein      = "#4e6cb8"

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
  case "rubber": return trimRed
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
