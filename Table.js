// Table.js — the playfield itself: every wall, rubber, target and ramp, in
// table units (560 x 800, y down). Physics and renderer read the same list,
// so what you see is exactly what the ball hits.
//
// The layout follows the original Space Cadet table, measured off a full-table
// reference shot (reference/notes.md): hyperspace kickout top-left, four
// rollover lanes under the arch, three attack bumpers, the black-hole kickout
// below them, the wormhole ramp down the left side, three mission targets on
// the left wall, the gravity well dead centre, fuel targets and a kicker on
// the right, the launch ramp climbing the right wall, and the classic wide
// flipper gap at the bottom.

var W = 560
var H = 800
var BALL_R = 11
var DRAIN_Y = 776

var LEFT_X = 16           // inner face of the left wall
var RIGHT_X = 544         // inner face of the right wall
var LANE_X = 508          // shooter-lane divider
// The playfield is what is left of the cabinet once the shooter lane has taken
// its strip, and everything at the bottom is laid out symmetrically about its
// centre. It has to be: an off-centre pair of flippers gives one outlane a
// wider catchment than the other, and that side quietly eats most of the game.
var PLAY_CX = (LEFT_X + LANE_X) / 2
var ARCH_CX = 280
var ARCH_CY = 152
var ARCH_RX = 264
var ARCH_RY = 120

function seg(x1, y1, x2, y2, opts) {
  var c = { type: "seg", x1: x1, y1: y1, x2: x2, y2: y2, w: 0, e: 0.42, f: 0.03, kind: "wall", flash: 0 }
  if (opts) for (var k in opts) c[k] = opts[k]
  return c
}

function circle(x, y, r, opts) {
  var c = { type: "circle", x: x, y: y, r: r, e: 0.6, f: 0.02, kind: "post", flash: 0 }
  if (opts) for (var k in opts) c[k] = opts[k]
  return c
}

function sensorCircle(id, x, y, r, opts) {
  var s = { id: id, shape: "circle", x: x, y: y, r: r, flash: 0, active: true }
  if (opts) for (var k in opts) s[k] = opts[k]
  return s
}

function sensorSeg(id, x1, y1, x2, y2, opts) {
  var s = { id: id, shape: "seg", x1: x1, y1: y1, x2: x2, y2: y2, w: 5, flash: 0, active: true }
  if (opts) for (var k in opts) s[k] = opts[k]
  return s
}

// An ellipse arc as a polyline of segments; the arch and the orbit guide are
// both drawn and collided as the same points.
function arcPoints(cx, cy, rx, ry, degFrom, degTo, steps) {
  var pts = []
  for (var i = 0; i <= steps; i++) {
    var a = (degFrom + (degTo - degFrom) * (i / steps)) * Math.PI / 180
    pts.push([cx + rx * Math.cos(a), cy - ry * Math.sin(a)])
  }
  return pts
}

function polylineColliders(pts, opts) {
  var out = []
  for (var i = 0; i + 1 < pts.length; i++)
    out.push(seg(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1], opts))
  return out
}

// Mirror about the playfield centre, not the cabinet centre.
function mir(x) { return PLAY_CX * 2 - x }

