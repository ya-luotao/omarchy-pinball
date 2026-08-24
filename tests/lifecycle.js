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

console.log("任务选择与接受")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g); g.state = "play"
  Game.handleEvent(g, { tag: "mtarget", id: "sel1", x: 40, y: 360 })
  check("一号靶选中当前任务", g.missionArmed === true && g.selected === 0, `selected=${g.selected}`)
  const g2 = Game.newGame({ balls: 3 })
  Game.beginBall(g2); g2.state = "play"
  Game.handleEvent(g2, { tag: "mtarget", id: "sel3", x: 40, y: 420 })
  check("三号靶选中高两级的任务", g2.selected === 2, `selected=${g2.selected}`)
  // The launch ramp accepts.
  Game.handleEvent(g2, { tag: "rampRightDone", x: 436, y: 446 })
  check("坡道接受任务", g2.missionActive === true && g2.missionArmed === false)
  // REENTRY TRAINING wants three re-entry rollovers.
  for (let i = 0; i < 3; i++) Game.handleEvent(g2, { tag: "rollover", x: 85, y: 690 })
  check("任务完成跃升军衔", g2.missionIndex === 3 && g2.rank === 3, `missionIndex=${g2.missionIndex} rank=${g2.rank}`)
  check("完成后选中回到当前军衔任务", g2.selected === 3, `selected=${g2.selected}`)
}

console.log("额外球")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g); g.state = "play"
  for (let i = 0; i < 4; i++) Game.handleEvent(g, { tag: "hyperspace", x: 72, y: 190 })
  check("第四盏 hyperspace 灯点亮额外球", g.xballLit === true, `hyper=${g.hyper} lit=${g.xballLit}`)
  check("点亮请求了开启外道灯", g.requests.some(r => r.type === "xballOn"))
  Game.handleEvent(g, { tag: "xball", x: 476, y: 726 })
  check("点亮的右外道发放额外球", g.extraBalls === 1 && g.xballLit === false,
        `extraBalls=${g.extraBalls} lit=${g.xballLit}`)
  Game.handleEvent(g, { tag: "xball", x: 476, y: 726 })
  check("熄灭的外道不再发放", g.extraBalls === 1, `extraBalls=${g.extraBalls}`)
  g.ball = 3
  const out = Game.endBall(g)
  check("额外球让本局继续", out === "next", `endBall→${out}`)
  check("额外球不推进球号", g.ball === 3, `ball=${g.ball}`)
  check("额外球已扣除", g.extraBalls === 0, `extraBalls=${g.extraBalls}`)
}

console.log("hyperspace 灯梯")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g); g.state = "play"
  const s0 = g.score
  Game.handleEvent(g, { tag: "hyperspace", x: 72, y: 190 })
  check("第一跳计分", g.score > s0 && g.hyper === 1)
  const s1 = g.score
  Game.handleEvent(g, { tag: "hyperspace", x: 72, y: 190 })
  check("第二跳是 jackpot", g.score - s1 > s0 || g.score - s1 >= 100000, `+${g.score - s1}`)
  g.ballSaveLeft = 0
  Game.handleEvent(g, { tag: "hyperspace", x: 72, y: 190 })
  check("第三跳点亮救援", g.ballSaveLeft > 0, `left=${g.ballSaveLeft}`)
  Game.handleEvent(g, { tag: "hyperspace", x: 72, y: 190 })
  check("第四跳后灯梯归零", g.hyper === 0 && g.xballLit === true)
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
  Game.beginBall(g); g.state = "play"
  let h = Game.shotHints(g)
  check("空闲时指向任务靶", h.target === true, JSON.stringify(h))
  Game.handleEvent(g, { tag: "mtarget", id: "sel2", x: 40, y: 390 })
  h = Game.shotHints(g)
  check("选中后指向发射坡道", h.rampRight === true && h.target === undefined, JSON.stringify(h))
  Game.handleEvent(g, { tag: "rampRightDone", x: 436, y: 446 })
  h = Game.shotHints(g)
  check("任务中点亮目标 (LAUNCH TRAINING)", h.rampRight === true, JSON.stringify(h))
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
  g.selected = 8                        // ALIEN MENACE: multiball 2
  g.missionArmed = true
  Game.handleEvent(g, { tag: "rampRightDone", x: 436, y: 446 })
  const req = g.requests.find(r => r.type === "multiball")
  check("多球任务发出 multiball 请求", !!req, JSON.stringify(g.requests))
  check("多球点亮虫洞", g.requests.some(r => r.type === "wormholeOn"), JSON.stringify(g.requests.map(r => r.type)))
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

