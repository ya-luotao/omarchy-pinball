// Headless play-tester. Fires a hundred balls at the table with the flippers
// flapping semi-randomly and reports what the ball actually managed to reach,
// plus anything that should never happen: escapes, NaNs, permanent sticks.
const { load, buildWorld, serve } = require("./harness")

const Physics = load("Physics.js")
const TableSpec = load("Table.js")
const Game = load("Game.js")

const BALLS = Number(process.argv[2] || 100)
const SECONDS = Number(process.argv[3] || 45)

const tally = {}
let escapes = 0, nans = 0, sticks = 0, drains = 0, launchFails = 0
let maxSpeed = 0, longest = 0
let rand = 12345
function rnd() { rand = (rand * 1103515245 + 12345) & 0x7fffffff; return rand / 0x7fffffff }

for (let n = 0; n < BALLS; n++) {
  const { T, W } = buildWorld(TableSpec, Physics)
  const game = Game.newGame({ balls: 1 })
  Game.beginBall(game)
  const ball = serve(T, Physics, W)

  // Let it settle on the plunger, then fire with a random charge.
  for (let i = 0; i < 30; i++) Physics.stepWorld(W, 1 / 60)
  const charge = rnd()
  ball.vy = -(1500 + 2900 * charge)
  ball.launched = true
  Game.launched(game, charge)
  game.state = "play"

  let t = 0
  let alive = true
  let leftPhase = rnd() * 2, rightPhase = rnd() * 2
  while (t < SECONDS && alive) {
    const dt = 1 / 60
    t += dt
    // Flail: hold each flipper for bursts, the way a beginner plays.
    W.flippers[0].pressed = Math.sin((t + leftPhase) * 4.3) > 0.55
    W.flippers[1].pressed = Math.sin((t + rightPhase) * 3.7) > 0.55
    Physics.stepWorld(W, dt)
    for (const ev of W.events) {
      tally[ev.tag] = (tally[ev.tag] || 0) + 1
      if (ev.tag === "unstick") sticks++
      if (ev.tag === "drain") drains++
      Game.handleEvent(game, ev)
      // Requests would be served by the overlay; the bank reset matters here.
      for (const r of game.requests.splice(0)) {
        if (r.type === "multiball") {
          for (let m = 0; m < Math.min(2, r.count - 1) && W.balls.length < 3; m++) {
            const spot = T.multiballSpawns[m % T.multiballSpawns.length]
            const nb = Physics.makeBall(spot[0], spot[1], T.ballRadius)
            nb.vy = -600
            W.balls.push(nb)
          }
          game.multiballActive = true
        }
        if (r.type === "wormholeOn") for (const s of T.sensors) if (s.tag === "wormhole") s.active = true
        if (r.type === "wormholeOff") for (const s of T.sensors) if (s.tag === "wormhole") s.active = false
      }
    }
    W.events.length = 0
    Game.tick(game, dt)

    for (const b of W.balls) {
      if (b.mode === "gone") continue
      if (!isFinite(b.x) || !isFinite(b.y) || !isFinite(b.vx) || !isFinite(b.vy)) { nans++; b.mode = "gone" }
      if (b.x < -2 || b.x > T.width + 2 || b.y < -2) escapes++
      const sp = Math.hypot(b.vx, b.vy)
      if (sp > maxSpeed) maxSpeed = sp
    }
    if (Physics.activeBalls(W) === 0) alive = false
  }
  if (t > longest) longest = t
  // A ball still in the lane when the clock runs out is only a fault if the
  // auto-plunger failed to send it back out; a ball that is merely passing
  // through on its way to being fired is not stuck. Measured separately, the
  // longest a ball ever waits there is well under the plunger's own delay.
  if (ball.mode !== "gone" && ball.x > T.laneX && ball.y > 700
      && t >= SECONDS && Math.hypot(ball.vx, ball.vy) < 150) launchFails++
}

const keys = Object.keys(tally).sort((a, b) => tally[b] - tally[a])
console.log(`balls=${BALLS} seconds<=${SECONDS} longest=${longest.toFixed(1)}s`)
console.log(`drains=${drains} escapes=${escapes} nans=${nans} autoNudges=${sticks} stuckInLane=${launchFails} maxSpeed=${maxSpeed.toFixed(0)}`)
console.log("shots reached:")
for (const k of keys) console.log(`  ${k.padEnd(16)} ${tally[k]}`)

const missing = ["bumper", "sling", "mtarget", "orbit", "lane", "blackhole", "wormhole", "node", "skill", "flipper"]
  .filter(k => !tally[k])
console.log(missing.length ? "NEVER REACHED: " + missing.join(", ") : "every scoring feature was reached")
process.exit(escapes > 0 || nans > 0 ? 1 : 0)
