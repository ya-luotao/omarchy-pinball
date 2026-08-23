// Loads the QML JS modules outside QML. They are plain ECMAScript with no Qt
// dependencies precisely so the table can be simulated headlessly.
const fs = require("fs")
const vm = require("vm")
const path = require("path")

function load(file) {
  const ctx = { console, Math, JSON, Date, parseInt, parseFloat, isFinite, Array, Object, String, Number }
  vm.createContext(ctx)
  vm.runInContext(fs.readFileSync(path.join(__dirname, "..", file), "utf8"), ctx, { filename: file })
  return ctx
}

// Mirror of PinballOverlay.buildWorld(), kept in step by hand.
function buildWorld(TableSpec, Physics) {
  const T = TableSpec.build()
  const W = Physics.makeWorld({
    width: T.width, height: T.height,
    ballRadius: T.ballRadius, drainY: T.drainY,
    gravity: 1250, drag: 0.05
  })
  W.colliders = T.colliders
  W.sensors = T.sensors
  W.autoPlunge = T.autoPlunge
  W.flippers = [Physics.makeFlipper(T.flippers.left), Physics.makeFlipper(T.flippers.right)]
  const rails = {}
  for (const spec of T.rails) rails[spec.id] = Physics.makeRail(spec.id, spec.pts, spec.opts)
  for (const sen of T.sensors) if (sen.railSpec) sen.rail = rails[sen.railSpec]
  return { T, W }
}

function serve(T, Physics, W) {
  const b = Physics.makeBall(T.plunger.ballX, T.plunger.ballY, T.ballRadius)
  W.balls = [b]
  return b
}

module.exports = { load, buildWorld, serve }
