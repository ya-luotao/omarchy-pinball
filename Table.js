// Table.js — the playfield itself: every wall, rubber, target and ramp, in
// table units (520 x 940, y down). Physics and renderer read the same list,
// so what you see is exactly what the ball hits.
//
// The layout follows the classic Space Cadet arrangement: a shooter lane down
// the right with a one-way gate at the top, an orbit around the arch, a
// bumper cluster in the upper middle, a drop-target bank on the left, two
// ramps feeding back into play, a swallowing hole in the middle, and at the
// bottom two slingshots, two inlanes, two outlanes and the drain between the
// flippers.

var W = 520
var H = 940
var BALL_R = 11
var DRAIN_Y = 912

var LEFT_X = 16           // inner face of the left wall
var RIGHT_X = 504         // inner face of the right wall
var LANE_X = 462          // shooter-lane divider
// The playfield is what is left of the cabinet once the shooter lane has taken
// its strip, and everything at the bottom is laid out symmetrically about its
// centre. It has to be: an off-centre pair of flippers gives one outlane a
// wider catchment than the other, and that side quietly eats most of the game.
var PLAY_CX = (LEFT_X + LANE_X) / 2
var ARCH_CY = 240
var ARCH_RX = 244
var ARCH_RY = 180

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

  function add(c) { colliders.push(c); return c }
  function addPoly(pts, opts, kind) {
    var segs = polylineColliders(pts, opts)
    for (var i = 0; i < segs.length; i++) colliders.push(segs[i])
    polys.push({ pts: pts, kind: kind || (opts && opts.kind) || "wall" })
    return segs
  }

  // ---- outer shell ------------------------------------------------------
  var arch = arcPoints(260, ARCH_CY, ARCH_RX, ARCH_RY, 180, 0, 40)
  addPoly(arch, { kind: "wall", e: 0.4, f: 0.02 }, "wall")
  add(seg(LEFT_X, ARCH_CY, LEFT_X, 690, { kind: "wall", e: 0.4 }))
  add(seg(RIGHT_X, ARCH_CY, RIGHT_X, 900, { kind: "wall", e: 0.4 }))

  // Orbit guide: the inner wall of the lane that runs around the arch. It
  // stops short on both ends so the orbit spills out on the left and takes
  // the shooter lane's feed on the right.
  var orbit = arcPoints(260, ARCH_CY, 196, 140, 172, 14, 30)
  addPoly(orbit, { kind: "guide", e: 0.45, f: 0.02 }, "guide")

  // ---- shooter lane -----------------------------------------------------
  add(seg(LANE_X, 262, LANE_X, 898, { kind: "wall", w: 2, e: 0.35 }))
  // One-way gate at the mouth: a launched ball rides straight up through it,
  // and anything coming back down the arch lands on top and rolls off its low
  // left end into the playfield. A flat gate would have made the corner above
  // the lane a pocket with no exit -- the ball simply sat there being nudged
  // for the rest of the game.
  add(seg(LANE_X, 256, RIGHT_X, 230, {
    kind: "gate", gate: true, gnx: -0.526, gny: -0.850, e: 0.15, f: 0.02
  }))
  // ...and the return lane it rolls off into. The lane wall's top is tucked a
  // few units under this junction: left proud of it, the ball balances on the
  // cap of the wall and stops dead on the way past.
  // It runs a long way in, on purpose. Ending it at the lane's edge dropped
  // every ball that came round the orbit directly over the right outlane's
  // mouth, which is why that one outlane was taking nine deaths in ten.
  addPoly([[LANE_X, 256], [356, 292]], { kind: "guide", e: 0.4, f: 0.02 }, "guide")
  var plungerShelf = add(seg(LANE_X + 3, 868, RIGHT_X, 868, { kind: "plunger", e: 0.12, f: 0.3 }))

  // ---- bottom, both sides ------------------------------------------------
  // Built once and mirrored, so the two outlanes are the same shot. The
  // inlane/outlane split sits where the ball actually arrives -- measured
  // against real traffic, an outlane tucked against the cabinet wall never
  // sees a single ball, because the target bank shadows that whole band.
  function bottom(sx) {
    function X(x) { return sx > 0 ? x : mir(x) }
    function poly(pts, opts, kind) {
      var out = []
      for (var i = 0; i < pts.length; i++) out.push([X(pts[i][0]), pts[i][1]])
      return addPoly(out, opts, kind)
    }
    // Cabinet wall down to the drain.
    poly([[LEFT_X, 690], [44, 800], [66, 884]], { kind: "wall", e: 0.4 }, "wall")
    // Kickback slide. The return lane runs the whole side of the table, so
    // without something at the foot of it every orbit shot would post straight
    // down the outlane and die. This catches the lane and throws the ball
    // across into the inlane -- but it stops short of the divider, and the gap
    // it leaves is the outlane mouth. A ball with speed still on it flies the
    // gap; a ball that dribbled down drops through. That is the whole bargain
    // of an outlane, and it is settled by how hard you hit the orbit.
    poly([[LEFT_X, 650], [74, 674]], { kind: "guide", w: 2, e: 0.34, f: 0.06 }, "guide")
    // Divider: outlane outside the tip, inlane inside it.
    poly([[98, 698], [92, 884]], { kind: "guide", w: 3, e: 0.45 }, "guide")
    poly([[98, 698], [131, 806]], { kind: "guide", w: 3, e: 0.45 }, "guide")
    // Slingshot: the hypotenuse is live rubber, the other two sides are plain
    // wall so a ball cannot creep in behind it.
    var sling = add(seg(X(157), 712, X(225), 782, {
      kind: "rubber", e: 0.9, pop: 1250, scatter: 200, tag: "sling",
      id: sx > 0 ? "slingL" : "slingR", w: 2,
      oneSided: true, snx: sx * 0.717, sny: -0.697
    }))
    add(seg(X(157), 712, X(157), 790, { kind: "wall", e: 0.5 }))
    add(seg(X(157), 790, X(225), 782, { kind: "wall", e: 0.5 }))
    polys.push({ pts: [[X(157), 712], [X(225), 782], [X(157), 790]], kind: "rubber" })
    return sling
  }
  var slingL = bottom(1)
  var slingR = bottom(-1)

  // ---- bumper cluster ---------------------------------------------------
  var bumpers = [
    add(circle(186, 318, 27, { kind: "bumper", e: 0.9, pop: 1750, scatter: 260, tag: "bumper", id: "bump1" })),
    add(circle(312, 300, 27, { kind: "bumper", e: 0.9, pop: 1750, scatter: 260, tag: "bumper", id: "bump2" })),
    add(circle(250, 392, 27, { kind: "bumper", e: 0.9, pop: 1750, scatter: 260, tag: "bumper", id: "bump3" }))
  ]

  // ---- posts ------------------------------------------------------------
  var posts = [
    add(circle(146, 232, 9, { kind: "post", e: 0.78 })),
    add(circle(374, 224, 9, { kind: "post", e: 0.78 })),
    add(circle(129, 655, 9, { kind: "post", e: 0.78 })),
    add(circle(mir(129), 655, 9, { kind: "post", e: 0.78 }))
  ]

  // ---- drop-target bank (the mission selector) --------------------------
  add(seg(86, 440, 86, 556, { kind: "wall", e: 0.35 }))
  var targets = []
  for (var t = 0; t < 3; t++) {
    var y0 = 452 + t * 48
    targets.push(add(seg(112, y0, 112, y0 + 40, {
      kind: "target", w: 4, e: 0.5, tag: "target", id: "sel" + (t + 1), down: false
    })))
  }

  // ---- standup targets --------------------------------------------------
  var nodes = [
    add(seg(420, 378, 420, 414, { kind: "node", w: 4, e: 0.62, tag: "node", id: "node1" })),
    add(seg(420, 424, 420, 460, { kind: "node", w: 4, e: 0.62, tag: "node", id: "node2" }))
  ]

  // ---- flippers ---------------------------------------------------------
  var flippers = {
    left: {
      id: "left", side: 1, px: 131, py: 828, len: 96, w: 7, r0: 6,
      rest: 0.47, up: -0.55, omegaMax: 27, e: 0.42
    },
    right: {
      id: "right", side: -1, px: mir(131), py: 828, len: 96, w: 7, r0: 6,
      rest: Math.PI - 0.47, up: Math.PI + 0.55, omegaMax: 27, e: 0.42
    }
  }

  // ---- ramps ------------------------------------------------------------
  // Both climb, so a soft shot loses its speed and rolls back out — the
  // rejection is part of the shot, not a bug.
  var railLeft = {
    id: "boost",
    pts: [[110, 640], [74, 556], [58, 436], [70, 318], [116, 228], [196, 180], [286, 190], [330, 224]],
    opts: { gravityScale: 0.8, friction: 0.09, minEntry: 1500, exitSpeed: 700, completeTag: "rampLeftDone" }
  }
  var railRight = {
    id: "uplink",
    pts: [[306, 626], [364, 540], [404, 440], [420, 330], [438, 266], [468, 242], [483, 258]],
    opts: { gravityScale: 0.8, friction: 0.09, minEntry: 1500, exitSpeed: 260, completeTag: "rampRightDone" }
  }

  // ---- sensors ----------------------------------------------------------
  var spinner = sensorSeg("spinner", 18, 330, 84, 330, { w: 6, tag: "spinner" })
  sensors.push(spinner)
  sensors.push(sensorCircle("orbit", 50, 262, 24, { tag: "orbit" }))
  sensors.push(sensorCircle("skill", 260, 86, 34, { tag: "skill" }))

  // A ramp entrance on a real machine is a flared funnel a good deal wider
  // than the ball, and it accepts anything climbing into it. Held to a mouth
  // barely wider than the ball and a steep entry angle, both ramps measured
  // unhittable from either flipper -- which quietly made three of the nine
  // missions impossible to finish.
  var mouthL = sensorCircle("mouthL", 110, 640, 27, { tag: "rampLeft", requireUp: 170, railSpec: "boost" })
  var mouthR = sensorCircle("mouthR", 306, 626, 28, { tag: "rampRight", requireUp: 170, railSpec: "uplink" })
  sensors.push(mouthL)
  sensors.push(mouthR)

  var blackhole = sensorCircle("blackhole", 250, 500, 21, {
    tag: "blackhole",
    hole: { id: "blackhole", x: 250, y: 500, holdTime: 1.05, ejectVx: -220, ejectVy: -2550 }
  })
  // Rerouting the uplink ramp past the old spot walled this off completely:
  // measured, it took one ball in fifty, which made SATELLITE RESCUE
  // unfinishable. Here it takes about four balls in ten -- a shot you go for,
  // not one you wait for.
  // A wormhole does not spit the ball back where it came from: it teleports,
  // same as the classic table. The ball vanishes into the swirl and reappears
  // over the left flipper a heartbeat later, delivered for the catch. Straight
  // down the middle was tried and threaded the gap between the slingshots --
  // a teleport that drains you is a trap, not a feature.
  var wormhole = sensorCircle("wormhole", 360, 420, 26, {
    tag: "wormhole",
    hole: { id: "wormhole", x: 360, y: 420, holdTime: 0.9, ejectX: 131, ejectY: 556, ejectVx: 60, ejectVy: 460 }
  })
  sensors.push(blackhole)
  sensors.push(wormhole)

  // D-A-T-A across the top of the playfield, under the orbit guide and above
  // the bumpers, which is where the classic table puts its lane bank. They
  // started life down in the in- and outlanes, and measured there the two
  // outlane letters came up about a fifth of a ball each -- because an outlane
  // rollover only pays as the ball dies. A full set landed in roughly one game
  // in fourteen, which walled off SATELLITE RESCUE and the five missions
  // behind it. Up here every shot into the middle rolls through one.
  var lanes = [
    sensorCircle("laneD", 168, 168, 21, { tag: "lane", letter: "D" }),
    sensorCircle("laneA1", 205, 156, 21, { tag: "lane", letter: "A" }),
    sensorCircle("laneT", mir(205), 156, 21, { tag: "lane", letter: "T" }),
    sensorCircle("laneA2", mir(168), 168, 21, { tag: "lane", letter: "A" })
  ]
  // Left outlane kickback, same as the classic table: a catch-and-fire
  // solenoid at the foot of the outlane. Lit at game start and relit by a
  // D-A-T-A set; dark, the sensor is switched off and the outlane drains like
  // any other. The ball reappears at the mouth of the return slide and rolls
  // back into the inlane, because the outlane divider is far too tall for any
  // honest throw to clear.
  var kickback = sensorCircle("kickback", 79, 856, 20, {
    tag: "kickback", requireDown: 60,
    hole: { id: "kickback", x: 79, y: 856, holdTime: 0.35, ejectVx: 140, ejectVy: 40, ejectX: 58, ejectY: 606 }
  })
  sensors.push(kickback)
  // Right outlane extra-ball light: pays a ball when lit, then goes dark. It
  // is detection only -- the ball still drains, same as the classic table.
  var xball = sensorCircle("xball", mir(79), 856, 20, { tag: "xball", requireDown: 60 })
  sensors.push(xball)

  // The in- and outlane rollovers stay where they are and simply pay.
  var rollovers = [
    sensorCircle("rollL2", 78, 806, 19, { tag: "rollover" }),
    sensorCircle("rollL1", 146, 804, 19, { tag: "rollover" }),
    sensorCircle("rollR1", mir(146), 804, 19, { tag: "rollover" }),
    sensorCircle("rollR2", mir(78), 806, 19, { tag: "rollover" })
  ]
  for (var rv = 0; rv < rollovers.length; rv++) sensors.push(rollovers[rv])
  for (var i = 0; i < lanes.length; i++) sensors.push(lanes[i])

  return {
    width: W, height: H, ballRadius: BALL_R, drainY: DRAIN_Y,
    laneX: LANE_X, rightX: RIGHT_X,
    colliders: colliders,
    sensors: sensors,
    polys: polys,
    bumpers: bumpers,
    posts: posts,
    targets: targets,
    nodes: nodes,
    slings: [slingL, slingR],
    lanes: lanes,
    rollovers: rollovers,
    holes: [blackhole, wormhole],
    mouths: [mouthL, mouthR],
    spinner: spinner,
    kickback: kickback,
    xball: xball,
    flippers: flippers,
    rails: [railLeft, railRight],
    plungerShelf: plungerShelf,
    plunger: { x: 483, y: 868, ballX: 483, ballY: 857, laneLeft: LANE_X + 3, laneRight: RIGHT_X },
    // Where the auto-plunger looks, and how hard it shoves.
    autoPlunge: { x1: LANE_X + 8, y: 700, delay: 0.75, speed: 3500 },
    // Where a second and third ball appear when multiball starts.
    // Both of these used to sit on top of furniture: one inside a bumper, and
    // one just close enough to the black hole that a ball born there was
    // swallowed on the frame it appeared. Measured clearance now exceeds a
    // ball's diameter at both.
    multiballSpawns: [[240, 240], [100, 360]],
    // Anchors for the shot-guidance lights. Game.shotHints() lights a spot by
    // id and the overlay pulses a ring there, so a player mid-mission can read
    // the next shot off the playfield instead of off the HUD.
    hintSpots: [
      { id: "blackhole", x: 250, y: 500, color: "lime" },
      { id: "wormhole", x: 360, y: 420, color: "magenta" },
      { id: "rampLeft", x: 110, y: 640, color: "magenta" },
      { id: "rampRight", x: 306, y: 626, color: "magenta" },
      { id: "orbit", x: 50, y: 262, color: "cyan" },
      { id: "target", x: 112, y: 498, color: "amber" },
      { id: "node", x: 420, y: 419, color: "lime" },
      { id: "spinner", x: 51, y: 330, color: "ice" },
      { id: "data", x: 250, y: 162, color: "lime" },
      { id: "kickback", x: 79, y: 830, color: "amber" },
      { id: "xball", x: mir(79), y: 830, color: "lime" }
    ],
    labels: [
      { x: 60, y: 425, text: "FIREWALL", angle: -90, size: 15 },
      { x: 250, y: 545, text: "BLACK HOLE", size: 13 },
      { x: 360, y: 458, text: "WORMHOLE", size: 12 },
      { x: 106, y: 676, text: "BOOST", size: 13 },
      { x: 306, y: 664, text: "UPLINK", size: 13 },
      { x: 50, y: 300, text: "SPIN", size: 12 },
      { x: 260, y: 130, text: "ARCH", size: 13 },
      { x: 424, y: 350, text: "NODE", size: 11 },
      { x: 56, y: 760, text: "KICKBACK", angle: -90, size: 10 },
      { x: mir(56), y: 760, text: "EXTRA BALL", angle: 90, size: 10 }
    ]
  }
}
