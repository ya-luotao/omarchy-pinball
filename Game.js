// Game.js — rules, missions and scoring. Pure logic: it never touches QML, it
// only reads physics events and answers with score, messages and requests
// ("start multiball") that the overlay carries out.
//
// The structure is the original Space Cadet's: hit one of the three mission
// targets on the left wall to select a mission — the three targets offer the
// mission at your rank, one above, and two above — then shoot the launch
// ramp to accept it. Finishing a mission promotes you past every rank it
// covered. Nine ranks, cadet to fleet admiral.

var RANKS = [
  "CADET", "ENSIGN", "LIEUTENANT", "CAPTAIN", "LT COMMANDER",
  "COMMANDER", "COMMODORE", "ADMIRAL", "FLEET ADMIRAL"
]

var MISSIONS = [
  {
    id: "practice", name: "PRACTICE MISSION",
    brief: "Wake the attack bumpers up",
    goals: [{ key: "bumper", count: 6, label: "BUMPERS" }],
    award: 500000
  },
  {
    id: "launch", name: "LAUNCH TRAINING",
    brief: "One more climb of the launch ramp",
    goals: [{ key: "rampRight", count: 1, label: "LAUNCH" }],
    award: 600000
  },
  {
    id: "reentry", name: "REENTRY TRAINING",
    brief: "Two re-entry lane roll-overs",
    goals: [{ key: "reentry", count: 2, label: "RE-ENTRY" }],
    award: 750000
  },
  {
    id: "science", name: "SCIENCE MISSION",
    brief: "Three fuel targets",
    goals: [{ key: "node", count: 3, label: "FUEL" }],
    award: 900000
  },
  {
    id: "rescue", name: "RESCUE MISSION",
    brief: "Spell DATA, then find the wormhole",
    goals: [{ key: "data", count: 1, label: "D-A-T-A" }, { key: "wormhole", count: 1, label: "WORMHOLE" }],
    award: 1000000
  },
  {
    id: "satellite", name: "SATELLITE RESCUE",
    brief: "Two trips into the black hole",
    goals: [{ key: "blackhole", count: 2, label: "BLACK HOLE" }],
    award: 1250000
  },
  {
    id: "recon", name: "RECONNAISSANCE",
    brief: "Three full orbits of the arch",
    goals: [{ key: "orbit", count: 3, label: "ORBIT" }],
    award: 1500000
  },
  {
    id: "timewarp", name: "TIME WARP",
    brief: "Two hyperspace jumps before the clock dies",
    goals: [{ key: "hyperspace", count: 2, label: "HYPERSPACE" }],
    award: 1750000, time: 120
  },
  {
    id: "alien", name: "ALIEN MENACE",
    brief: "Two gravity wells and a wormhole, two balls",
    goals: [{ key: "gravitywell", count: 2, label: "GRAVITY" }, { key: "wormhole", count: 1, label: "WORMHOLE" }],
    award: 2500000, multiball: 2
  }
]

var SCORE = {
  bumper: 1000, sling: 500, rollover: 2000, lane: 5000, laneLit: 15000,
  skill: 50000, data: 100000, mtarget: 25000, node: 10000,
  rampEntry: 10000, rampDone: 50000, blackhole: 40000, gravitywell: 25000,
  wormhole: 30000, jackpot: 100000, kicker: 5000, hyperspace: 25000,
  orbit: 20000, unlit: 500
}

var DATA_LETTERS = ["D", "A", "T", "A"]
var LANE_IDS = ["laneD", "laneA1", "laneT", "laneA2"]
var MULT_MAX = 4              // the original's multiplier ladder tops out at 4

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
    // the flipper keys walk the lamp, a pass through the lit lane pays more,
    // and landing the plunge in it is the skill shot.
    litLane: 0,
    missionIndex: 0,          // missions below this are done
    selected: 0,              // the mission the targets are offering
    missionArmed: false,      // a target lit it; the ramp accepts it
    missionActive: false,
    missionTimeLeft: 0,
    progress: ({}),           // goal key -> count, for the active mission
    counters: ({ bumper: 0, rampRight: 0, reentry: 0, blackhole: 0, wormhole: 0, node: 0, mtarget: 0, hyperspace: 0, gravitywell: 0, orbit: 0 }),
    ballAge: 0,
    ballSaveLeft: 0,          // seconds of ball save left on this ball
    savesUsed: 0,
    skillLive: false,
    jackpotLive: false,
    multiballActive: false,
    // Hyperspace is a four-lamp ladder, same as the original: score, jackpot,
    // ball save, extra ball — then it resets and starts climbing again.
    hyper: 0,
    xballLit: false,
    fuel: 0,
    // The wormholes only swallow while lit: a mission asking for one, a
    // multiball jackpot window, or a dozen seconds after a DATA set. Dark,
    // the ball rolls past the portal and on down the side.
    wormholeTimer: 0,
    wormholesLit: false,
    messages: [],
    requests: [],
    flash: 0, bigText: "", bigTextLeft: 0,
    seed: 0
  }
}

