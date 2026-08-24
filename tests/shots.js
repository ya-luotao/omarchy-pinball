// Shot chart. Rolls a ball down each inlane onto the flipper and sweeps the
// moment of the flip, then records what that shot reached. A table can be
// perfectly fair and still be no fun if the ramp a mission asks for cannot be
// hit on purpose from either flipper -- and a play-tester that never aims can
// never tell you that.
const { load, buildWorld } = require("./harness")
const Physics = load("Physics.js")
const TableSpec = load("Table.js")

const TARGETS = ["rampRightDone", "orbit", "skill", "blackhole",
                 "wormhole", "mtarget", "node", "hyperspace", "gravitywell",
                 "kicker", "bumper"]

function shot(side, delay) {
  const { T, W } = buildWorld(TableSpec, Physics)
  // The wormhole only swallows while a mission, multiball or a DATA set has it
  // lit. This chart asks whether a shot can be reached at all, so light it
  // here: left dark, an unlit sensor reads as "cannot be hit" when the truth
  // is only that it was switched off.
  for (const s of T.sensors) if (s.tag === "wormhole") s.active = true
  const f = T.flippers[side === "left" ? "left" : "right"]
  // Drop the ball into the inlane on that side, the way the lane feeds it.
  const b = Physics.makeBall(side === "left" ? 72 : 452, 620, T.ballRadius)
  b.vx = side === "left" ? 90 : -90
  b.launched = true
  W.balls = [b]
  const fl = W.flippers[side === "left" ? 0 : 1]
  const hit = new Set()
  let t = 0, flipped = -1
  while (t < 3.2 && b.mode !== "gone") {
    t += 1 / 240
    // Flip once, `delay` seconds after the ball first comes within reach.
    if (flipped < 0) {
      const near = side === "left" ? (b.x < 215 && b.y > 690) : (b.x > 262 && b.y > 690)
      if (near) flipped = t + delay
    }
    fl.pressed = flipped > 0 && t >= flipped && t < flipped + 0.12
    Physics.stepWorld(W, 1 / 240)
    for (const ev of W.events) if (TARGETS.includes(ev.tag)) hit.add(ev.tag)
    W.events.length = 0
  }
  return hit
}

for (const side of ["left", "right"]) {
  const reach = {}
  let made = 0, tries = 0
  for (let d = 0; d <= 0.35; d += 0.008) {
    tries++
    const hit = shot(side, d)
    if (hit.size) made++
    for (const k of hit) reach[k] = (reach[k] || 0) + 1
  }
  const pct = k => Math.round(100 * (reach[k] || 0) / tries)
  console.log(`\n${side === "left" ? "左" : "右"}翻板 — ${tries} 种起板时机, ${made} 次打出有效球`)
  for (const k of TARGETS) {
    const bar = "█".repeat(Math.round(pct(k) / 4))
    console.log(`  ${k.padEnd(14)} ${String(pct(k)).padStart(3)}% ${bar}${reach[k] ? "" : "   <-- 打不到"}`)
  }
}
