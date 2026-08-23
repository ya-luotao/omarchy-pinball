// The paths a play-tester never reaches: extra balls, multiball, tilt, the
// end of the game, and the stats file surviving a round trip. Each of these
// runs at most once or twice a game, so a hundred simulated balls can leave
// every one of them unexecuted -- and they are exactly the places a crash or a
// lost high score would hide.
const { load, buildWorld, serve } = require("./harness")
const Physics = load("Physics.js")
const TableSpec = load("Table.js")
const Game = load("Game.js")

let pass = 0, fail = 0
function check(name, cond, detail) {
  if (cond) { pass++; console.log(`  ✓ ${name}`) }
  else { fail++; console.log(`  ✗ ${name}${detail ? "  — " + detail : ""}`) }
}

console.log("额外球")
{
  const g = Game.newGame({ balls: 3 })
  g.rank = 2
  Game.promote(g)                       // rank 3 grants one
  check("军衔 3 发放额外球", g.extraBalls === 1, `extraBalls=${g.extraBalls}`)
  g.ball = 3
  g.state = "play"
  const out = Game.endBall(g)
  check("额外球让本局继续", out === "next", `endBall→${out}`)
  check("额外球不推进球号", g.ball === 3, `ball=${g.ball}`)
  check("额外球已扣除", g.extraBalls === 0, `extraBalls=${g.extraBalls}`)
}

console.log("局终")
{
  const g = Game.newGame({ balls: 2 })
  g.score = 123456
  for (let b = 1; b <= 2; b++) { g.state = "play"; var out = Game.endBall(g) }
  check("最后一球后进入 over", g.state === "over", `state=${g.state}`)
  check("局终请求了音效", g.requests.some(r => r.type === "sfx" && r.name === "over"))
  check("奖励分已计入", g.score > 123456, `score=${g.score}`)
}

console.log("倾斜")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g); g.state = "play"
  check("首次推台不倾斜", Game.nudge(g) === false)
  Game.nudge(g)
  const tilted = Game.nudge(g)
  check("三次推台触发倾斜", tilted === true && g.tilted === true)
  const before = g.score
  Game.handleEvent(g, { tag: "bumper", x: 0, y: 0 })
  check("倾斜后撞柱不计分", g.score === before, `+${g.score - before}`)
  Game.beginBall(g)
  check("换球后倾斜解除", g.tilted === false && g.tilt === 0)
}

console.log("球救援")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g)
  Game.launched(g, 0.5)                 // starts the save clock
  check("开局有救援窗口", Game.ballSaveActive(g), `left=${g.ballSaveLeft}`)
  // Burn the window down inside tick(), the way the overlay does.
  for (let i = 0; i < 60 * 9 && g.ballSaveLeft > 0; i++) Game.tick(g, 1 / 60)
  check("九秒后窗口关闭", !Game.ballSaveActive(g))
  Game.launched(g, 0.5)
  const saved = Game.ballSaved(g)
  check("窗口内排水触发救援", saved === true)
  check("救援不改变状态，任务与时钟延续", g.state === "play")
  check("救援计入次数", g.savesUsed === 1)
  check("倾斜时无救援", (() => { g.tilted = true; const s = Game.ballSaveActive(g); g.tilted = false; return !s })())
  // The clock must keep running across a save: one drain cannot buy eight
  // more seconds, or a bad player never drains at all.
  const left = g.ballSaveLeft
  for (let i = 0; i <= Math.ceil(left * 60); i++) Game.tick(g, 1 / 60)
  check("救援后时钟继续走完", !Game.ballSaveActive(g), `left=${g.ballSaveLeft}`)
}

