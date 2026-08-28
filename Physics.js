// Physics.js — the ball dynamics behind the table.
//
// Everything is in table units with y pointing down: a unit is roughly a
// millimetre, so the constants read like a real machine. A 22 unit ball, a
// playfield tilted about six degrees (gravity ~1250), flipper tips that sweep
// at some six metres a second. Getting these numbers in the right units is
// most of what makes a pinball table feel like one instead of like a physics
// demo.

var EPS = 1e-6
var MAX_SPEED = 4400

// Global pace dial: 1 = authored feel; 0.3 = roughly a third of the speed.
// Applied at every point a velocity is created or gravity is integrated:
// gravity, flippers, pops, kicks, hole ejects, autoplunge, nudges, rail
// exits and the global cap. The launch multiplier in PinballOverlay.qml's
// launchBall() mirrors this value -- keep them in sync.
var SPEED_SCALE = 0.3

// Scratch outputs for the closest-point tests. The solver runs a few hundred
// times a second across every collider on the table; allocating a point per
// test is the difference between a smooth table and a stuttering one.
var _cx = 0, _cy = 0, _tx = 0, _ty = 0

function closestOnSeg(px, py, x1, y1, x2, y2) {
  var dx = x2 - x1, dy = y2 - y1
  var l2 = dx * dx + dy * dy
  if (l2 < EPS) { _cx = x1; _cy = y1; return }
  var t = ((px - x1) * dx + (py - y1) * dy) / l2
  if (t < 0) t = 0
  else if (t > 1) t = 1
  _cx = x1 + t * dx
  _cy = y1 + t * dy
}

function makeWorld(cfg) {
  var w = {
    gravity: 1250,
    drag: 0.05,
    ballRadius: 11,
    drainY: 912,
    width: 520,
    height: 940,
    colliders: [],
    sensors: [],
    flippers: [],
    balls: [],
    events: [],
    time: 0,
    frozen: false
  }
  if (cfg) for (var k in cfg) w[k] = cfg[k]
  return w
}

function makeBall(x, y, r) {
  return {
    x: x, y: y, vx: 0, vy: 0, r: r,
    mode: "free",          // free | rail | held | gone
    rail: null, railPos: 0, railSpeed: 0,
    holdLeft: 0, holdId: "", ejectVx: 0, ejectVy: 0,
    inside: ({}),          // sensor hysteresis, per ball
    stuck: 0, age: 0, launched: false, laneTime: 0,
    trail: [], trailAt: 0
  }
}

function emit(world, tag, ball, extra) {
  var ev = { tag: tag, x: ball ? ball.x : 0, y: ball ? ball.y : 0, ball: ball }
  if (extra) for (var k in extra) ev[k] = extra[k]
  world.events.push(ev)
  return ev
}

function speed(b) { return Math.sqrt(b.vx * b.vx + b.vy * b.vy) }

// ---------------------------------------------------------------- colliders

function bounce(b, nx, ny, pen, c) {
  b.x += nx * pen
  b.y += ny * pen
  var vn = b.vx * nx + b.vy * ny
  if (vn >= 0) return 0
  var e = (c.e === undefined) ? 0.42 : c.e
  var jn = -(1 + e) * vn                 // the normal impulse this contact gave
  b.vx += jn * nx
  b.vy += jn * ny
  var f = (c.f === undefined) ? 0.03 : c.f
  if (f > 0) {
    // Coulomb friction: the sideways impulse is capped by the normal one.
    // Taking a flat percentage of tangential speed per contact looks the same
    // on an impact but is catastrophic at rest -- a resting ball touches its
    // surface every substep, two hundred times a second, so any percentage at
    // all welds it in place and balls simply stop on slopes instead of rolling
    // off them. Scaling with the normal impulse makes resting contact cost
    // almost nothing, which is what rolling is.
    var tx = -ny, ty = nx
    var vt = b.vx * tx + b.vy * ty
    var cap = f * jn
    var dvt = vt > cap ? cap : (vt < -cap ? -cap : vt)
    b.vx -= dvt * tx
    b.vy -= dvt * ty
  }
  if (c.kick) { b.vx += nx * c.kick * SPEED_SCALE; b.vy += ny * c.kick * SPEED_SCALE }
  if (c.pop) {
    // Pop bumpers and slingshots do not merely bounce: they fire. The ball
    // leaves at the bumper's own speed regardless of how gently it arrived,
    // with a little scatter so the same shot never repeats exactly.
    var sp = speed(b)
    var out = Math.max(c.pop, sp * 0.8) * SPEED_SCALE
    var jitter = (Math.random() - 0.5) * (c.scatter === undefined ? 240 : c.scatter)
    b.vx = nx * out - ny * jitter
    b.vy = ny * out + nx * jitter
  }
  return -vn
}