function mission(game) { return MISSIONS[Math.min(game.selected, MISSIONS.length - 1)] }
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

// The multiplier multiplies everything, same as the original's ScoreMultiplier.
function award(game, points, label) {
  if (game.tilted) return 0
  var total = Math.round(points * game.multiplier)
  game.score += total
  if (label) say(game, label + "  +" + formatScore(total))
  return total
}

// A shot inside two and a half seconds of the last one keeps the chain alive.
function combo(game) {
  if (game.tilted) return
  game.comboLeft = 2.5
  game.combo++
  if (game.combo >= 3) {
    var bonus = game.combo * 5000
    game.score += bonus
    say(game, "COMBO x" + game.combo + "  +" + formatScore(bonus), "good")
  }
}

// The wormhole lamps follow game state; emit the switch only on a change so
// the overlay is not toggling sensors every frame.
function syncWormholes(game) {
  var lit = !game.tilted && (
    game.multiballActive ||
    game.wormholeTimer > 0 ||
    (game.missionActive && (function () {
      var m = mission(game)
      for (var i = 0; i < m.goals.length; i++) {
        var g = m.goals[i]
        if (g.key === "wormhole" && (game.progress[g.key] || 0) < g.count) return true
      }
      return false
    })()))
  if (lit === game.wormholesLit) return
  game.wormholesLit = lit
  request(game, lit ? "wormholeOn" : "wormholeOff", {})
  if (lit) say(game, "WORMHOLE LIT", "good")
}

function stepMultiplier(game, why) {
  if (game.multiplier < MULT_MAX) {
    game.multiplier++
    shout(game, "BONUS x" + game.multiplier, 1.4)
    say(game, why + " — BONUS x" + game.multiplier, "good")
  } else {
    award(game, SCORE.data, why)
  }
}

// ------------------------------------------------------------------ missions

function goalDone(game, m) {
  for (var i = 0; i < m.goals.length; i++) {
    var g = m.goals[i]
    if ((game.progress[g.key] || 0) < g.count) return false
  }
  return true
}

// A mission target offers a mission: sel1 the one at your rank, sel2 the one
// above, sel3 two above — the original's three-level selection. The harder
// the mission you accept, the more ranks it promotes you through.
function selectMission(game, idx) {
  if (game.missionActive) return
  var offer = Math.min(game.missionIndex + idx, MISSIONS.length - 1)
  game.selected = offer
  game.missionArmed = true
  say(game, "SELECTED: " + MISSIONS[offer].name, "good")
  say(game, "SHOOT LAUNCH RAMP TO ACCEPT")
  shout(game, "MISSION SELECTED", 1.6)
  request(game, "sfx", { name: "arm" })
}

function launchMission(game) {
  var m = mission(game)
  game.missionArmed = false
  game.missionActive = true
  game.progress = ({})
  game.missionTimeLeft = m.time || 0
  say(game, "ACCEPTED: " + m.name, "good")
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
  award(game, m.award, "MISSION COMPLETE")
  // The mission promotes past every rank it covered: accepting a mission two
  // levels up and finishing it skips both rungs, same as the original.
  var done = game.selected + 1
  if (done > game.missionIndex) {
    game.missionIndex = done
    game.rank = Math.min(game.missionIndex, RANKS.length - 1)
  }
  game.selected = Math.min(game.missionIndex, MISSIONS.length - 1)
  shout(game, "PROMOTED — " + rankName(game), 2.6)
  say(game, "RANK: " + rankName(game), "good")
  game.flash = 1
  request(game, "sfx", { name: "complete" })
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
  award(game, SCORE.data, "D-A-T-A COMPLETE")
  stepMultiplier(game, "D-A-T-A")
  // A full set lights the wormholes for a while, same as the classic table.
  game.wormholeTimer = 12
  progressGoal(game, "data", 1)
}