console.log("射击引导灯")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g)
  let h = Game.shotHints(g)
  check("空闲时指向靶组和黑洞", h.target === true && h.blackhole === true, JSON.stringify(h))
  g.bankDown = [true, true, true]
  h = Game.shotHints(g)
  check("靶组打光后只指黑洞", h.target === undefined && h.blackhole === true, JSON.stringify(h))
  g.missionIndex = 2                    // COSMIC PLAGUE: two uplink runs
  g.missionArmed = false
  g.missionActive = true
  g.progress = ({})
  h = Game.shotHints(g)
  check("任务中点亮 UPLINK", h.rampRight === true && h.target === undefined, JSON.stringify(h))
  g.progress.rampRight = 2
  h = Game.shotHints(g)
  check("目标完成后灯灭", h.rampRight === undefined, JSON.stringify(h))
  g.multiballActive = true
  h = Game.shotHints(g)
  check("多球时点亮 WORMHOLE 奖分", h.wormhole === true)
}

console.log("多球")
{
  const { T, W } = buildWorld(TableSpec, Physics)
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g); g.state = "play"
  g.missionIndex = 5                    // MAELSTROM: multiball 2
  Game.handleEvent(g, { tag: "blackhole", x: 250, y: 500 })
  const req = g.requests.find(r => r.type === "multiball")
  check("多球任务发出 multiball 请求", !!req, JSON.stringify(g.requests))
  // Serve the extra balls the way the overlay does and step the world.
  const b0 = serve(T, Physics, W); b0.launched = true
  for (let m = 0; m < (req ? req.count - 1 : 0) && W.balls.length < 3; m++) {
    const sp = T.multiballSpawns[m % T.multiballSpawns.length]
    const nb = Physics.makeBall(sp[0], sp[1], T.ballRadius)
    nb.vy = -600; nb.launched = true
    W.balls.push(nb)
  }
  check("场上有多颗球", Physics.activeBalls(W) >= 2, `${Physics.activeBalls(W)} 球`)
  let ok = true
  for (let i = 0; i < 60 * 12; i++) {
    Physics.stepWorld(W, 1 / 60)
    for (const b of W.balls)
      if (!isFinite(b.x) || !isFinite(b.y)) ok = false
    W.events.length = 0
  }
  check("多球模拟 12s 无 NaN", ok)
  // Spawn points must not be inside a wall, or the ball is born stuck.
  for (const sp of T.multiballSpawns) {
    let clash = null
    for (const c of T.colliders) {
      if (c.active === false) continue
      let d
      if (c.type === "circle") d = Math.hypot(sp[0] - c.x, sp[1] - c.y) - c.r
      else {
        const dx = c.x2 - c.x1, dy = c.y2 - c.y1, l2 = dx * dx + dy * dy
        let t = l2 < 1e-9 ? 0 : ((sp[0] - c.x1) * dx + (sp[1] - c.y1) * dy) / l2
        t = Math.max(0, Math.min(1, t))
        d = Math.hypot(sp[0] - (c.x1 + t * dx), sp[1] - (c.y1 + t * dy)) - (c.w || 0)
      }
      if (d < T.ballRadius) clash = c.kind
    }
    check(`出球点 (${sp}) 不在障碍里`, !clash, `压在 ${clash} 上`)
  }
}

console.log("存档")
{
  let s = Game.parseStats("")
  check("空档解析为零", s.games === 0 && s.best.length === 0)
  check("损坏档不抛异常", Game.parseStats("{not json").games === 0)
  const g = Game.newGame({ balls: 3 })
  g.score = 500000; g.rank = 4; g.missionIndex = 3
  s = Game.recordGame(s, g, "2026-08-23")
  const round = Game.parseStats(JSON.stringify(s))
  check("存档往返保真", round.games === 1 && round.bestRank === 4 && round.best[0].score === 500000,
        JSON.stringify(round))
  // Eight entries kept, best first.
  for (let i = 0; i < 12; i++) { const q = Game.newGame({}); q.score = i * 1000; s = Game.recordGame(s, q, "d") }
  check("最高分榜截断到 8 条", s.best.length === 8, `${s.best.length} 条`)
  check("最高分榜降序", s.best.every((v, i, a) => !i || a[i - 1].score >= v.score))
  const cmd = Game.persistCommand("/tmp/x/y.json", s)
  check("落盘命令自建目录", cmd.join(" ").includes("mkdir -p"))
}

console.log(`\n${pass} 通过, ${fail} 失败`)
process.exit(fail ? 1 : 0)
