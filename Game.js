// Game.js — rules, missions and scoring. Pure logic: it never touches QML, it
// only reads physics events and answers with score, messages and requests
// ("start multiball") that the overlay carries out.
//
// The structure is Space Cadet's: you knock down the selector bank to arm a
// mission, shoot the hole to launch it, and finishing one promotes you a rank.
// Nine ranks, cadet to fleet admiral.

var RANKS = [
  "CADET", "ENSIGN", "LIEUTENANT", "CAPTAIN", "LT COMMANDER",
  "COMMANDER", "COMMODORE", "ADMIRAL", "FLEET ADMIRAL"
]

var MISSIONS = [
  {
    id: "practice", name: "PRACTICE RUN",
    brief: "Wake the bumpers up",
    goals: [{ key: "bumper", count: 6, label: "BUMPERS" }],
    award: 25000
  },
  {
    id: "selection", name: "SELECTION TEST",
    brief: "Two firewall panels, then take the orbit",
    goals: [{ key: "target", count: 2, label: "PANELS" }, { key: "orbit", count: 1, label: "ORBIT" }],
    award: 40000
  },
  {
    id: "plague", name: "COSMIC PLAGUE",
    brief: "Two uplink runs before the clock dies",
    goals: [{ key: "rampRight", count: 2, label: "UPLINK" }],
    award: 65000, time: 75
  },
  {
    id: "rescue", name: "SATELLITE RESCUE",
    brief: "Spell DATA, then find the wormhole",
    goals: [{ key: "data", count: 1, label: "D-A-T-A" }, { key: "wormhole", count: 1, label: "WORMHOLE" }],
    award: 80000
  },
  {
    id: "timewarp", name: "TIME WARP",
    brief: "Twenty-five turns of the spinner",
    goals: [{ key: "spin", count: 25, label: "SPIN" }],
    award: 95000, time: 45
  },
  {
    id: "maelstrom", name: "MAELSTROM",
    brief: "Two balls, two black holes",
    goals: [{ key: "blackhole", count: 2, label: "BLACK HOLE" }],
    award: 130000, multiball: 2
  },
  {
    id: "insurrection", name: "STROUD INSURRECTION",
    brief: "Two nodes and two boost runs",
    goals: [{ key: "node", count: 2, label: "NODES" }, { key: "rampLeft", count: 2, label: "BOOST" }],
    award: 150000
  },
  {
    id: "biolab", name: "BIO LAB RESCUE",
    brief: "Firewall twice, black hole once",
    goals: [{ key: "bank", count: 2, label: "FIREWALL" }, { key: "blackhole", count: 1, label: "BLACK HOLE" }],
    award: 175000, time: 90
  },
  {
    id: "doomsday", name: "DOOMSDAY MACHINE",
    brief: "Four boost runs and three uplinks",
    goals: [{ key: "rampLeft", count: 4, label: "BOOST" }, { key: "rampRight", count: 3, label: "UPLINK" }],
    award: 300000, time: 120, multiball: 3
  }
]

var SCORE = {
  bumper: 500, bumperLit: 900, sling: 120, spin: 250, target: 1500,
  bank: 12000, node: 2000, rampLeft: 6000, rampRight: 6000,
  wormhole: 8000, blackhole: 12000, orbit: 4000, lane: 800,
  data: 15000, skill: 30000, jackpot: 60000, unlit: 250, kickback: 1500,
  laneLit: 2500
}

var DATA_LETTERS = ["D", "A", "T", "A"]
var LANE_IDS = ["laneD", "laneA1", "laneT", "laneA2"]

