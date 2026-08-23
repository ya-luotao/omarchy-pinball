// Full-game play-tester. Plays complete three-ball games with the flippers
// flailing, and reports what a player actually gets out of the table: how long
// a ball lives, what it scores, how far up the ranks it climbs. A table can be
// physically perfect and still be no game at all, and only this catches that.
const { load, buildWorld, serve } = require("./harness")

const Physics = load("Physics.js")
const TableSpec = load("Table.js")
const Game = load("Game.js")

const GAMES = Number(process.argv[2] || 30)
const CAP = Number(process.env.CAP || 60)
const FLAIL = process.argv[3] === "flail"

// A player, roughly. It flips when a ball is falling into reach of that
// flipper and not before, which is the difference between playing pinball and
// waving at it -- a flipper held up at the wrong moment opens the drain rather
// than closing it, so random flapping reads as a much crueller table than it is.
// SKILL 0 flails, 1 is a machine that never misses. Neither is a player: the
// interesting number is somewhere in between, and a table has to be measured
// against a person who is late sometimes and swings at nothing sometimes,
// because a perfect reader of the ball never drains and tells you nothing
// about whether the table is fair.
const SKILL = Number(process.env.SKILL === undefined ? 0.75 : process.env.SKILL)
const react = []          // per-flipper: when the press is allowed to land
const miss = []

function drive(W, T, t, rnd) {
  for (let i = 0; i < 2; i++) {
    const f = W.flippers[i]
    const tipX = f.px + Math.cos(f.rest) * f.len
    let seen = false
    for (const b of W.balls) {
      if (b.mode !== "free") continue
      // Anything in this flipper's swing, falling or already rolling down the
      // bat. Waiting for a ball that is still descending misses the commonest
      // save there is: the one sitting on the flipper, rolling toward the tip.
      const inSwing = sx => sx > 0 ? (b.x > f.px - 26 && b.x < tipX + 26)
                                   : (b.x < f.px + 26 && b.x > tipX - 26)
      if (inSwing(f.side) && b.y > 788 && b.y < 884) seen = true
    }
    if (!seen) { react[i] = 0; miss[i] = false; f.pressed = false; continue }
    if (!react[i]) {
      // Decide once per approach: how late, and whether this one is fumbled.
      react[i] = t + 0.05 + (1 - SKILL) * 0.30 * rnd()
      miss[i] = rnd() > SKILL
    }
    f.pressed = !miss[i] && t >= react[i]
  }
}
let rand = 20260822
function rnd() { rand = (rand * 1103515245 + 12345) & 0x7fffffff; return rand / 0x7fffffff }

const scores = [], ranks = [], ballTimes = [], missions = []
let errors = 0, stalls = 0
const drains = []
const funnel = { bank: 0, armed: 0, launched: 0, done: 0 }
const ramps = { left: 0, right: 0 }

