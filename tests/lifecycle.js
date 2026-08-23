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

console.log("外道灯与引擎")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g); g.state = "play"
  check("开局 kickback 已点亮", g.kickbackLit === true)
  check("开局同步了外道电磁阀", g.requests.some(r => r.type === "kickbackOn"))
  const before = g.score
  Game.handleEvent(g, { tag: "kickback", x: 79, y: 856 })
  check("kickback 计分", g.score > before, `+${g.score - before}`)
  check("kickback 用过后熄灭", g.kickbackLit === false)
  check("kickback 请求了关闭", g.requests.some(r => r.type === "kickbackOff"))
  // D-A-T-A set relights it.
  const lanes = [["laneD", "D"], ["laneA1", "A"], ["laneT", "T"], ["laneA2", "A"]]
  for (const [id, letter] of lanes) Game.handleEvent(g, { tag: "lane", id, sensor: { letter } })
  check("D-A-T-A 重新点亮 kickback", g.kickbackLit === true)
  // Engine lights: three node hits step the multiplier and light the outlane.
  const mult = g.multiplier
  Game.handleEvent(g, { tag: "node", x: 420, y: 400 })
  check("节点点亮引擎灯", g.engine === 1, `engine=${g.engine}`)
  Game.handleEvent(g, { tag: "node", x: 420, y: 400 })
  Game.handleEvent(g, { tag: "node", x: 420, y: 400 })
  check("引擎满三灯倍率加一", g.multiplier === Math.min(6, mult + 1) && g.engine === 0,
        `mult=${g.multiplier} engine=${g.engine}`)
  check("引擎满三灯点亮额外球", g.xballLit === true)
  check("额外球灯请求了开启", g.requests.some(r => r.type === "xballOn"))
  Game.handleEvent(g, { tag: "xball", x: 399, y: 856 })
  check("点亮的外道发放额外球", g.extraBalls === 1 && g.xballLit === false,
        `extraBalls=${g.extraBalls} lit=${g.xballLit}`)
  Game.handleEvent(g, { tag: "xball", x: 399, y: 856 })
  check("熄灭的外道不发放额外球", g.extraBalls === 1, `extraBalls=${g.extraBalls}`)
  // Tilt kills the solenoids mid-ball but the lamps survive to the next one.
  Game.nudge(g); Game.nudge(g); Game.nudge(g)
  check("倾斜时 kickback 事件不计分", (() => {
    const s0 = g.score
    Game.handleEvent(g, { tag: "kickback", x: 79, y: 856 })
    return g.score === s0
  })())
  check("倾斜请求关闭电磁阀", g.requests.some(r => r.type === "kickbackOff" || r.type === "xballOff"))
  Game.beginBall(g)
  check("换球后按灯状态重新同步", g.requests.filter(r => r.type === "kickbackOn").length >= 2)
  // Tilted xball pays nothing.
  g.tilted = true; g.xballLit = true
  const eb = g.extraBalls
  Game.handleEvent(g, { tag: "xball", x: 399, y: 856 })
  check("倾斜时额外球灯无效", g.extraBalls === eb, `extraBalls=${g.extraBalls}`)
}

console.log("kickback 物理")
{
  const { T, W } = buildWorld(TableSpec, Physics)
  // Drop a ball straight down the left outlane with the lamp lit: the
  // solenoid must catch it before the drain and throw it back onto the
  // return slide, and the ball must then land back in play, not in a wall.
  const b = Physics.makeBall(79, 700, T.ballRadius)
  b.launched = true
  W.balls = [b]
  let caught = false, ejected = false
  for (let i = 0; i < 60 * 6 && !ejected && b.mode !== "gone"; i++) {
    Physics.stepWorld(W, 1 / 60)
    for (const ev of W.events) {
      if (ev.tag === "kickback") caught = true
      if (ev.tag === "eject" && ev.id === "kickback") ejected = true
    }
    W.events.length = 0
  }
  check("点亮时接住外道球", caught && ejected, `caught=${caught} ejected=${ejected} mode=${b.mode}`)
  // The solenoid's job ends with the throw back into play; where the ball
  // wanders after that is the flipper's problem, not this test's.
  for (let i = 0; i < 45 && b.mode !== "gone"; i++) Physics.stepWorld(W, 1 / 60)
  check("抛回后球回到台面", b.mode !== "gone" && b.x < 462, `mode=${b.mode} x=${Math.round(b.x)} y=${Math.round(b.y)}`)
  // Lamp dark: the same ball must simply drain.
  const { T: T2, W: W2 } = buildWorld(TableSpec, Physics)
  T2.kickback.active = false
  const b2 = Physics.makeBall(79, 700, T2.ballRadius)
  b2.launched = true
  W2.balls = [b2]
  let drained = false
  for (let i = 0; i < 60 * 6 && b2.mode !== "gone"; i++) {
    Physics.stepWorld(W2, 1 / 60)
    for (const ev of W2.events) if (ev.tag === "drain") drained = true
    W2.events.length = 0
  }
  check("熄灭时外道照常排水", drained && b2.mode === "gone", `drained=${drained} mode=${b2.mode}`)
}