function newGame(opts) {
  var o = opts || ({})
  return {
    state: "ready",           // ready | play | drained | over
    score: 0,
    ball: 1,
    ballsTotal: o.balls === undefined ? 3 : o.balls,
    extraBalls: 0,
    rank: 0,
    multiplier: 1,
    combo: 0, comboLeft: 0,
    tilt: 0, tilted: false, nudges: 0,
    lanes: ({}),              // collected DATA letters this ball
    lanesDone: 0,
    // One of the four top lanes is lit at a time, same as the classic table:
    // the flipper keys rotate the lamp, a pass through the lit lane pays more,
    // and landing the plunge in it is the skill shot.
    litLane: 0,
    bankDown: [false, false, false],
    bankCycles: 0,
    missionIndex: 0,
    missionArmed: false,
    missionActive: false,
    missionTimeLeft: 0,
    progress: ({}),           // goal key -> count, for the active mission
    counters: ({ bumper: 0, spin: 0, rampLeft: 0, rampRight: 0, blackhole: 0, wormhole: 0, node: 0, target: 0 }),
    lastRamp: "",
    ballAge: 0,
    ballSaveLeft: 0,          // seconds of ball save left on this ball
    savesUsed: 0,
    skillLive: false,
    jackpotLive: false,
    multiballActive: false,
    // Cabinet lamps, classic style: the kickback starts lit and is relit by a
    // D-A-T-A set; the extra-ball outlane is lit by a full set of engine
    // lights, which the two node targets fill one lamp at a time.
    kickbackLit: true,
    xballLit: false,
    engine: 0,
    messages: [],
    requests: [],
    flash: 0, bigText: "", bigTextLeft: 0,
    seed: 0
  }
}

function mission(game) { return MISSIONS[Math.min(game.missionIndex, MISSIONS.length - 1)] }
function rankName(game) { return RANKS[Math.min(game.rank, RANKS.length - 1)] }

function say(game, text, kind) {
  game.messages.push({ text: text, kind: kind || "info", at: game.seed++ })
  if (game.messages.length > 40) game.messages.splice(0, game.messages.length - 40)
}

function shout(game, text, secs) {
  game.bigText = text
  game.bigTextLeft = secs === undefined ? 1.6 : secs
}

function request(game, type, payload) {
  var r = { type: type }
  if (payload) for (var k in payload) r[k] = payload[k]
  game.requests.push(r)
}

function award(game, points, label) {
  if (game.tilted) return 0
  var mult = game.multiballActive ? 2 : 1
  var total = Math.round(points * mult)
  game.score += total
  if (label) say(game, label + "  +" + formatScore(total))
  return total
}

// A shot inside two and a half seconds of the last one keeps the chain alive;
// long chains are where the big numbers come from.
function combo(game) {
  if (game.tilted) return
  game.comboLeft = 2.5
  game.combo++
  if (game.combo >= 3) {
    var bonus = game.combo * 1200
    game.score += bonus
    say(game, "COMBO x" + game.combo + "  +" + formatScore(bonus), "good")
  }
}

// ------------------------------------------------------------------ missions

function goalTotal(m) {
  var n = 0
  for (var i = 0; i < m.goals.length; i++) n += m.goals[i].count
  return n
}

function goalDone(game, m) {
  for (var i = 0; i < m.goals.length; i++) {
    var g = m.goals[i]
    if ((game.progress[g.key] || 0) < g.count) return false
  }
  return true
}

function armMission(game) {
  if (game.missionActive || game.missionArmed) return
  game.missionArmed = true
  say(game, "FIREWALL DOWN — BLACK HOLE LIT", "good")
  shout(game, "MISSION READY", 1.8)
  request(game, "sfx", { name: "arm" })
}

function launchMission(game) {
  var m = mission(game)
  game.missionArmed = false
  game.missionActive = true
  game.progress = ({})
  game.missionTimeLeft = m.time || 0
  say(game, "LAUNCH: " + m.name, "good")
  say(game, m.brief)
  shout(game, m.name, 2.2)
  request(game, "sfx", { name: "launch" })
  if (m.multiball) request(game, "multiball", { count: m.multiball })
}