// Hyperspace's four-lamp ladder: score, jackpot, ball save, extra ball.
function hitHyperspace(game) {
  game.counters.hyperspace++
  progressGoal(game, "hyperspace", 1)
  combo(game)
  var step = game.hyper
  game.hyper = (game.hyper + 1) % 4
  if (step === 0) {
    award(game, SCORE.hyperspace, "HYPERSPACE")
  } else if (step === 1) {
    award(game, SCORE.jackpot, "HYPERSPACE JACKPOT")
    shout(game, "JACKPOT", 1.6)
  } else if (step === 2) {
    game.ballSaveLeft = Math.max(game.ballSaveLeft, BALL_SAVE_TIME)
    award(game, SCORE.hyperspace, "BALL SAVE LIT")
    shout(game, "BALL SAVE", 1.4)
  } else {
    if (!game.xballLit) {
      game.xballLit = true
      say(game, "EXTRA BALL LIT", "good")
      request(game, "xballOn", {})
    }
    award(game, SCORE.hyperspace, "HYPERSPACE")
  }
  request(game, "sfx", { name: "eject" })
}

function handleEvent(game, ev) {
  if (game.state !== "play") {
    if (ev.tag === "drain") return
  }
  switch (ev.tag) {
  case "bumper":
    game.counters.bumper++
    award(game, SCORE.bumper, "")
    progressGoal(game, "bumper", 1)
    // The pop's pitch climbs with the live combo chain -- the table audibly
    // heats up while a rally is running, same as the classic chimes.
    request(game, "sfx", { name: game.combo >= 4 ? "bumper3" : (game.combo >= 2 ? "bumper2" : "bumper") })
    break
  case "sling":
    award(game, SCORE.sling, "")
    request(game, "sfx", { name: "sling" })
    break
  case "mtarget":
    game.counters.mtarget++
    award(game, SCORE.mtarget, "MISSION TARGET")
    combo(game)
    request(game, "sfx", { name: "target" })
    if (!game.missionActive) {
      var idx = ev.id === "sel1" ? 0 : (ev.id === "sel2" ? 1 : 2)
      selectMission(game, idx)
    }
    break
  case "node":
    game.counters.node++
    award(game, SCORE.node, "FUEL")
    progressGoal(game, "node", 1)
    combo(game)
    request(game, "sfx", { name: "node" })
    // Three fuel targets step the bonus multiplier, same as the original's
    // top-target ladder.
    if (!game.tilted) {
      game.fuel++
      if (game.fuel >= 3) {
        game.fuel = 0
        stepMultiplier(game, "FUEL FULL")
      } else {
        say(game, "FUEL " + game.fuel + " / 3")
      }
    }
    break
  case "orbit":
    game.counters.orbit++
    award(game, SCORE.orbit, "ORBIT")
    progressGoal(game, "orbit", 1)
    combo(game)
    break
  case "lane":
    hitLane(game, ev.id, (ev.sensor && ev.sensor.letter) || "")
    break
  case "rollover":
    game.counters.reentry++
    award(game, SCORE.rollover, "RE-ENTRY")
    progressGoal(game, "reentry", 1)
    break
  case "skill":
    // The arch crown pays like an orbit. The skill shot itself lives in the
    // lit top lane now, where the classic table puts it.
    award(game, SCORE.orbit, "ARCH")
    break
  case "rampRight":
    award(game, SCORE.rampEntry, "")
    break
  case "rampRightDone":
    game.counters.rampRight++
    award(game, SCORE.rampDone, "LAUNCH RAMP")
    combo(game)
    // The ramp accepts the selected mission, full stop -- that is what the
    // ramp is for on the classic table.
    if (game.missionArmed && !game.missionActive) launchMission(game)
    else progressGoal(game, "rampRight", 1)
    break
  case "blackhole":
    game.counters.blackhole++
    award(game, SCORE.blackhole, "BLACK HOLE")
    progressGoal(game, "blackhole", 1)
    combo(game)
    break
  case "gravitywell":
    game.counters.gravitywell++
    award(game, SCORE.gravitywell, "GRAVITY WELL")
    progressGoal(game, "gravitywell", 1)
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
  case "hyperspace":
    hitHyperspace(game)
    break
  case "kicker":
    award(game, SCORE.kicker, "KICKER")
    break
  case "railback":
    say(game, "RAMP REJECT", "bad")
    break
  case "xball":
    // Detection only -- the ball still drains. Lit by the fourth hyperspace
    // lamp, same as the classic table's extra-ball light.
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
  syncWormholes(game)
}

// -------------------------------------------------------------------- clock

// Ball save: the first seconds of a fresh ball are on the house.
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
  if (game.wormholeTimer > 0) game.wormholeTimer -= dt
  if (game.missionActive && game.missionTimeLeft > 0) {
    game.missionTimeLeft -= dt
    if (game.missionTimeLeft <= 0) failMission(game, "OUT OF TIME")
  }
  syncWormholes(game)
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
    request(game, "xballOff", {})
    request(game, "sfx", { name: "tilt" })
    syncWormholes(game)
    return true
  }
  if (game.tilt > 0.55) say(game, "TILT WARNING", "bad")
  return false
}