function collideSeg(b, c) {
  closestOnSeg(b.x, b.y, c.x1, c.y1, c.x2, c.y2)
  var dx = b.x - _cx, dy = b.y - _cy
  var dist = Math.sqrt(dx * dx + dy * dy)
  var rad = b.r + (c.w || 0)
  if (dist >= rad) return 0
  var nx, ny
  if (dist > EPS) { nx = dx / dist; ny = dy / dist }
  else { nx = (c.gnx || 0); ny = (c.gny || -1) }
  if (c.oneSided) {
    // A slingshot triangle is big enough to swallow a ball through a corner,
    // and once inside, every pop fires it into the back wall and straight
    // back onto the rubber -- thousands of times a second. The face only
    // exists for balls in front of it, so a ball that got behind simply falls
    // back out through it.
    if (nx * c.snx + ny * c.sny <= 0) return 0
  }
  if (c.gate) {
    // A one-way gate exists only for balls arriving from the side its normal
    // points at; anything coming the other way rides straight through.
    if (nx * c.gnx + ny * c.gny <= 0) return 0
    if (b.vx * c.gnx + b.vy * c.gny >= 0) return 0
  }
  return bounce(b, nx, ny, rad - dist, c)
}

function collideCircle(b, c) {
  var dx = b.x - c.x, dy = b.y - c.y
  var dist = Math.sqrt(dx * dx + dy * dy)
  var rad = b.r + c.r
  if (dist >= rad) return 0
  var nx, ny
  if (dist > EPS) { nx = dx / dist; ny = dy / dist }
  else { nx = 0; ny = -1 }
  return bounce(b, nx, ny, rad - dist, c)
}

function resolveColliders(world, b) {
  var list = world.colliders
  for (var i = 0; i < list.length; i++) {
    var c = list[i]
    if (c.active === false) continue
    var impact = (c.type === "circle") ? collideCircle(b, c) : collideSeg(b, c)
    if (impact > 0) {
      c.flash = 1
      if (c.tag) emit(world, c.tag, b, { id: c.id, impact: impact, collider: c })
    }
  }
}

// ----------------------------------------------------------------- flippers

function makeFlipper(cfg) {
  var f = {
    id: "flipper", side: 1,
    px: 0, py: 0, len: 88, w: 7, r0: 6,
    rest: 0.47, up: -0.55, omegaMax: 26, returnScale: 0.45, e: 0.42,
    angle: 0, omega: 0, pressed: false, hit: 0, live: true
  }
  if (cfg) for (var k in cfg) f[k] = cfg[k]
  f.angle = f.rest
  return f
}

function stepFlipper(f, h) {
  var up = f.pressed && f.live
  var target = up ? f.up : f.rest
  var diff = target - f.angle
  // The stroke is asymmetric on purpose: a solenoid snaps the flipper up at
  // full speed, but it only falls back at the pace gravity gives it. A
  // symmetric flipper catches the ball on the way down as hard as it fires it
  // up, which reads as wrong in the hand -- and trapping is half the game.
  var rate = (up ? f.omegaMax : f.omegaMax * (f.returnScale === undefined ? 0.5 : f.returnScale)) * SPEED_SCALE
  var maxStep = rate * h
  var step = diff > maxStep ? maxStep : (diff < -maxStep ? -maxStep : diff)
  f.omega = h > 0 ? step / h : 0
  f.angle += step
  if (f.hit > 0) f.hit = Math.max(0, f.hit - h * 6)
}