function failMission(game, why) {
  if (!game.missionActive) return
  game.missionActive = false
  game.missionTimeLeft = 0
  game.progress = ({})
  say(game, "MISSION ABORTED — " + why, "bad")
  shout(game, "ABORTED", 1.4)
}

function completeMission(game) {
  var m = mission(game)
  game.missionActive = false
  game.missionTimeLeft = 0
  game.progress = ({})
  var pay = m.award * (1 + game.rank * 0.15)
  game.score += Math.round(pay)
  say(game, "MISSION COMPLETE  +" + formatScore(pay), "good")
  promote(game)
  if (game.missionIndex < MISSIONS.length - 1) game.missionIndex++
  request(game, "sfx", { name: "complete" })
}

function promote(game) {
  if (game.rank < RANKS.length - 1) game.rank++
  shout(game, "PROMOTED — " + rankName(game), 2.6)
  say(game, "RANK: " + rankName(game), "good")
  game.flash = 1
  // A rank worth celebrating buys another ball; the ladder should not end
  // just because the third one drained.
  if (game.rank === 3 || game.rank === 6) {
    game.extraBalls++
    say(game, "EXTRA BALL", "good")
  }
}

function progressGoal(game, key, amount) {
  if (!game.missionActive || game.tilted) return
  var m = mission(game)
  var wanted = false
  for (var i = 0; i < m.goals.length; i++) if (m.goals[i].key === key) wanted = true
  if (!wanted) return
  game.progress[key] = (game.progress[key] || 0) + (amount || 1)
  if (goalDone(game, m)) completeMission(game)
}

// ---------------------------------------------------------------- shot events

function bankState(game) {
  return game.bankDown[0] && game.bankDown[1] && game.bankDown[2]
}

function hitTarget(game, id) {
  var idx = id === "sel1" ? 0 : (id === "sel2" ? 1 : 2)
  if (game.bankDown[idx]) return
  game.bankDown[idx] = true
  game.counters.target++
  award(game, SCORE.target, "FIREWALL " + (idx + 1))
  progressGoal(game, "target", 1)
  combo(game)
  request(game, "sfx", { name: "target" })
  request(game, "targetDown", { index: idx })
  if (bankState(game)) {
    game.bankCycles++
    award(game, SCORE.bank, "FIREWALL DOWN")
    progressGoal(game, "bank", 1)
    request(game, "targetReset", {})
    game.bankDown = [false, false, false]
    if (!game.missionActive) armMission(game)
    else {
      // Dropping the bank mid-mission is worth a multiplier step instead.
      if (game.multiplier < 6) game.multiplier++
      shout(game, "BONUS x" + game.multiplier, 1.4)
    }
  }
}

// The classic lane-lamp rotation: every flipper press walks the lit lamp one
// lane over. dir is -1 for the left flipper, +1 for the right.
function rotateLanes(game, dir) {
  if (game.tilted) return
  if (game.state !== "play" && game.state !== "ready") return
  game.litLane = (game.litLane + dir + LANE_IDS.length) % LANE_IDS.length
  request(game, "sfx", { name: "shift" })
}