for (let g = 0; g < GAMES; g++) {
  const { T, W } = buildWorld(TableSpec, Physics)
  const game = Game.newGame({ balls: 3 })
  let done = 0
  try {
    while (game.state !== "over") {
      Game.beginBall(game)
      const ball = serve(T, Physics, W)
      W.balls = [ball]
      for (let i = 0; i < 20; i++) Physics.stepWorld(W, 1 / 60)
      ball.vy = -(1500 + 2900 * rnd())
      ball.launched = true
      Game.launched(game, rnd())

      let t = 0, lp = rnd() * 3, rp = rnd() * 3
      let armedSeen = false, liveSeen = false, idxSeen = game.missionIndex, bankSeen = game.bankCycles
      while (Physics.activeBalls(W) > 0 && t < CAP) {
        t += 1 / 60
        if (FLAIL) {
          W.flippers[0].pressed = Math.sin((t + lp) * 4.3) > 0.5
          W.flippers[1].pressed = Math.sin((t + rp) * 3.7) > 0.5
        } else drive(W, T, t, rnd)
        Physics.stepWorld(W, 1 / 60)
        for (const ev of W.events) {
          if (ev.tag === "drain") drains.push(ev.x)
          if (ev.tag === "rampLeftDone") ramps.left++
          if (ev.tag === "rampRightDone") ramps.right++
          Game.handleEvent(game, ev)
          for (const r of game.requests.splice(0)) {
            if (r.type === "targetDown") T.targets[r.index].active = false
            else if (r.type === "targetReset") for (const tg of T.targets) tg.active = true
            else if (r.type === "multiball") {
              for (let m = 0; m < Math.min(2, r.count - 1) && W.balls.length < 3; m++) {
                const spot = T.multiballSpawns[m % T.multiballSpawns.length]
                const nb = Physics.makeBall(spot[0], spot[1], T.ballRadius)
                nb.vy = -600; nb.launched = true
                W.balls.push(nb)
              }
              game.multiballActive = true
            }
          }
        }
        W.events.length = 0
        Game.tick(game, 1 / 60)
        if (game.missionArmed && !armedSeen) { funnel.armed++; armedSeen = true }
        if (game.missionActive && !liveSeen) { funnel.launched++; liveSeen = true }
        if (game.missionIndex > idxSeen) { funnel.done++; idxSeen = game.missionIndex }
        if (game.bankCycles > bankSeen) { funnel.bank += game.bankCycles - bankSeen; bankSeen = game.bankCycles }
      }
      if (t >= CAP) stalls++
      ballTimes.push(t)
      game.state = "play"
      if (Game.endBall(game) !== "next") game.state = "over"
      if (++done > 12) break
    }
  } catch (e) { errors++; console.log("EXCEPTION:", e.message) }
  scores.push(game.score)
  ranks.push(game.rank)
  missions.push(game.missionIndex)
}

const med = a => { const s = [...a].sort((x, y) => x - y); return s[s.length >> 1] }
const avg = a => a.reduce((x, y) => x + y, 0) / a.length
console.log(`games=${GAMES} errors=${errors} 触顶(${CAP}s未失球)=${stalls}/${ballTimes.length}`)
console.log(`ball life   median=${med(ballTimes).toFixed(1)}s  mean=${avg(ballTimes).toFixed(1)}s  max=${Math.max(...ballTimes).toFixed(0)}s  min=${Math.min(...ballTimes).toFixed(1)}s`)
console.log(`score       median=${med(scores).toLocaleString()}  mean=${Math.round(avg(scores)).toLocaleString()}  max=${Math.max(...scores).toLocaleString()}`)
console.log(`rank index  median=${med(ranks)}  max=${Math.max(...ranks)}   (0=CADET .. 8=FLEET ADMIRAL)`)
console.log(`missions    median=${med(missions)}  max=${Math.max(...missions)}  of ${9}`)
console.log(`匝道: BOOST ${(ramps.left / ballTimes.length).toFixed(2)}/球  UPLINK ${(ramps.right / ballTimes.length).toFixed(2)}/球`)
console.log(`任务链: 靶组打光 ${funnel.bank}  任务待命 ${funnel.armed}  任务开启 ${funnel.launched}  任务完成 ${funnel.done}   (${GAMES} 局)`)
// Left outlane, between the flippers, right outlane: a table that kills
// mostly down the outlanes is unfair, one that never does is not a table.
const buckets = { "左外道": 0, "中间排水": 0, "右外道": 0 }
for (const x of drains) buckets[x < 190 ? "左外道" : (x > 330 ? "右外道" : "中间排水")]++
console.log("排水位置: " + Object.entries(buckets).map(([k, v]) =>
  `${k} ${v} (${Math.round(100 * v / drains.length)}%)`).join("  "))
const short = ballTimes.filter(t => t < 5).length
console.log(`balls under 5s: ${short}/${ballTimes.length} (${Math.round(100 * short / ballTimes.length)}%)`)
process.exit(errors ? 1 : 0)