function collideFlipper(world, b, f) {
  var ca = Math.cos(f.angle), sa = Math.sin(f.angle)
  var x1 = f.px + ca * f.r0, y1 = f.py + sa * f.r0
  var x2 = f.px + ca * f.len, y2 = f.py + sa * f.len
  closestOnSeg(b.x, b.y, x1, y1, x2, y2)
  var dx = b.x - _cx, dy = b.y - _cy
  var dist = Math.sqrt(dx * dx + dy * dy)
  var rad = b.r + f.w
  if (dist >= rad) return 0
  var nx = dist > EPS ? dx / dist : 0
  var ny = dist > EPS ? dy / dist : -1
  b.x += nx * (rad - dist)
  b.y += ny * (rad - dist)

  // The contact point has a velocity of its own: a ball met by a rising
  // flipper leaves with the flipper's speed added. That transfer, and the fact
  // that it is strongest out at the tip, is the whole feel of the game.
  var arm = Math.sqrt((_cx - f.px) * (_cx - f.px) + (_cy - f.py) * (_cy - f.py))
  var vpx = -sa * arm * f.omega
  var vpy = ca * arm * f.omega
  var rvx = b.vx - vpx, rvy = b.vy - vpy
  var vn = rvx * nx + rvy * ny
  if (vn >= 0) return 0
  b.vx -= (1 + f.e) * vn * nx
  b.vy -= (1 + f.e) * vn * ny

  // Sliding friction against the rubber carries the ball sideways a little,
  // which is what makes aiming off the tip possible at all.
  var tx = -ny, ty = nx
  var vt = (b.vx - vpx) * tx + (b.vy - vpy) * ty
  b.vx -= vt * 0.14 * tx
  b.vy -= vt * 0.14 * ty

  var impact = -vn
  f.hit = 1
  // A ball parked on a flipper re-touches it every substep at a hair over
  // nothing. Only report a contact that was actually a hit, or the game logic
  // and the sound both stutter while the player is simply cradling the ball.
  if (impact > 90) emit(world, "flipper", b, { id: f.id, impact: impact })
  return impact
}

// -------------------------------------------------------------------- rails
//
// Ramps are the one place a flat simulation has to cheat. On a real table the
// ball leaves the playfield and rides a raised wire; here it follows a
// polyline, gaining speed downhill and losing it uphill, so a shot that was
// too soft rolls back out of the mouth exactly like the real thing.

function makeRail(id, pts, opts) {
  var segs = [], total = 0
  for (var i = 0; i + 1 < pts.length; i++) {
    var dx = pts[i + 1][0] - pts[i][0]
    var dy = pts[i + 1][1] - pts[i][1]
    var len = Math.sqrt(dx * dx + dy * dy)
    if (len < EPS) continue
    segs.push({ x: pts[i][0], y: pts[i][1], dx: dx / len, dy: dy / len, len: len, at: total })
    total += len
  }
  var rail = {
    id: id, pts: pts, segs: segs, length: total,
    gravityScale: 0.85, friction: 0.10, minEntry: 900, exitSpeed: 0
  }
  if (opts) for (var k in opts) rail[k] = opts[k]
  return rail
}

function railAt(rail, pos) {
  var segs = rail.segs
  var s = segs[segs.length - 1]
  for (var i = 0; i < segs.length; i++) {
    if (pos <= segs[i].at + segs[i].len) { s = segs[i]; break }
  }
  var local = Math.max(0, Math.min(s.len, pos - s.at))
  _cx = s.x + s.dx * local
  _cy = s.y + s.dy * local
  _tx = s.dx
  _ty = s.dy
}

function enterRail(world, b, rail, entrySpeed) {
  b.mode = "rail"
  b.rail = rail
  b.railPos = 0
  b.railSpeed = Math.max(rail.minEntry, entrySpeed)
  railAt(rail, 0)
  b.x = _cx
  b.y = _cy
}

function stepRail(world, b, h) {
  var r = b.rail
  b.railSpeed += world.gravity * _ty * h * r.gravityScale
  b.railSpeed -= b.railSpeed * r.friction * h
  b.railPos += b.railSpeed * h
  if (b.railPos >= r.length) {
    railAt(r, r.length)
    b.mode = "free"
    b.rail = null
    b.x = _cx + _tx * (b.r + 1)
    b.y = _cy + _ty * (b.r + 1)
    var sp = Math.max(r.exitSpeed, Math.abs(b.railSpeed)) * SPEED_SCALE
    b.vx = _tx * sp
    b.vy = _ty * sp
    if (r.exitVx !== undefined) { b.vx = r.exitVx * SPEED_SCALE; b.vy = r.exitVy * SPEED_SCALE }
    emit(world, r.completeTag || ("rail:" + r.id), b, { id: r.id })
    return
  }
  if (b.railPos <= 0) {
    railAt(r, 0)
    b.mode = "free"
    b.rail = null
    b.x = _cx
    b.y = _cy
    var back = Math.min(1000, Math.abs(b.railSpeed)) * SPEED_SCALE
    b.vx = -_tx * back
    b.vy = -_ty * back
    emit(world, "railback", b, { id: r.id })
    return
  }
  railAt(r, b.railPos)
  b.x = _cx
  b.y = _cy
}

// -------------------------------------------------------------------- holes