function hitLane(game, id, letter) {
  var lit = LANE_IDS[game.litLane] === id
  // The plunge's first lane is the skill verdict, collected or not -- the
  // window ends there, same as the classic table.
  var skillNow = game.skillLive
  game.skillLive = false
  if (game.lanes[id]) {
    award(game, SCORE.unlit, "")
    return
  }
  game.lanes[id] = true
  if (skillNow && lit) {
    award(game, SCORE.skill, "SKILL SHOT")
    shout(game, "SKILL SHOT", 1.6)
    combo(game)
  } else if (lit) {
    award(game, SCORE.laneLit, "LANE " + letter + " LIT")
  } else {
    award(game, SCORE.lane, "LANE " + letter)
  }
  request(game, "sfx", { name: "lane" })
  // Keep the lamp on a lane still worth collecting, or a finished letter can
  // wall the skill shot off entirely.
  if (game.lanes[LANE_IDS[game.litLane]]) {
    for (var r = 0; r < LANE_IDS.length; r++) {
      if (!game.lanes[LANE_IDS[r]]) { game.litLane = r; break }
    }
  }
  var all = true
  for (var i = 0; i < LANE_IDS.length; i++) if (!game.lanes[LANE_IDS[i]]) all = false
  if (!all) return
  game.lanes = ({})
  game.lanesDone++
  if (game.multiplier < 6) game.multiplier++
  award(game, SCORE.data, "D-A-T-A COMPLETE")
  shout(game, "BONUS x" + game.multiplier, 1.4)
  progressGoal(game, "data", 1)
  // A full set relights the kickback, same as the classic table.
  if (!game.kickbackLit) {
    game.kickbackLit = true
    say(game, "KICKBACK LIT", "good")
    request(game, "kickbackOn", {})
  }
  if (game.multiplier >= 5 && game.lanesDone === 4) {
    game.extraBalls++
    say(game, "EXTRA BALL", "good")
  }
}

function handleEvent(game, ev) {
  if (game.state !== "play") {
    if (ev.tag === "drain") return
  }
  switch (ev.tag) {
  case "bumper":
    game.counters.bumper++
    award(game, game.missionActive ? SCORE.bumperLit : SCORE.bumper, "")
    progressGoal(game, "bumper", 1)
    // The pop's pitch climbs with the live combo chain -- the table audibly
    // heats up while a rally is running, same as the classic chimes.
    request(game, "sfx", { name: game.combo >= 4 ? "bumper3" : (game.combo >= 2 ? "bumper2" : "bumper") })
    break
  case "sling":
    award(game, SCORE.sling, "")
    request(game, "sfx", { name: "sling" })
    break
  case "spinner":
    // A fast pass spins the wheel more than once.
    var revs = Math.max(1, Math.round(Math.abs(ev.speed || 0) / 320))
    game.counters.spin += revs
    award(game, SCORE.spin * revs, "SPINNER x" + revs)
    progressGoal(game, "spin", revs)
    combo(game)
    break
  case "target":
    hitTarget(game, ev.id)
    break
  case "node":
    game.counters.node++
    award(game, SCORE.node, "NODE")
    progressGoal(game, "node", 1)
    combo(game)
    request(game, "sfx", { name: "node" })
    // Node hits fill the engine lights one at a time; a full engine steps
    // the bonus multiplier and lights the extra-ball outlane.
    if (!game.tilted) {
      game.engine++
      if (game.engine >= 3) {
        game.engine = 0
        if (game.multiplier < 6) game.multiplier++
        shout(game, "ENGINE BOOST — BONUS x" + game.multiplier, 1.4)
        say(game, "ENGINE LIT — BONUS x" + game.multiplier, "good")
        if (!game.xballLit) {
          game.xballLit = true
          say(game, "EXTRA BALL LIT", "good")
          request(game, "xballOn", {})
        }
      } else {
        say(game, "ENGINE " + game.engine + " / 3")
      }
    }
    break
  case "orbit":
    award(game, SCORE.orbit, "ORBIT")
    progressGoal(game, "orbit", 1)
    combo(game)
    break
  case "lane":
    hitLane(game, ev.id, (ev.sensor && ev.sensor.letter) || "")
    break
  case "rollover":
    award(game, SCORE.lane, "")
    break
  case "skill":
    // The arch crown pays like an orbit. The skill shot itself lives in the
    // lit top lane now, where the classic table puts it.
    award(game, SCORE.orbit, "ARCH")
    break
  case "rampLeftDone":
    game.counters.rampLeft++
    award(game, SCORE.rampLeft, "BOOST RAMP")
    progressGoal(game, "rampLeft", 1)
    combo(game)
    if (game.lastRamp === "right") award(game, 8000, "RAMP COMBO")
    game.lastRamp = "left"
    break
  case "rampRightDone":
    game.counters.rampRight++
    award(game, SCORE.rampRight, "UPLINK RAMP")
    progressGoal(game, "rampRight", 1)
    combo(game)
    if (game.lastRamp === "left") award(game, 8000, "RAMP COMBO")
    game.lastRamp = "right"
    break
  case "blackhole":
    game.counters.blackhole++
    if (!game.missionActive) {
      // The hole starts the mission, full stop. Gating it behind a completed
      // firewall bank meant a mission began about once every other game, and
      // since one completed mission is one rank, the nine-rank ladder was
      // unreachable in three balls -- seven ranks and seven missions of it
      // were content nobody would ever see. The bank still matters: it is what
      // picks the mission you are about to fly, and it pays for the privilege.
      launchMission(game)
    } else if (game.missionActive) {
      award(game, SCORE.blackhole, "BLACK HOLE")
      progressGoal(game, "blackhole", 1)
    } else {
      award(game, SCORE.blackhole, "BLACK HOLE")
    }
    combo(game)
    break
  case "wormhole":
    game.counters.wormhole++
    if (game.multiballActive) {
      award(game, SCORE.jackpot, "JACKPOT")
      shout(game, "JACKPOT", 1.8)
    } else {
      award(game, SCORE.wormhole, "WORMHOLE")
    }
    progressGoal(game, "wormhole", 1)
    combo(game)
    break
  case "railback":
    say(game, "RAMP REJECT", "bad")
    break
  case "kickback":
    // The lit kickback caught the ball in the left outlane and fired it back
    // out along the return slide. Once per lamp: it goes dark until relit.
    // Tilt kills the solenoid outright -- the event should not even arrive,
    // but a stale one must not consume the lamp.
    if (game.tilted) break
    award(game, SCORE.kickback, "KICKBACK")
    shout(game, "KICKBACK", 1.2)
    game.kickbackLit = false
    request(game, "kickbackOff", {})
    request(game, "sfx", { name: "kickback" })
    break
  case "xball":
    // Detection only -- the ball still drains. Lit by a full engine.
    if (!game.xballLit || game.tilted) break
    game.xballLit = false
    game.extraBalls++
    say(game, "EXTRA BALL", "good")
    shout(game, "EXTRA BALL", 1.8)
    request(game, "xballOff", {})
    request(game, "sfx", { name: "complete" })
    break
  case "autoplunge":
    // The uplink drops you back in the shooter lane; the table sends you out
    // again by itself. Say so, or the ball looks like it fired at random.
    say(game, "AUTO LAUNCH")
    request(game, "sfx", { name: "launch" })
    break
  case "drain":
    break
  }
}