console.log("燃料与倍率")
{
  const g = Game.newGame({ balls: 3 })
  Game.beginBall(g); g.state = "play"
  Game.handleEvent(g, { tag: "node", x: 412, y: 384 })
  check("燃料点亮第一灯", g.fuel === 1, `fuel=${g.fuel}`)
  Game.handleEvent(g, { tag: "node", x: 412, y: 384 })
  Game.handleEvent(g, { tag: "node", x: 412, y: 384 })
  check("燃料满三灯倍率加一", g.multiplier === 2 && g.fuel === 0, `mult=${g.multiplier} fuel=${g.fuel}`)
  const s0 = g.score
  Game.handleEvent(g, { tag: "bumper", x: 0, y: 0 })
  check("倍率乘进每一次计分", g.score - s0 === 2000, `+${g.score - s0}`)
  // The ladder tops out at four, same as the original.
  for (let i = 0; i < 12; i++) Game.handleEvent(g, { tag: "node", x: 412, y: 384 })
  check("倍率封顶 x4", g.multiplier === 4, `mult=${g.multiplier}`)
}

console.log("虫洞开关")
{
  const { T, W } = buildWorld(TableSpec, Physics)
  // Dark wormhole: the ball rolls straight past the portal.
  let b = Physics.makeBall(64, 250, T.ballRadius)
  b.vy = 300; b.launched = true
  W.balls = [b]
  let entered = false
  for (let i = 0; i < 60 * 3 && b.mode !== "gone"; i++) {
    Physics.stepWorld(W, 1 / 60)
    for (const ev of W.events) if (ev.tag === "wormhole") entered = true
    W.events.length = 0
  }
  check("虫洞熄灭时不吞球", !entered, `entered=${entered} pos=${Math.round(b.x)},${Math.round(b.y)}`)
  // Lit wormhole: the portal swallows and teleports the ball across the table.
  const sim2 = buildWorld(TableSpec, Physics)
  const T2 = sim2.T, W2 = sim2.W
  for (const s of T2.sensors) if (s.tag === "wormhole") s.active = true
  b = Physics.makeBall(64, 250, T2.ballRadius)
  b.vy = 300; b.launched = true
  W2.balls = [b]
  let ejected = false
  for (let i = 0; i < 60 * 6 && b.mode !== "gone"; i++) {
    Physics.stepWorld(W2, 1 / 60)
    for (const ev of W2.events) {
      if (ev.tag === "wormhole") entered = true
      if (ev.tag === "eject" && ev.id === "wormholeL") ejected = true
    }
    W2.events.length = 0
    if (ejected) break
  }
  check("虫洞点亮时吞球并传送", entered && ejected, `entered=${entered} ejected=${ejected}`)
  // The wormhole teleports: the exit is across the table, not back at the
  // mouth the ball went in.
  check("传送出口在右半场", b.x > 350 && b.x < 500, `x=${Math.round(b.x)} y=${Math.round(b.y)}`)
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
  check("落入亮灯道是技能射门", g.score - s0 >= 50000, `+${g.score - s0}`)
  check("技能窗口随之关闭", g.skillLive === false)
  // A plunge through a dark lane pays the plain lane and still ends the window.
  const g2 = Game.newGame({ balls: 3 })
  Game.beginBall(g2); g2.state = "play"
  Game.launched(g2, 0.5)
  g2.litLane = 2                // laneT is lit; the ball takes laneD
  const s1 = g2.score
  Game.handleEvent(g2, { tag: "lane", id: "laneD", sensor: { letter: "D" } })
  check("未亮灯道只得普通道分", g2.score - s1 === 5000, `+${g2.score - s1}`)
  check("窗口同样关闭", g2.skillLive === false)
  // A lit lane outside the skill window pays more than a dark one.
  g2.litLane = 1
  const s2 = g2.score
  Game.handleEvent(g2, { tag: "lane", id: "laneA1", sensor: { letter: "A" } })
  check("亮灯道奖励更高", g2.score - s2 === 15000, `+${g2.score - s2}`)
  check("亮灯跳离已收集的字母", g2.litLane === 2, `litLane=${g2.litLane}`)
  // A full D-A-T-A set steps the multiplier and lights the wormholes.
  const g3 = Game.newGame({ balls: 3 })
  Game.beginBall(g3); g3.state = "play"
  g3.skillLive = false
  for (const [id, letter] of [["laneD", "D"], ["laneA1", "A"], ["laneT", "T"], ["laneA2", "A"]])
    Game.handleEvent(g3, { tag: "lane", id, sensor: { letter } })
  check("D-A-T-A 集满倍率加一", g3.multiplier === 2, `mult=${g3.multiplier}`)
  check("D-A-T-A 集满点亮虫洞", g3.requests.some(r => r.type === "wormholeOn"))
  // Tilt freezes the lamps.
  const g4 = Game.newGame({ balls: 3 })
  Game.beginBall(g4); g4.state = "play"; g4.tilted = true
  Game.rotateLanes(g4, 1)
  check("倾斜时轮换无效", g4.litLane === 0, `litLane=${g4.litLane}`)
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