function holdBall(world, b, hole) {
  b.mode = "held"
  b.holdLeft = hole.holdTime === undefined ? 0.9 : hole.holdTime
  b.holdId = hole.id
  b.x = hole.x
  b.y = hole.y
  b.vx = 0
  b.vy = 0
  b.ejectVx = hole.ejectVx === undefined ? 0 : hole.ejectVx
  b.ejectVy = hole.ejectVy === undefined ? -2200 : hole.ejectVy
  b.ejectX = hole.ejectX
  b.ejectY = hole.ejectY
}

function stepHeld(world, b, h) {
  b.holdLeft -= h
  b.vx = 0
  b.vy = 0
  if (b.holdLeft > 0) return
  b.mode = "free"
  if (b.ejectX !== undefined) { b.x = b.ejectX; b.y = b.ejectY }
  // A coil never fires the same twice, and here that is not a flourish but a
  // structural need. A perfectly repeatable eject makes every hole the fixed
  // point of a cycle: measured, the black hole threw the ball onto the left
  // kicker, which threw it back into the black hole, forever -- nine ejects a
  // ball, and a ball that never drains is as broken as one that always does.
  // A few degrees of spread and a few percent of strength breaks every such
  // cycle at once, instead of hand-aiming each hole to dodge all the others.
  var spread = (Math.random() - 0.5) * 0.16
  var gain = 0.94 + Math.random() * 0.12
  var cs = Math.cos(spread), sn = Math.sin(spread)
  b.vx = (b.ejectVx * cs - b.ejectVy * sn) * gain * SPEED_SCALE
  b.vy = (b.ejectVx * sn + b.ejectVy * cs) * gain * SPEED_SCALE
  emit(world, "eject", b, { id: b.holdId })
}

// ------------------------------------------------------------------ sensors

function checkSensors(world, b, h) {
  var list = world.sensors
  for (var i = 0; i < list.length; i++) {
    var s = list[i]
    if (s.active === false) { b.inside[s.id] = false; continue }
    var inside
    if (s.shape === "seg") {
      closestOnSeg(b.x, b.y, s.x1, s.y1, s.x2, s.y2)
      var dx = b.x - _cx, dy = b.y - _cy
      inside = Math.sqrt(dx * dx + dy * dy) < b.r + (s.w === undefined ? 4 : s.w)
    } else {
      var ex = b.x - s.x, ey = b.y - s.y
      inside = Math.sqrt(ex * ex + ey * ey) < s.r
    }
    if (!inside) { b.inside[s.id] = false; continue }
    if (b.inside[s.id]) continue
    // Directional gates: a ramp mouth only swallows a ball travelling up into
    // it, so a ball rolling past on its way down is not stolen.
    if (s.requireUp !== undefined && b.vy > -s.requireUp) continue
    if (s.requireDown !== undefined && b.vy < s.requireDown) continue
    // A shallow saucer only holds a ball that arrives slowly enough to drop
    // into it; anything crossing at speed skips over the lip. That is what
    // lets a saucer be drawn as big as the original's without it stealing
    // every ball that flies past -- the catchment is wide, the gate is slow.
    if (s.maxSpeed !== undefined && speed(b) > s.maxSpeed) continue
    b.inside[s.id] = true
    s.flash = 1
    var sp = speed(b)
    if (s.rail) enterRail(world, b, s.rail, sp)
    else if (s.hole) holdBall(world, b, s.hole)
    if (s.tag) emit(world, s.tag, b, { id: s.id, sensor: s, speed: sp })
    if (s.rail || s.hole) return
  }
}

// -------------------------------------------------------------- ball vs ball

function resolveBalls(world) {
  var list = world.balls
  for (var i = 0; i < list.length; i++) {
    var a = list[i]
    if (a.mode !== "free") continue
    for (var j = i + 1; j < list.length; j++) {
      var b = list[j]
      if (b.mode !== "free") continue
      var dx = b.x - a.x, dy = b.y - a.y
      var dist = Math.sqrt(dx * dx + dy * dy)
      var rad = a.r + b.r
      if (dist >= rad || dist < EPS) continue
      var nx = dx / dist, ny = dy / dist
      var pen = (rad - dist) * 0.5
      a.x -= nx * pen; a.y -= ny * pen
      b.x += nx * pen; b.y += ny * pen
      var rvn = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny
      if (rvn >= 0) continue
      var jimp = -(1 + 0.9) * rvn * 0.5
      a.vx -= jimp * nx; a.vy -= jimp * ny
      b.vx += jimp * nx; b.vy += jimp * ny
      emit(world, "clack", a, { impact: -rvn })
    }
  }
}

// --------------------------------------------------------------------- step