// -------------------------------------------------------------------- clock

// Ball save: the first seconds of a fresh ball are on the house. A ball lost
// to a bad plunge or a first unlucky bounce comes straight back instead of
// costing the ball -- the same courtesy every modern machine extends, and the
// difference between a table that teaches and one that just punishes.
var BALL_SAVE_TIME = 8

function launched(game, charge) {
  game.state = "play"
  game.skillLive = true
  game.ballSaveLeft = BALL_SAVE_TIME
  // The lit lane re-draws on every launch, on a lane the set still needs --
  // that is the shot the plunge is trying to drop into.
  var open = []
  for (var i = 0; i < LANE_IDS.length; i++) if (!game.lanes[LANE_IDS[i]]) open.push(i)
  game.litLane = open.length ? open[Math.floor(Math.random() * open.length)] : 0
  say(game, "LAUNCH " + Math.round(charge * 100) + "%")
}

function ballSaveActive(game) {
  return !game.tilted && game.ballSaveLeft > 0
}

// Called by the overlay when the last ball drains while the save is lit. The
// state stays "play" -- the overlay re-serves and auto-launches; the clock
// keeps running so one drain cannot buy eight more seconds.
function ballSaved(game) {
  if (!ballSaveActive(game)) return false
  game.savesUsed++
  say(game, "BALL SAVED", "good")
  shout(game, "BALL SAVED", 1.6)
  request(game, "sfx", { name: "complete" })
  return true
}