function build() {
  var colliders = []
  var sensors = []
  var polys = []        // render-only polyline hints, {pts, kind}
  var decals = []       // render-only decorations, {kind, ...}

  function add(c) { colliders.push(c); return c }
  function addPoly(pts, opts, kind) {
    var segs = polylineColliders(pts, opts)
    for (var i = 0; i < segs.length; i++) colliders.push(segs[i])
    polys.push({ pts: pts, kind: kind || (opts && opts.kind) || "wall" })
    return segs
  }

  // ---- outer shell ------------------------------------------------------
  var arch = arcPoints(ARCH_CX, ARCH_CY, ARCH_RX, ARCH_RY, 180, 0, 40)
  addPoly(arch, { kind: "wall", e: 0.4, f: 0.02 }, "wall")
  decals.push({ kind: "archdots", cx: ARCH_CX, cy: ARCH_CY,
                rx: ARCH_RX - 7, ry: ARCH_RY - 7, from: 176, to: 4, n: 21 })
  add(seg(LEFT_X, ARCH_CY, LEFT_X, 600, { kind: "wall", e: 0.4 }))
  add(seg(RIGHT_X, ARCH_CY, RIGHT_X, 752, { kind: "wall", e: 0.4 }))

  // Orbit guide: the inner wall of the lane that runs around the arch. It
  // stops short on both ends so the orbit spills out on the left and takes
  // the shooter lane's feed on the right.
  var orbit = arcPoints(ARCH_CX, ARCH_CY, 212, 82, 166, 10, 30)
  addPoly(orbit, { kind: "guide", e: 0.45, f: 0.02 }, "guide")

  // ---- shooter lane -----------------------------------------------------
  add(seg(LANE_X, 210, LANE_X, 745, { kind: "wall", w: 2, e: 0.35 }))
  // One-way gate at the mouth: a launched ball rides straight up through it,
  // and anything coming back down the arch lands on top and rolls off its low
  // left end into the playfield.
  add(seg(LANE_X, 204, RIGHT_X, 180, {
    kind: "gate", gate: true, gnx: -0.526, gny: -0.850, e: 0.15, f: 0.02
  }))
  // ...and the return lane it rolls off into, aimed at the top lanes.
  addPoly([[LANE_X, 204], [380, 240]], { kind: "guide", e: 0.4, f: 0.02 }, "guide")
  var plungerShelf = add(seg(LANE_X + 3, 720, RIGHT_X, 720, { kind: "plunger", e: 0.12, f: 0.3 }))

  // ---- hyperspace kickout (top left) -------------------------------------
  // The corner saucer sits where the orbit's left spill lands after the wall
  // bounce: a ball that rounds the arch and drops off the guide's end falls
  // into it. It fires the ball down into the bumper cluster. Four lamps
  // beside it track hyperspace progress.
  // Sized like a saucer, not a pinhole. A circle sensor catches when the
  // ball's centre comes inside its radius -- the ball's own radius does not
  // help -- so at 15 this was the smallest target on the table, and the orbit
  // spill fell past it far more often than into it: nine balls in a hundred,
  // where Time Warp asks for two jumps. The speed gate does the same work here
  // as at the gravity well: wide mouth, slow lip.
  var hyperspace = sensorCircle("hyperspace", 72, 190, 26, {
    tag: "hyperspace", maxSpeed: 1500, visR: 17,
    hole: { id: "hyperspace", x: 72, y: 190, holdTime: 0.8, ejectVx: 880, ejectVy: -180 }
  })
  sensors.push(hyperspace)
  decals.push({ kind: "hyperspace", x: 72, y: 190, r: 24 })

  // ---- four rollover lanes in the orbit band ------------------------------
  // The lane bank hangs between the arch and the orbit guide, in the ball's
  // path. The dividers are render-only: collision stubs here were measured to
  // park orbiting balls on their tips (unstick storm, no orbit traffic), so
  // the posts are drawn and the sensors do the work -- an orbiting ball rides
  // high and skips them, a stalled plunge drops through and collects.
  var laneXs = [202, 230, 258, 286]
  for (var d = 0; d <= 4; d++)
    decals.push({ kind: "lanepost", x: 188 + d * 28, y0: 44, y1: 72 })
  var lanes = [
    sensorCircle("laneD", laneXs[0], 58, 10, { tag: "lane", letter: "D" }),
    sensorCircle("laneA1", laneXs[1], 58, 10, { tag: "lane", letter: "A" }),
    sensorCircle("laneT", laneXs[2], 58, 10, { tag: "lane", letter: "T" }),
    sensorCircle("laneA2", laneXs[3], 58, 10, { tag: "lane", letter: "A" })
  ]
  for (var i = 0; i < lanes.length; i++) sensors.push(lanes[i])

  // ---- attack bumpers -----------------------------------------------------
  // Spaced so the ball just threads between them -- the original's triangle
  // leaves exactly one ball width between each pair.
  // Four of them, the way the original has four: its Practice Mission counts
  // down on bump1 through bump4, and we had been playing with three. The
  // fourth sits up and left of the triangle, where a post used to stand -- a
  // post that was ours, not the original's, and the last thing that stretch of
  // the playfield needed was another thing that only deflects.
  var bumpers = [
    add(circle(215, 168, 25, { kind: "bumper", e: 0.9, pop: 1750, scatter: 260, tag: "bumper", id: "bump1" })),
    add(circle(310, 160, 25, { kind: "bumper", e: 0.9, pop: 1750, scatter: 260, tag: "bumper", id: "bump2" })),
    add(circle(262, 224, 25, { kind: "bumper", e: 0.9, pop: 1750, scatter: 260, tag: "bumper", id: "bump3" })),
    add(circle(140, 150, 25, { kind: "bumper", e: 0.9, pop: 1750, scatter: 260, tag: "bumper", id: "bump4" }))
  ]

  // ---- black hole kickout (below the bumpers) -----------------------------
  // The kickout fires up-left over the left bumper, back into open play.
  // Straight up was measured to be a loop: into the lower bumper, popped back
  // down, into the hole again, forever.
  var blackhole = sensorCircle("blackhole", 260, 285, 15, {
    tag: "blackhole", visR: 15,
    hole: { id: "blackhole", x: 260, y: 285, holdTime: 1.0, ejectVx: -300, ejectVy: -1350 }
  })
  sensors.push(blackhole)
  decals.push({ kind: "blackhole", x: 260, y: 285, r: 22 })

  // ---- gravity well (dead centre) -----------------------------------------
  // The big galaxy spiral is not just art: a slow ball that wanders in is
  // caught and flung back out, same as the original's gravity well kickout.
  // The well is drawn as wide as the original's galaxy (r 67) but was only
  // catching within 15 of dead centre, so the middle of the table -- the very
  // place every popped bumper ball falls through -- had nothing in it. Now the
  // mouth is the size it looks, and a speed gate keeps it honest: a ball
  // crossing fast skips the lip, a ball wandering down the centre is caught.
  // It fires up and to the right, not straight up. Straight up from dead
  // centre is a cannon aimed at the drain: the ball rose, fell down the same
  // line it left on, and the well itself became the table's deadliest shot.
  // Player tweak: the mouth is narrowed from 40 to 13, a third of the
  // reach. The drawn galaxy is unchanged; only balls nearly dead-centre and
  // under the speed gate drop in now, so the middle of the table no longer
  // eats every pass. (With a slower table -- see SPEED_SCALE -- most balls
  // cruise under the gate, and the wide mouth swallowed them all.)
  var gravitywell = sensorCircle("gravitywell", 241, 512, 13, {
    tag: "gravitywell", maxSpeed: 1450, visR: 19,
    hole: { id: "gravitywell", x: 241, y: 512, holdTime: 0.9, ejectVx: 200, ejectVy: -980 }
  })
  sensors.push(gravitywell)
  decals.push({ kind: "gravitywell", x: 241, y: 512, r: 92 })

  // ---- wormhole (left) ----------------------------------------------------
  // The purple structure on the left. The portal only swallows when the
  // wormhole is lit (a mission goal, multiball, or a while after a DATA set);
  // dark, the ball rolls on down the side into the re-entry kicker, the way
  // the original's ramp returns an unlit ball to play. Lit, it teleports the
  // ball across the table. Each exit fires the ball into open play, not into
  // a drain, and never onto another saucer's rim -- a wormhole->kicker->
  // wormhole loop once kept a ball off the floor for good.
  var wormholeL = sensorCircle("wormholeL", 64, 336, 14, {
    tag: "wormhole", active: false,
    hole: { id: "wormholeL", x: 64, y: 336, holdTime: 0.9, ejectX: 424, ejectY: 474, ejectVx: -220, ejectVy: 80 }
  })
  var wormholeR = sensorCircle("wormholeR", 472, 478, 13, {
    tag: "wormhole", active: false,
    hole: { id: "wormholeR", x: 472, y: 478, holdTime: 0.9, ejectX: 130, ejectY: 400, ejectVx: 140, ejectVy: 480 }
  })
  sensors.push(wormholeL)
  sensors.push(wormholeR)
  // The raised mass is traced along the edge that was actually built above,
  // not drawn as a rectangle beside it. A square slab with the real edge
  // running diagonally across it read as two unrelated things in the same
  // place, and told the player the wrong story about where the ball can go.
  decals.push({
    kind: "wormhole",
    pts: [[20, 246], [112, 238], [140, 250], [174, 268], [168, 336],
          [162, 392], [138, 428], [96, 440], [20, 440]],
    ramp: [[168, 280], [140, 300], [110, 318], [80, 330]],
    portal: { x: 64, y: 336, r: 21 }
  })

  // ---- the wormhole platform's edge ---------------------------------------
  // The original's purple mass is a raised structure, and it fills the whole
  // left-middle of the table. Ours was drawn and not built: a decal the ball
  // flew straight through, leaving the biggest quarter of the playfield as
  // open air. Plotted, the trajectories showed it -- long ballistic lines
  // across an empty middle, ending in the drain.
  //
  // So the platform has an edge now. It keeps balls descending over the
  // bumpers out on the right where the flippers can still reach them, and it
  // catches what the mission targets throw back: those rebounds were 60%
  // fatal because nothing stood between a target on the left wall and the
  // middle drain. The edge stops at y 392 on purpose -- below it is the mouth
  // a flipper shot comes in through, and a wall run all the way down would
  // make the mission targets, and with them the whole mission chain,
  // unreachable.
  addPoly([[138, 250], [174, 268], [162, 392]], { kind: "wall", e: 0.42, f: 0.03 }, "wall")

  // ---- mission targets (left wall standups) -------------------------------
  // Three standups, one per mission level: hit one to select that mission,
  // then shoot the launch ramp to accept it. They stand back up after every
  // hit -- they are selectors, not a bank.
  add(seg(26, 340, 26, 430, { kind: "wall", e: 0.35 }))
  // Angled, the way they sit on the original's platform, and not by eye: three
  // flat vertical faces here bounced the ball straight back the way it came,
  // it crossed the channel, hit the platform edge, and came back -- a
  // resonance that racked up 730 target hits in a hundred balls, eight a ball,
  // spamming mission selection with a rattle. Tilted, the same rebound leaves
  // up and to the right, into the playfield, and the ball moves on.
  var targets = []
  for (var t = 0; t < 3; t++) {
    var y0 = 352 + t * 30
    targets.push(add(seg(50, y0 + 16, 32, y0, {
      kind: "mtarget", w: 4, e: 0.45, tag: "mtarget", id: "sel" + (t + 1)
    })))
  }

  // ---- fuel targets and the right return rail ------------------------------
  // The original carries its fuel targets inside a lane on the right, with a
  // long rail below them that takes anything descending on that side down to
  // the inlane. Ours were two bare left-facing walls standing in the open, in
  // the middle of the descent corridor, and the measurement was brutal: 93% of
  // their hits were falling balls, flung back across the centre at 1280 units
  // a second, and 87% of those drained. Two standups were killing the table.
  //
  // So the targets are the head of the rail now, angled along it. A falling
  // ball glances off down the right side and is handed to the inlane; a
  // flipper shot rising from below-left still lands on their face and scores.
  // Set down and out from the ramp mouth above them. Angling the targets fixed
  // what they did to a falling ball but put their upper end in the corridor a
  // left-flipper ramp shot rises through, and the chart showed it: the launch
  // ramp went from reachable one swing in five to one in eleven. The ramp is
  // how a mission is accepted, so a target bank that shadows it costs the
  // whole rank ladder.
  // One unbroken chain from the shooter-lane wall down to the inlane mouth,
  // with the two targets sitting in it as its middle links. Built as separate
  // pieces with gaps between them it was worse than useless: the gap between
  // the upper guide and the target narrowed to fourteen units, under a ball's
  // width, and the ball wedged there and stopped -- one dead pocket accounted
  // for thirteen and a half thousand of the fourteen thousand low-speed
  // samples in eighty balls. The slopes flatten as it descends and never
  // reverse, so there is no vertex anywhere for a ball to sit in.
  var nodes = [
    add(seg(468, 400, 446, 428, { kind: "node", w: 4, e: 0.62, tag: "node", id: "node1" })),
    add(seg(446, 428, 428, 458, { kind: "node", w: 4, e: 0.62, tag: "node", id: "node2" }))
  ]
  // A stub off the shooter-lane wall, and then a deliberate gap of thirty-odd
  // units before the targets begin -- wider than a ball, so a ball can go
  // through it. Run unbroken to the wall, the chain sealed the right outlane's
  // whole overhead catchment and not one ball in seventy-two ever went down
  // it. An outlane that never drains is as wrong as one that eats everything,
  // and the extra ball is collected down that lane: seal it and the light can
  // never be cashed.
  addPoly([[508, 362], [496, 372]], { kind: "guide", e: 0.4, f: 0.03 }, "guide")
  // The foot drops the ball at x 428 -- inside the inlane mouth (414..456) and
  // clear of the slingshot's wall, so the return is a lane feed and not a
  // slingshot kick. It stops left of the divider's top on purpose: a rail that
  // ends right of it hands every ball to the outlane instead.
  addPoly([[428, 458], [424, 516]], { kind: "guide", e: 0.4, f: 0.03 }, "guide")

  // ---- re-entry kicker (left) ----------------------------------------------
  // The catch-and-fire saucer under the wormhole structure. Always live: a
  // ball that drops in is thrown across into play.
  var kickerL = sensorCircle("kickerL", 84, 452, 14, {
    tag: "kicker",
    hole: { id: "kickerL", x: 84, y: 452, holdTime: 0.6, ejectVx: 300, ejectVy: -1150 }
  })
  sensors.push(kickerL)

  // ---- left return chain ---------------------------------------------------
  // The mirror of the right's, and for the same reason: balls coming down the
  // left wall rode it all the way into the outlane, which took four times the
  // share the right one did. An off-centre catchment is the thing this table
  // is laid out symmetrically to avoid -- one side quietly eating most of the
  // game. Same shape as the right: a stub on the wall, a gap wider than a ball
  // so the outlane still gets its share, then a guide into the inlane mouth.
  addPoly([[LEFT_X, 430], [28, 440]], { kind: "guide", e: 0.4, f: 0.03 }, "guide")
  addPoly([[56, 468], [72, 524]], { kind: "guide", e: 0.4, f: 0.03 }, "guide")

  // ---- bottom, both sides -------------------------------------------------
  // Built once and mirrored, so the two outlanes are the same shot.
  function bottom(sx) {
    function X(x) { return sx > 0 ? x : mir(x) }
    function poly(pts, opts, kind) {
      var out = []
      for (var i = 0; i < pts.length; i++) out.push([X(pts[i][0]), pts[i][1]])
      return addPoly(out, opts, kind)
    }
    // Cabinet wall down toward the drain. It stops at y 700, short of the
    // divider's foot: measured, a wall that runs the whole way pinches the
    // outlane shut below the ball's width, and outlane balls wedge into a
    // pocket at the pinch instead of draining.
    poly([[LEFT_X, 600], [32, 672], [38, 700]], { kind: "wall", e: 0.4 }, "wall")
    // Divider: outlane outside the tip, inlane inside it. It keeps a ball's
    // width plus rubber from the wall all the way down. The inlane side runs
    // down to the flipper's pivot and hands the ball onto the bat -- a lane
    // that ends short of the flipper pours the ball into the drain instead.
    // It must also clear the slingshot's leg: a guide that runs into the leg
    // wedges the ball into a pocket it never leaves.
    poly([[68, 596], [62, 748]], { kind: "guide", w: 3, e: 0.45 }, "guide")
    // The foot lands just short of the bat's own base. Measured, this is a
    // narrow window: end it at 116 and there is a gap the ball drops through
    // on the handoff, end it at the pivot itself and the lane feeds the ball
    // onto the flipper too far in for the tip to be worth anything -- the
    // launch ramp goes from two swings in three to one in twenty.
    poly([[68, 596], [96, 678], [128, 697]], { kind: "guide", w: 3, e: 0.45 }, "guide")
    // Slingshot: the hypotenuse is live rubber, the other two sides are plain
    // wall so a ball cannot creep in behind it.
    var sling = add(seg(X(110), 556, X(172), 622, {
      kind: "rubber", e: 0.9, pop: 1250, scatter: 200, tag: "sling",
      id: sx > 0 ? "slingL" : "slingR", w: 2,
      oneSided: true, snx: sx * 0.717, sny: -0.697
    }))
    add(seg(X(110), 556, X(110), 628, { kind: "wall", e: 0.5 }))
    add(seg(X(110), 628, X(172), 622, { kind: "wall", e: 0.5 }))
    polys.push({ pts: [[X(110), 556], [X(172), 622], [X(110), 628]], kind: "rubber" })
    return sling
  }
  var slingL = bottom(1)
  var slingR = bottom(-1)

  // ---- posts --------------------------------------------------------------
  var posts = [
    add(circle(352, 140, 8, { kind: "post", e: 0.78 }))
  ]

  // ---- flippers ------------------------------------------------------------
  // The original's gap is wide -- about three and a half balls across, measured
  // off the reference shot -- and the bats sit a touch high. The middle drain
  // is supposed to be scary.
  var flippers = {
    left: {
      id: "left", side: 1, px: 134, py: 700, len: 96, w: 7, r0: 6,
      rest: 0.47, up: -0.55, omegaMax: 27, e: 0.42
    },
    right: {
      id: "right", side: -1, px: mir(134), py: 700, len: 96, w: 7, r0: 6,
      rest: Math.PI - 0.47, up: Math.PI + 0.55, omegaMax: 27, e: 0.42
    }
  }

  // ---- launch ramp ----------------------------------------------------------
  // The one ramp of the original, and its entrance is the grey cylinder at
  // mid-right: the ball is scooped in there and lifted onto the wire, which
  // climbs the right wall, crosses over the arch and lets go at the top,
  // dropping the ball onto the lane bank. A shot too soft to climb rolls back
  // out — the rejection is part of the shot, not a bug.
  var railLaunch = {
    id: "launch",
    pts: [[400, 290], [455, 300], [490, 340], [500, 280], [494, 200], [458, 130], [398, 98], [336, 86], [298, 84]],
    opts: { gravityScale: 0.8, friction: 0.09, minEntry: 1000, exitSpeed: 240, completeTag: "rampRightDone" }
  }

  // ---- sensors --------------------------------------------------------------
  sensors.push(sensorCircle("orbit", 40, 160, 22, { tag: "orbit" }))
  sensors.push(sensorCircle("skill", 280, 52, 14, { tag: "skill" }))

  // The launch-ramp mouth. It is wide, and it has to be: accepting a mission
  // goes through this shot and nothing else, so the whole rank ladder -- the
  // whole of Space Cadet -- hangs off whether it can be hit on purpose. At a
  // radius of 22 it was a needle: one swing in five reached it on the chart
  // and two balls in ninety found it in play, which is a game with no missions
  // in it. The original's ramp entrance is a ramp mouth, not a keyhole.
  // The launch-ramp hole: the cylinder scoops up anything climbing into it.
  // Measured against a full sweep of flip timings: the left flipper's
  // right-side corridor crosses (400,290) rising, so the mouth is wide there.
  // A ball still has to be moving up to be scooped -- falling balls pass.
  var mouthR = sensorCircle("mouthR", 404, 300, 36, { tag: "rampRight", requireUp: 90, railSpec: "launch" })
  sensors.push(mouthR)

  // The in- and outlane rollovers sit in their channels and simply pay.
  //
  // The two inlane ones are placed on the path a ball actually takes, which is
  // not the middle of the lane: a ball rolling down the inlane guide rides on
  // top of it, its centre about thirteen units out along the guide's normal.
  // Set in the lane's geometric middle instead, both of them were missed by
  // every ball ever served -- thirty-two units off a twelve-unit sensor -- and
  // since Reentry Training asks for three of them, that mission could not be
  // finished at all. This table has made exactly this mistake before, and it
  // is only ever visible from the traffic counts, never from playing.
  var rollovers = [
    sensorCircle("rollL2", 48, 700, 12, { tag: "rollover" }),
    sensorCircle("rollL1", 95, 636, 15, { tag: "rollover" }),
    sensorCircle("rollR1", mir(95), 636, 15, { tag: "rollover" }),
    sensorCircle("rollR2", mir(48), 700, 12, { tag: "rollover" })
  ]
  for (var rv = 0; rv < rollovers.length; rv++) sensors.push(rollovers[rv])

  // Right outlane extra-ball light: pays a ball when lit, then goes dark. It
  // is detection only -- the ball still drains, same as the classic table.
  var xball = sensorCircle("xball", mir(48), 726, 14, { tag: "xball", requireDown: 60 })
  sensors.push(xball)

  // The purple starburst between the flippers, straight off the original art.
  decals.push({ kind: "starburst", x: PLAY_CX, y: 760 })

  // ---- lamp inserts --------------------------------------------------------
  // The original's playfield is dotted with round lamps, in rows that trace
  // every path the ball takes, and they are most of why it reads as a machine
  // and not as a diagram of one. Ours had none, so the middle and the whole
  // right-hand side were bare floor with a few outlines floating on it.
  var lamps = []
  function lampRow(x0, y0, x1, y1, n, c) {
    for (var li = 0; li < n; li++) {
      var lt = n === 1 ? 0 : li / (n - 1)
      lamps.push({ x: x0 + (x1 - x0) * lt, y: y0 + (y1 - y0) * lt, c: c })
    }
  }
  // Down the orbit band, between the arch and its guide, the way the original
  // lines the whole loop.
  for (var la = 0; la < 11; la++) {
    var lang = (162 - la * 14.4) * Math.PI / 180
    lamps.push({ x: ARCH_CX + 238 * Math.cos(lang), y: ARCH_CY - 101 * Math.sin(lang), c: "gold" })
  }
  lampRow(352, 178, 372, 268, 4, "gold")            // outside the bumper cluster
  lampRow(196, 292, 198, 400, 4, "gold")            // off the platform's edge
  lampRow(300, 336, 318, 424, 4, "amber")           // down the middle
  lampRow(474, 292, 494, 424, 5, "gold")            // down the right, past the ramp mouth
  lampRow(128, 468, 140, 552, 4, "ice")             // over the left slingshot
  lampRow(mir(128), 468, mir(140), 552, 4, "ice")   // and its mirror
  lampRow(40, 460, 44, 552, 4, "gold")              // down the left channel
  lampRow(150, 610, 168, 690, 4, "gold")            // along the left inlane
  lampRow(mir(150), 610, mir(168), 690, 4, "gold")  // and its mirror
  lampRow(96, 130, 158, 112, 3, "gold")             // over the hyperspace corner
  // Nothing close in around the gravity well: it carries two rings of its own,
  // and a row beside them only reads as clutter.
  decals.push({ kind: "lamps", pts: lamps })

  // Floor art in the original's vocabulary: a small ringed planet and a
  // couple of meteor craters on the open marble, where the original scatters
  // its own planets and pits. Kept clear of lanes, saucers and lamp rows.
  decals.push({ kind: "planet", x: 390, y: 375, r: 18 })
  decals.push({ kind: "crater", x: 285, y: 395, r: 8 })
  decals.push({ kind: "crater", x: 105, y: 520, r: 9 })

  // The red thrust feathers under the right bumper, the original's jagged
  // exhaust art between the black hole and the right rail. Floor paint only:
  // the ball rolls over it, same as the original's. Kept left of the ramp
  // mouth at (404,300).
  decals.push({ kind: "engine", x: 352, y: 206 })

  return {
    width: W, height: H, ballRadius: BALL_R, drainY: DRAIN_Y,
    laneX: LANE_X, rightX: RIGHT_X,
    colliders: colliders,
    sensors: sensors,
    polys: polys,
    decals: decals,
    bumpers: bumpers,
    posts: posts,
    targets: targets,
    nodes: nodes,
    slings: [slingL, slingR],
    lanes: lanes,
    rollovers: rollovers,
    holes: [blackhole, wormholeL, wormholeR, hyperspace, gravitywell],
    mouths: [mouthR],
    kickers: [kickerL],
    xball: xball,
    flippers: flippers,
    rails: [railLaunch],
    plungerShelf: plungerShelf,
    plunger: { x: 526, y: 720, ballX: 526, ballY: 709, laneLeft: LANE_X + 3, laneRight: RIGHT_X },
    // Where the auto-plunger looks, and how hard it shoves.
    autoPlunge: { x1: LANE_X + 8, y: 600, delay: 0.75, speed: 3500 },
    // Where a second and third ball appear when multiball starts.
    multiballSpawns: [[150, 240], [330, 280]],
    // Anchors for the shot-guidance lights. Game.shotHints() lights a spot by
    // id and the overlay pulses a ring there, so a player mid-mission can read
    // the next shot off the playfield instead of off the HUD.
    hintSpots: [
      { id: "blackhole", x: 260, y: 285, color: "lime" },
      { id: "wormhole", x: 50, y: 330, color: "magenta" },
      { id: "wormholeR", x: 472, y: 478, color: "magenta" },
      { id: "rampRight", x: 404, y: 300, color: "magenta" },
      { id: "orbit", x: 40, y: 160, color: "cyan" },
      { id: "target", x: 40, y: 382, color: "amber" },
      { id: "node", x: 412, y: 400, color: "lime" },
      { id: "data", x: 244, y: 58, color: "lime" },
      { id: "hyperspace", x: 72, y: 190, color: "ice" },
      { id: "gravitywell", x: 241, y: 512, color: "violet" },
      { id: "reentry", x: 95, y: 636, color: "cyan" },
      { id: "xball", x: mir(50), y: 716, color: "lime" }
    ]
  }
}