function trackStuck(world, b, h) {
  if (speed(b) < 80) b.stuck += h
  else b.stuck = 0
  if (b.stuck > 2.8) {
    // Real machines have this too: a ball resting in a dead pocket gets a
    // shove rather than ending the game by boredom.
    b.stuck = 0
    b.vx += (Math.random() - 0.5) * 460 * SPEED_SCALE
    b.vy -= 280 * SPEED_SCALE
    emit(world, "unstick", b)
  }
}

// The uplink ramp feeds the ball back into the shooter lane on purpose, and
// nothing that lands in the lane can ever reach a flipper again. Real machines
// answer this with a solenoid behind the ball: sit in the lane a moment too
// long and the table puts you back in play. A ball the player has not plunged
// yet is left alone, so the skill shot still belongs to them.
function trackLane(world, b, h) {
  var lane = world.autoPlunge
  if (!lane || !b.launched || b.x < lane.x1 || b.y < lane.y || speed(b) > 150) {
    b.laneTime = 0
    return
  }
  b.laneTime += h
  if (b.laneTime < lane.delay) return
  b.laneTime = 0
  b.vx = 0
  b.vy = -lane.speed * SPEED_SCALE
  emit(world, "autoplunge", b)
}

function substep(world, h) {
  var i, b
  for (i = 0; i < world.flippers.length; i++) stepFlipper(world.flippers[i], h)
  for (i = 0; i < world.balls.length; i++) {
    b = world.balls[i]
    if (b.mode === "gone") continue
    b.age += h
    if (b.mode === "held") { stepHeld(world, b, h); continue }
    if (b.mode === "rail") { stepRail(world, b, h); continue }

    b.vy += world.gravity * SPEED_SCALE * h
    var damp = 1 - world.drag * h
    b.vx *= damp
    b.vy *= damp
    var sp = speed(b)
    if (sp > MAX_SPEED * SPEED_SCALE) {
      var k = MAX_SPEED / sp
      b.vx *= k
      b.vy *= k
    }
    b.x += b.vx * h
    b.y += b.vy * h

    resolveColliders(world, b)
    for (var f = 0; f < world.flippers.length; f++) collideFlipper(world, b, world.flippers[f])
    checkSensors(world, b, h)
    trackStuck(world, b, h)
    trackLane(world, b, h)

    if (b.y > world.drainY) {
      b.mode = "gone"
      emit(world, "drain", b)
      continue
    }
    // Last-resort containment: a ball that has found a seam in the geometry
    // gets nudged back inside instead of flying off to infinity.
    if (b.x < b.r) { b.x = b.r; b.vx = Math.abs(b.vx) * 0.4 }
    if (b.x > world.width - b.r) { b.x = world.width - b.r; b.vx = -Math.abs(b.vx) * 0.4 }
    if (b.y < b.r) { b.y = b.r; b.vy = Math.abs(b.vy) * 0.4 }
  }
  resolveBalls(world)
}

function stepWorld(world, dt) {
  if (world.frozen) return
  // Adaptive substepping: the fastest ball must not travel more than a third
  // of its radius per step, or it tunnels clean through a wall.
  var fastest = 0
  for (var i = 0; i < world.balls.length; i++) {
    var b = world.balls[i]
    if (b.mode !== "free") continue
    var sp = speed(b)
    if (sp > fastest) fastest = sp
  }
  var h = 1 / 240
  if (fastest > 0) h = Math.min(h, world.ballRadius * 0.3 / fastest)
  var n = Math.max(1, Math.min(96, Math.ceil(dt / h)))
  var step = dt / n
  for (var s = 0; s < n; s++) substep(world, step)
  world.time += dt

  // Collider flashes fade on the render clock, not the physics clock.
  for (i = 0; i < world.colliders.length; i++) {
    var c = world.colliders[i]
    if (c.flash > 0) c.flash = Math.max(0, c.flash - dt * 4)
  }
  for (i = 0; i < world.sensors.length; i++) {
    var sn = world.sensors[i]
    if (sn.flash > 0) sn.flash = Math.max(0, sn.flash - dt * 3)
  }
}

function nudge(world, dx, dy, power) {
  for (var i = 0; i < world.balls.length; i++) {
    var b = world.balls[i]
    if (b.mode !== "free") continue
    b.vx += dx * power * SPEED_SCALE
    b.vy += dy * power * SPEED_SCALE
  }
}

function activeBalls(world) {
  var n = 0
  for (var i = 0; i < world.balls.length; i++) if (world.balls[i].mode !== "gone") n++
  return n
}