function tick(game, dt) {
  if (game.bigTextLeft > 0) game.bigTextLeft = Math.max(0, game.bigTextLeft - dt)
  if (game.flash > 0) game.flash = Math.max(0, game.flash - dt * 2.2)
  if (game.comboLeft > 0) {
    game.comboLeft -= dt
    if (game.comboLeft <= 0) game.combo = 0
  }
  if (game.tilt > 0 && !game.tilted) game.tilt = Math.max(0, game.tilt - dt * 0.34)
  if (game.state !== "play") return
  game.ballAge += dt
  if (game.ballSaveLeft > 0) game.ballSaveLeft -= dt
  if (game.skillLive && game.ballAge > 6) game.skillLive = false
  if (game.missionActive && game.missionTimeLeft > 0) {
    game.missionTimeLeft -= dt
    if (game.missionTimeLeft <= 0) failMission(game, "OUT OF TIME")
  }
}

// A nudge is free until it is not: three hard shoves and the table goes dead
// for the rest of the ball, same as leaning on the real cabinet.
function nudge(game) {
  if (game.tilted || game.state !== "play") return false
  game.nudges++
  game.tilt = Math.min(1, game.tilt + 0.42)
  if (game.tilt >= 1) {
    game.tilted = true
    say(game, "TILT — FLIPPERS DEAD", "bad")
    shout(game, "TILT", 2.2)
    // Tilt kills the outlane solenoids too; the lamps themselves survive and
    // come back with the next ball.
    request(game, "kickbackOff", {})
    request(game, "xballOff", {})
    request(game, "sfx", { name: "tilt" })
    return true
  }
  if (game.tilt > 0.55) say(game, "TILT WARNING", "bad")
  return false
}

// ------------------------------------------------------------ ball lifecycle

// Lane letters and the firewall bank are collected progress, not per-ball
// state: both survive the drain. Wiping them every ball meant the missions
// that ask for a full set wanted it inside a single ball, and measured over
// fourteen games, SATELLITE RESCUE was started four times and finished none --
// which walled off the five missions and five ranks behind it.
function beginBall(game) {
  game.state = "ready"
  game.tilt = 0
  game.tilted = false
  game.ballAge = 0
  game.ballSaveLeft = 0
  game.skillLive = false
  game.combo = 0
  game.comboLeft = 0
  game.lastRamp = ""
  game.multiballActive = false
  // The firewall bank does NOT reset with the ball. Drop targets on a real
  // machine stay down until the bank falls, and resetting all three every ball
  // meant arming a mission took three target hits inside a single ball -- it
  // happened about once in a dozen games, which left eight of the nine
  // missions and most of the rank ladder as content nobody would ever see.
  say(game, "BALL " + game.ball + " — PULL THE PLUNGER")
  // The outlane solenoids are physical: tilt switches them off mid-ball, so
  // every new ball re-syncs them to the lamps the game still has lit.
  request(game, game.kickbackLit ? "kickbackOn" : "kickbackOff", {})
  request(game, game.xballLit ? "xballOn" : "xballOff", {})
}

function bonusValue(game) {
  var c = game.counters
  var base = 8000 + c.bumper * 150 + c.spin * 60 + (c.rampLeft + c.rampRight) * 1500
    + c.blackhole * 2500 + c.node * 800 + c.target * 400
  return Math.round(base * game.multiplier)
}