// ------------------------------------------------------------ ball lifecycle

// Lane letters survive the drain: they are collected progress, not per-ball
// state. The mission survives the drain too -- every mission past the first
// wants several shots, and measured, cancelling on the drain meant missions
// were started three times for every one that finished.
function beginBall(game) {
  game.state = "ready"
  game.tilt = 0
  game.tilted = false
  game.ballAge = 0
  game.ballSaveLeft = 0
  game.skillLive = false
  game.combo = 0
  game.comboLeft = 0
  game.multiballActive = false
  say(game, "BALL " + game.ball + " — PULL THE PLUNGER")
  // The outlane lamp is physical: tilt switches it off mid-ball, so every
  // new ball re-syncs it to the state the game still has lit.
  request(game, game.xballLit ? "xballOn" : "xballOff", {})
  syncWormholes(game)
}

function bonusValue(game) {
  var c = game.counters
  var base = 50000 + c.bumper * 3000 + c.rampRight * 25000 + c.reentry * 8000
    + c.blackhole * 20000 + c.wormhole * 15000 + c.node * 8000 + c.mtarget * 12000
    + c.orbit * 15000 + c.hyperspace * 18000 + c.gravitywell * 16000
  return Math.round(base * game.multiplier)
}

// Returns "next" when another ball is coming, "over" when that was the last.
function endBall(game) {
  // A tilted ball pays no bonus at all -- the classic table forfeits it.
  var bonus = game.tilted ? 0 : bonusValue(game)
  game.score += bonus
  if (game.tilted) say(game, "BONUS FORFEIT — TILT", "bad")
  else say(game, "BONUS x" + game.multiplier + "  +" + formatScore(bonus), "good")
  game.multiplier = 1
  game.hyper = 0
  game.counters = ({ bumper: 0, rampRight: 0, reentry: 0, blackhole: 0, wormhole: 0, node: 0, mtarget: 0, hyperspace: 0, gravitywell: 0, orbit: 0 })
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
  mtarget: ["target"], orbit: ["orbit"],
  rampRight: ["rampRight"], reentry: ["reentry"],
  data: ["data"], node: ["node"], bumper: ["data"],
  blackhole: ["blackhole"], wormhole: ["wormhole"],
  hyperspace: ["hyperspace"], gravitywell: ["gravitywell"]
}

function shotHints(game) {
  var h = ({})
  if (game.state === "over" || game.tilted) return h
  if (game.skillLive) h.data = true     // the skill shot is the lit top lane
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
  } else if (game.missionArmed) {
    h.rampRight = true                  // the ramp accepts
  } else {
    h.target = true                     // the targets select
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
    out.push({ label: "RANK PROGRESS", have: game.missionIndex, need: 9, done: false })
  }
  return out
}

function missionHeadline(game) {
  if (game.missionActive) return mission(game).name
  if (game.missionArmed) return "ACCEPT: " + mission(game).name
  return "NEXT: " + MISSIONS[Math.min(game.missionIndex, MISSIONS.length - 1)].name
}

function missionHint(game) {
  // A ball on the plunger is the skill-shot moment; the classic display says
  // so while it waits.
  if (game.state === "ready") return "Skill shot: drop the plunge into the lit D-A-T-A lane"
  if (game.missionActive) return mission(game).brief
  if (game.missionArmed) return "Shoot the launch ramp to accept"
  return "Hit a mission target to select"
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