console.log("灯道轮换与技能射门")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g)
  check("初始亮灯为第一条道", g.litLane === 0, `litLane=${g.litLane}`)
  Game.rotateLanes(g, 1)
  Game.rotateLanes(g, 1)
  check("右挡板把亮灯右移两位", g.litLane === 2, `litLane=${g.litLane}`)
  Game.rotateLanes(g, -1)
  check("左挡板回移一位", g.litLane === 1, `litLane=${g.litLane}`)
  Game.rotateLanes(g, -1)
  Game.rotateLanes(g, -1)
  check("轮换环绕到底部", g.litLane === 3, `litLane=${g.litLane}`)
  check("轮换请求了音效", g.requests.some(r => r.type === "sfx" && r.name === "shift"))
  // The classic skill shot: the plunge drops through the lit lane.
  g.state = "play"
  Game.launched(g, 0.8)
  g.litLane = 0                 // launched() re-draws the lamp; pin it
  const s0 = g.score
  Game.handleEvent(g, { tag: "lane", id: "laneD", sensor: { letter: "D" } })
  check("落入亮灯道是技能射门", g.score - s0 >= 30000, `+${g.score - s0}`)
  check("技能窗口随之关闭", g.skillLive === false)
  // A plunge through a dark lane pays the plain lane and still ends the window.
  const g2 = Game.newGame({ balls: 3 })
  Game.beginBall(g2); g2.state = "play"
  Game.launched(g2, 0.5)
  g2.litLane = 2                // laneT is lit; the ball takes laneD
  const s1 = g2.score
  Game.handleEvent(g2, { tag: "lane", id: "laneD", sensor: { letter: "D" } })
  check("未亮灯道只得普通道分", g2.score - s1 === 800, `+${g2.score - s1}`)
  check("窗口同样关闭", g2.skillLive === false)
  // A lit lane outside the skill window pays more than a dark one.
  g2.litLane = 1
  const s2 = g2.score
  Game.handleEvent(g2, { tag: "lane", id: "laneA1", sensor: { letter: "A" } })
  check("亮灯道奖励更高", g2.score - s2 === 2500, `+${g2.score - s2}`)
  check("亮灯跳离已收集的字母", g2.litLane === 2, `litLane=${g2.litLane}`)
  // Tilt freezes the lamps.
  const g3 = Game.newGame({ balls: 3 })
  Game.beginBall(g3); g3.state = "play"; g3.tilted = true
  Game.rotateLanes(g3, 1)
  check("倾斜时轮换无效", g3.litLane === 0, `litLane=${g3.litLane}`)
}

console.log("倾斜没收奖励分")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g); g.state = "play"; g.tilted = true
  g.counters.bumper = 10
  const s0 = g.score
  Game.endBall(g)
  check("倾斜后不得奖励分", g.score === s0, `+${g.score - s0}`)
  const g2 = Game.newGame({ balls: 3 })
  Game.beginBall(g2); g2.state = "play"
  g2.counters.bumper = 10
  const s1 = g2.score
  Game.endBall(g2)
  check("正常排水照付奖励分", g2.score > s1, `+${g2.score - s1}`)
}

console.log("虫洞传送")
{
  const { T, W } = buildWorld(TableSpec, Physics)
  const b = Physics.makeBall(360, 380, T.ballRadius)
  b.vy = 400
  b.launched = true
  W.balls = [b]
  let entered = false, ejected = false
  for (let i = 0; i < 60 * 6 && b.mode !== "gone"; i++) {
    Physics.stepWorld(W, 1 / 60)
    for (const ev of W.events) {
      if (ev.tag === "wormhole") entered = true
      if (ev.tag === "eject" && ev.id === "wormhole") ejected = true
    }
    W.events.length = 0
    if (ejected) break
  }
  check("虫洞吞球并抛出", entered && ejected, `entered=${entered} ejected=${ejected}`)
  // The classic wormhole teleports: the exit is over the left flipper, not
  // back at the mouth the ball went in.
  check("传送出口在左挡板上方", Math.abs(b.x - 131) < 40 && Math.abs(b.y - 556) < 40,
        `x=${Math.round(b.x)} y=${Math.round(b.y)}`)
  let swallowed = false
  for (let i = 0; i < 30; i++) {
    Physics.stepWorld(W, 1 / 60)
    for (const ev of W.events) if (ev.tag === "blackhole") swallowed = true
    W.events.length = 0
  }
  check("抛出后不被黑洞吞回", !swallowed && b.mode === "free",
        `swallowed=${swallowed} mode=${b.mode}`)
}

console.log("连击弹柱升调")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g); g.state = "play"
  Game.handleEvent(g, { tag: "bumper", x: 0, y: 0 })
  check("无连击时是基础音", g.requests.some(r => r.type === "sfx" && r.name === "bumper"))
  Game.handleEvent(g, { tag: "orbit", x: 0, y: 0 })
  Game.handleEvent(g, { tag: "orbit", x: 0, y: 0 })   // combo 2
  Game.handleEvent(g, { tag: "bumper", x: 0, y: 0 })
  check("连击 2 升第一档", g.requests.some(r => r.type === "sfx" && r.name === "bumper2"),
        JSON.stringify(g.requests.filter(r => r.type === "sfx")))
  Game.handleEvent(g, { tag: "orbit", x: 0, y: 0 })
  Game.handleEvent(g, { tag: "orbit", x: 0, y: 0 })   // combo 4
  Game.handleEvent(g, { tag: "bumper", x: 0, y: 0 })
  check("连击 4 升第二档", g.requests.some(r => r.type === "sfx" && r.name === "bumper3"))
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