// Returns "next" when another ball is coming, "over" when that was the last.
function endBall(game) {
  // A tilted ball pays no bonus at all -- the classic table forfeits it.
  var bonus = game.tilted ? 0 : bonusValue(game)
  game.score += bonus
  if (game.tilted) say(game, "BONUS FORFEIT — TILT", "bad")
  else say(game, "BONUS x" + game.multiplier + "  +" + formatScore(bonus), "good")
  // The mission is NOT cancelled by the drain. A ball here lives some fifteen
  // seconds, and every mission past the first wants several shots, so
  // cancelling on the drain meant missions were started three times for every
  // one that finished and the ladder stopped dead at the fourth rank. The
  // clock, for the timed ones, stops by itself: tick() only counts down while
  // a ball is in play.
  game.multiplier = 1
  game.counters = ({ bumper: 0, spin: 0, rampLeft: 0, rampRight: 0, blackhole: 0, wormhole: 0, node: 0, target: 0 })
  if (game.extraBalls > 0) {
    game.extraBalls--
    say(game, "SHOOT AGAIN", "good")
    shout(game, "SHOOT AGAIN", 1.8)
    beginBall(game)
    return "next"
  }
  if (game.ball < game.ballsTotal) {
    game.ball++
    beginBall(game)
    if (game.missionActive) say(game, "MISSION STILL RUNNING — " + mission(game).name, "good")
    return "next"
  }
  game.state = "over"
  say(game, "GAME OVER — " + rankName(game), "bad")
  shout(game, "GAME OVER", 3.0)
  request(game, "sfx", { name: "over" })
  return "over"
}

// ---------------------------------------------------------------- shot lights

// Which shots the table is asking for right now, as { hintId: true }. The
// overlay paints a pulsing ring at each lit spot: the same trick a real
// machine uses to make nine missions readable at speed.
var HINT_FOR_GOAL = {
  target: ["target"], bank: ["target"], orbit: ["orbit"],
  rampLeft: ["rampLeft"], rampRight: ["rampRight"],
  data: ["data"], spin: ["spinner"], node: ["node"],
  blackhole: ["blackhole"], wormhole: ["wormhole"]
}

function shotHints(game) {
  var h = ({})
  if (game.state === "over" || game.tilted) return h
  if (game.skillLive) h.data = true     // the skill shot is the lit top lane
  // Lit outlane lamps are shots too: the player should be able to read off
  // the playfield that the kickback or the extra ball is live.
  if (game.kickbackLit) h.kickback = true
  if (game.xballLit) h.xball = true
  var i, ids
  if (game.missionActive) {
    var m = mission(game)
    for (i = 0; i < m.goals.length; i++) {
      var g = m.goals[i]
      if ((game.progress[g.key] || 0) >= g.count) continue
      ids = HINT_FOR_GOAL[g.key]
      if (ids) for (var k = 0; k < ids.length; k++) h[ids[k]] = true
    }
    // A jackpot shot outranks everything else while multiball runs.
    if (game.multiballActive) h.wormhole = true
  } else {
    // No mission live: the loop is knock the firewall down, shoot the hole.
    // The hole always launches, so it never goes dark.
    if (!bankState(game)) h.target = true
    h.blackhole = true
  }
  return h
}

// ------------------------------------------------------------------- HUD bits

function missionLines(game) {
  var m = mission(game)
  var out = []
  if (game.missionActive) {
    for (var i = 0; i < m.goals.length; i++) {
      var g = m.goals[i]
      var have = Math.min(g.count, game.progress[g.key] || 0)
      out.push({ label: g.label, have: have, need: g.count, done: have >= g.count })
    }
  } else {
    var down = 0
    for (var b = 0; b < 3; b++) if (game.bankDown[b]) down++
    out.push({ label: "FIREWALL BONUS", have: down, need: 3, done: game.missionArmed })
  }
  return out
}

function missionHeadline(game) {
  if (game.missionActive) return mission(game).name
  if (game.missionArmed) return "LIT: " + mission(game).name
  return "NEXT: " + mission(game).name
}

function missionHint(game) {
  // A ball on the plunger is the skill-shot moment; the classic display says
  // so while it waits.
  if (game.state === "ready") return "Skill shot: drop the plunge into the lit D-A-T-A lane"
  if (game.missionActive) return mission(game).brief
  // The hole always launches the mission. Dropping the bank first lights it
  // and pays a bonus, so the hint names the shot that works either way rather
  // than the one that used to be compulsory.
  if (game.missionArmed) return "Black hole is lit — shoot it"
  return "Shoot the black hole to launch"
}

// --------------------------------------------------------------- persistence

// The stats file is the one document this plugin reads that it did not
// necessarily write: any local process can garble it, and it outlives every
// upgrade. So nothing in it is trusted on the way in. Numbers are clamped to
// the range the game can actually produce -- a rank of 1e9 indexes past the
// ladder, a NaN score sorts the whole board into garbage, and both reach a
// text sink -- and the date is only kept if it has the exact shape this
// plugin writes. Anything else is the default, which is what a broken file
// should read as anyway. Callers hand the raw text through Safe.capDocument
// first, so an oversized file never reaches the parser at all.
var STATS_KEEP = 8
var SCORE_MAX = 1e12
var COUNT_MAX = 1e9

function statsNumber(value, min, max, fallback) {
  var n = Number(value)
  if (!isFinite(n)) return fallback
  n = Math.round(n)
  return n < min ? min : (n > max ? max : n)
}

function statsDate(value) {
  var d = String(value === undefined || value === null ? "" : value)
  return /^\d{4}-\d{2}-\d{2}$/.test(d) ? d : ""
}

function parseStats(raw) {
  var s = { best: [], games: 0, bestRank: 0, missions: 0 }
  if (!raw) return s
  try {
    var p = JSON.parse(raw)
    if (p && typeof p === "object") {
      if (Array.isArray(p.best)) {
        for (var i = 0; i < p.best.length && s.best.length < STATS_KEEP; i++) {
          var e = p.best[i]
          if (!e || typeof e !== "object") continue
          s.best.push({
            score: statsNumber(e.score, 0, SCORE_MAX, 0),
            rank: statsNumber(e.rank, 0, RANKS.length - 1, 0),
            date: statsDate(e.date)
          })
        }
        // A hand-edited file can be out of order; the board and highScore()
        // both read best[0] as the best run.
        s.best.sort(function (a, b) { return b.score - a.score })
      }
      s.games = statsNumber(p.games, 0, COUNT_MAX, 0)
      s.bestRank = statsNumber(p.bestRank, 0, RANKS.length - 1, 0)
      s.missions = statsNumber(p.missions, 0, COUNT_MAX, 0)
    }
  } catch (e) { /* a corrupt file is the same as no file */ }
  return s
}

function recordGame(stats, game, dateKey) {
  var s = { best: (stats.best || []).slice(), games: (stats.games || 0) + 1, bestRank: stats.bestRank || 0, missions: stats.missions || 0 }
  s.best.push({ score: game.score, rank: game.rank, date: statsDate(dateKey) })
  s.best.sort(function (a, b) { return b.score - a.score })
  s.best = s.best.slice(0, STATS_KEEP)
  s.bestRank = Math.max(s.bestRank, game.rank)
  s.missions += game.missionIndex
  return s
}

function highScore(stats) {
  return (stats.best && stats.best.length) ? stats.best[0].score : 0
}

function statsSummary(stats) {
  if (!stats.best || !stats.best.length) return "no games yet"
  return formatScore(highScore(stats)) + " · " + RANKS[Math.min(stats.bestRank, RANKS.length - 1)]
}

function persistCommand(path, stats) {
  return [
    "sh", "-c",
    'mkdir -p "$(dirname "$1")" && printf %s "$2" > "$1"',
    "sh", path, JSON.stringify(stats)
  ]
}

function formatScore(n) {
  var s = String(Math.round(n))
  var out = ""
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 === 0) out += ","
    out += s[i]
  }
  return out
}

function formatClock(secs) {
  var s = Math.max(0, Math.ceil(secs))
  var m = Math.floor(s / 60)
  var r = s % 60
  return m + ":" + (r < 10 ? "0" : "") + r
}
