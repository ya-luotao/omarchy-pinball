import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Ui
import "Physics.js" as Physics
import "Table.js" as TableSpec
import "Game.js" as Game
import "Neon.js" as Neon
import "Safe.js" as Safe
import "components"

// NEON CADET — a full pinball table on the Omarchy shell overlay layer.
//
// Summon with:
//   omarchy-shell shell summon luotao.pinball '{}'
//   omarchy-shell shell summon luotao.pinball '{"balls": 5, "sound": false}'
//
// SPACE holds and releases the plunger, Z and / are the flippers, X and . shove
// the cabinet (three hard shoves and it tilts), F2 starts a fresh game, P
// pauses, F3 shows the collision geometry, ESC leaves the game where it stands
// so the next summon picks it back up.
Item {
  id: root

  // Injected by the shell's panel loader. These must stay writable — declaring
  // them readonly makes the injection throw before onLoaded finishes, and then
  // every summon silently does nothing.
  property var shell: null
  property var manifest: null
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  readonly property string statsPath: Quickshell.env("HOME") + "/.local/state/omarchy/pinball/stats.json"

  property bool opened: false
  property string fontFamily: Style.font.family
  property var stats: Game.parseStats("")

  property var table: null
  property var world: null
  property var game: null
  property var rails: ({})

  property bool paused: false
  property bool soundWanted: true
  property int ballsPerGame: 3
  property bool showColliders: false

  property bool charging: false
  property real charge: 0
  property bool ballReady: false

  property real shakeX: 0
  property real shakeY: 0
  property real flashLevel: 0
  property var lastSfxAt: ({})      // per-sound throttle, not a global one
  property real autoLaunchAt: 0     // ball save re-serve fires at this time

  // Mirrors of game state: bindings cannot watch a plain JS object, so the
  // frame loop copies out the few fields the view needs to react to.
  property string gameState: "none"
  property string bigText: ""
  property real bigTextLeft: 0
  property int scoreNow: 0
  property string rankNow: "CADET"

  // ------------------------------------------------------------------ set-up

  function buildWorld() {
    var T = TableSpec.build()
    var W = Physics.makeWorld({
      width: T.width, height: T.height,
      ballRadius: T.ballRadius, drainY: T.drainY,
      gravity: 1250, drag: 0.05
    })
    W.colliders = T.colliders
    W.sensors = T.sensors
    W.autoPlunge = T.autoPlunge
    W.flippers = [Physics.makeFlipper(T.flippers.left), Physics.makeFlipper(T.flippers.right)]

    // Ramps: the sensor at each mouth carries the rail the ball rides.
    var made = ({})
    for (var i = 0; i < T.rails.length; i++) {
      var spec = T.rails[i]
      made[spec.id] = Physics.makeRail(spec.id, spec.pts, spec.opts)
    }
    for (var s = 0; s < T.sensors.length; s++) {
      var sen = T.sensors[s]
      if (sen.railSpec) sen.rail = made[sen.railSpec]
    }
    root.rails = made
    root.table = T
    root.world = W
  }

  function newGame() {
    buildWorld()
    root.game = Game.newGame({ balls: root.ballsPerGame })
    Game.beginBall(root.game)
    serveBall()
    root.paused = false
  }

  function serveBall() {
    var T = root.table
    var b = Physics.makeBall(T.plunger.ballX, T.plunger.ballY, T.ballRadius)
    root.world.balls = [b]
    root.charge = 0
    root.charging = false
    root.autoLaunchAt = 0
    root.ballReady = true
    for (var i = 0; i < root.world.flippers.length; i++) root.world.flippers[i].live = true
  }

  function launchBall() {
    if (!root.ballReady || !root.world.balls.length) return
    var b = root.world.balls[0]
    if (b.mode !== "free") return
    // * 0.3 mirrors SPEED_SCALE in Physics.js -- keep in sync
    b.vy = -(1500 + 2900 * root.charge) * 0.3
    b.vx = 0
    b.launched = true
    root.ballReady = false
    root.charging = false
    Game.launched(root.game, root.charge)
    sfx("launch")
    kick(0, 3)
    tableView.kickPlunger()
    root.charge = 0
  }

  // The ball save's second half: the table serves the ball back and fires it
  // out again itself, at three-quarter power, like a real autolaunch.
  function autoRelaunch() {
    if (!root.world || !root.world.balls.length) { root.autoLaunchAt = 0; return }
    var b = root.world.balls[0]
    if (!b || b.mode !== "free") { root.autoLaunchAt = root.world.time + 0.25; return }
    b.vy = -(1500 + 2900 * 0.72)
    b.vx = 0
    b.launched = true
    root.ballReady = false
    root.charging = false
    sfx("launch")
    kick(0, 3)
    tableView.kickPlunger()
    root.autoLaunchAt = 0
  }

  // ----------------------------------------------------------------- effects

  function kick(x, y) {
    root.shakeX += x
    root.shakeY += y
  }

  function sfx(name) {
    if (!root.soundWanted) return
    // Throttled per sound, not across all of them: a bumper and a slingshot
    // landing together used to eat one of the two, and feedback that only
    // sometimes arrives is worse than none.
    var now = Date.now()
    if (root.lastSfxAt[name] && now - root.lastSfxAt[name] < 120) return
    root.lastSfxAt[name] = now
    var file = ""
    switch (name) {
    case "launch": file = "message.oga"; break
    case "flip": file = "camera-shutter.oga"; break
    case "sling": file = "audio-volume-change.oga"; break
    case "bumper": file = "bell.oga"; break
    case "bumper2": file = "bell.oga"; break
    case "bumper3": file = "bell.oga"; break
    case "drain": file = "trash-empty.oga"; break
    case "arm": file = "bell.oga"; break
    case "complete": file = "complete.oga"; break
    case "tilt": file = "dialog-warning.oga"; break
    case "over": file = "dialog-error.oga"; break
    case "target": file = "camera-shutter.oga"; break
    case "node": file = "audio-volume-change.oga"; break
    case "lane": file = "bell.oga"; break
    case "shift": file = "audio-volume-change.oga"; break
    case "tick": file = "camera-shutter.oga"; break
    case "eject": file = "power-plug.oga"; break
    default: file = "bell.oga"
    }
    // The bundled wavs come first: they are the machine's own voice, built to
    // sound like the classic table. The freedesktop set is the fallback for a
    // checkout without them.
    Quickshell.execDetached([
      "sh", "-c",
      'p="$1"; f="/usr/share/sounds/freedesktop/stereo/$2"; ' +
      'if [ -f "$p" ]; then s="$p"; elif [ -f "$f" ]; then s="$f"; else exit 0; fi; ' +
      'if command -v pw-play >/dev/null 2>&1; then exec pw-play "$s"; ' +
      'elif command -v paplay >/dev/null 2>&1; then exec paplay "$s"; fi',
      "sh", root.soundsDir + name + ".wav", file
    ])
  }

  // Each physics event gets a look as well as a score: sparks in the right
  // colour, a shove of the cabinet when it deserves one.
  function decorate(ev) {
    switch (ev.tag) {
    case "bumper":
      tableView.burst(ev.x, ev.y, Neon.gold, 7, 520)
      kick((Math.random() - 0.5) * 3, 1.5)
      break
    case "sling":
      tableView.burst(ev.x, ev.y, Neon.ice, 5, 480)
      kick((Math.random() - 0.5) * 2, 1)
      break
    case "mtarget":
      tableView.burst(ev.x, ev.y, Neon.amber, 9, 420)
      break
    case "node":
      tableView.burst(ev.x, ev.y, Neon.lime, 6, 380)
      break
    case "flipper":
      if (ev.impact > 900) tableView.burst(ev.x, ev.y, Neon.ice, 4, 300)
      break
    case "blackhole":
    case "wormhole":
      tableView.burst(ev.x, ev.y, Neon.violet, 16, 700)
      kick(0, 4)
      break
    case "eject":
      tableView.burst(ev.x, ev.y, Neon.magenta, 20, 900)
      kick(0, 6)
      sfx("eject")
      break
    case "rampRightDone":
      tableView.burst(ev.x, ev.y, Neon.magenta, 12, 560)
      break
    case "skill":
      tableView.burst(ev.x, ev.y, Neon.lime, 24, 800)
      root.flashLevel = 0.6
      break
    case "drain":
      tableView.burst(ev.x, ev.y, Neon.red, 14, 500)
      kick(0, 8)
      break
    case "clack":
      tableView.burst(ev.x, ev.y, Neon.ice, 5, 340)
      break
    case "hyperspace":
      tableView.burst(ev.x, ev.y, Neon.ice, 18, 800)
      kick(3, -5)
      break
    case "gravitywell":
      tableView.burst(ev.x, ev.y, Neon.violet, 16, 700)
      kick(2, -4)
      break
    case "kicker":
      tableView.burst(ev.x, ev.y, Neon.steel, 12, 600)
      break
    case "xball":
      tableView.burst(ev.x, ev.y, Neon.lime, 18, 700)
      root.flashLevel = 0.5
      break
    }
  }

  function runRequests() {
    var reqs = root.game.requests
    while (reqs.length) {
      var r = reqs.shift()
      switch (r.type) {
      case "multiball":
        startMultiball(r.count)
        break
      case "sfx":
        sfx(r.name)
        break
      case "xballOn":
        root.table.xball.active = true
        break
      case "xballOff":
        root.table.xball.active = false
        break
      case "wormholeOn":
        setWormholes(true)
        break
      case "wormholeOff":
        setWormholes(false)
        break
      }
    }
  }

  function setWormholes(on) {
    var list = root.table ? root.table.sensors : []
    for (var i = 0; i < list.length; i++) {
      if (list[i].tag === "wormhole") list[i].active = on
    }
  }

  function startMultiball(count) {
    var T = root.table
    var want = Math.min(3, Math.max(2, count))
    var extra = want - Physics.activeBalls(root.world)
    for (var i = 0; i < extra && root.world.balls.length < 3; i++) {
      var spot = T.multiballSpawns[i % T.multiballSpawns.length]
      var b = Physics.makeBall(spot[0], spot[1], T.ballRadius)
      b.vx = (Math.random() - 0.5) * 700
      b.vy = -600
      b.launched = true
      root.world.balls.push(b)
    }
    root.game.multiballActive = true
    Game.say(root.game, "MULTIBALL — 2X SCORING", "good")
    Game.shout(root.game, "MULTIBALL", 2.0)
    root.flashLevel = 0.8
  }

  // -------------------------------------------------------------- frame loop

  property double drainAt: 0
  property double lastTickAt: 0
  // Where the bundled retro wavs live; sfx() falls back to freedesktop sounds
  // when they are missing or no player is installed.
  readonly property string soundsDir: String(Qt.resolvedUrl("sounds/")).replace(/^file:\/\//, "")

  function frame(dt) {
    if (!root.opened || !root.world || !root.game) return
    var step = Math.min(0.05, dt)

    if (root.charging && root.ballReady) root.charge = Math.min(1, root.charge + step * 1.2)

    if (!root.paused && root.game.state !== "over") {
      Physics.stepWorld(root.world, step)
      var evs = root.world.events
      for (var i = 0; i < evs.length; i++) {
        Game.handleEvent(root.game, evs[i])
        decorate(evs[i])
      }
      evs.length = 0
      Game.tick(root.game, step)
      runRequests()

      // Flippers die on tilt and wake up with the next ball.
      var live = !root.game.tilted
      for (var f = 0; f < root.world.flippers.length; f++) root.world.flippers[f].live = live

      if (root.game.multiballActive && Physics.activeBalls(root.world) < 2) {
        root.game.multiballActive = false
        Game.say(root.game, "MULTIBALL OVER")
      }
      tableView.multiball = root.game.multiballActive
      tableView.attract = root.ballReady && !root.paused
      tableView.setHints(Game.shotHints(root.game))
      // During the bonus tally the lane lamps sweep in step with the ticks,
      // like the classic table counting down its lights after a drain.
      var tallying = root.game.state === "drained" && !root.game.tilted
      tableView.setLaneState(root.game.lanes,
        tallying ? Math.floor((root.world.time - root.drainAt) / 0.18) % 4 : root.game.litLane,
        tallying || (!root.game.tilted && (root.game.state === "play" || root.game.state === "ready")),
        tallying)

      if (root.game.state === "play" && Physics.activeBalls(root.world) === 0) {
        // A drain inside the ball-save window comes straight back out; the
        // game state never leaves "play", so the mission and its clock carry on.
        if (Game.ballSaved(root.game)) {
          serveBall()
          root.autoLaunchAt = root.world.time + 0.8
        } else {
          root.game.state = "drained"
          root.drainAt = root.world.time
          root.lastTickAt = 0
          sfx("drain")
          // The classic end-of-ball ritual: the bonus tallies up while the
          // table ticks. A tilt forfeits it, same as the real machine.
          if (!root.game.tilted) Game.shout(root.game, "BONUS x" + root.game.multiplier, 1.5)
        }
      }
      if (root.autoLaunchAt > 0 && root.world.time >= root.autoLaunchAt) autoRelaunch()
      if (root.game.state === "drained") {
        var since = root.world.time - root.drainAt
        if (!root.game.tilted && since < 1.4 && since - root.lastTickAt >= 0.18) {
          root.lastTickAt = since
          sfx("tick")
        }
        if (since > 1.6) {
          var outcome = Game.endBall(root.game)
          if (outcome === "next") serveBall()
          else finishGame()
        }
      }
    }

    // Shake and flash decay on the render clock; both are pure decoration.
    root.shakeX *= Math.max(0, 1 - step * 9)
    root.shakeY *= Math.max(0, 1 - step * 9)
    if (Math.abs(root.shakeX) < 0.05) root.shakeX = 0
    if (Math.abs(root.shakeY) < 0.05) root.shakeY = 0
    if (root.flashLevel > 0) root.flashLevel = Math.max(0, root.flashLevel - step * 2.4)

    root.gameState = root.game.state
    root.bigText = root.game.bigText
    root.bigTextLeft = root.game.bigTextLeft
    root.scoreNow = root.game.score
    root.rankNow = Game.rankName(root.game)

    tableView.setCharge(root.charge)
    tableView.decayKick(step)
    tableView.setHoleArmed(root.game.missionArmed)
    tableView.sync(step)
    hud.refresh(root.game, root.stats)
  }

  function finishGame() {
    root.stats = Game.recordGame(root.stats, root.game, Qt.formatDateTime(new Date(), "yyyy-MM-dd"))
    Quickshell.execDetached(Game.persistCommand(root.statsPath, root.stats))
    sfx("over")
    Quickshell.execDetached([
      root.omarchyPath + "/bin/omarchy-notification-send",
      "Neon Cadet — game over",
      Game.formatScore(root.game.score) + " · " + Game.rankName(root.game)
    ])
  }

  FrameAnimation {
    running: root.opened && root.world !== null
    onTriggered: root.frame(frameTime)
  }

  // The stats file is read through a bounded helper rather than FileView,
  // because FileView would hand the whole file to the shell before any cap
  // could apply -- and this overlay is keepLoaded, so it is resident for the
  // whole session. See Safe.readCommand. The FileView below stays only as a
  // change notifier and never retains content.
  Process {
    id: statsReader
    command: Safe.readCommand(root.statsPath, Safe.LIMITS.document)
    stdout: StdioCollector {
      onStreamFinished: root.stats = Game.parseStats(Safe.capDocument(this.text, Safe.LIMITS.document))
    }
    // No file yet is the normal first-run case, not something to log.
    stderr: StdioCollector {}
  }

  function reloadStats() {
    statsReader.running = false
    statsReader.running = true
  }

  FileView {
    path: root.statsPath
    watchChanges: true
    // preload:false and blockAllReads together are what keep this a pure
    // notifier: without preload:false the view reads the file in full the
    // moment the path is assigned, before blockAllReads reaches the C++ side,
    // so a shell started with an already-huge file would still retain it.
    preload: false
    blockAllReads: true
    printErrors: false
    onFileChanged: root.reloadStats()
  }

  // A watch established for a file that does not exist yet never fires, so
  // read once at startup as well.
  Component.onCompleted: root.reloadStats()

  // ------------------------------------------------------- overlay lifecycle

  // A summon payload carries JSON from any local process, so it is bounded
  // before it is parsed and every field is checked rather than taken: the
  // font family is handed straight to Qt, and balls per game sizes a game.
  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(Safe.capDocument(payloadJson || "{}", Safe.LIMITS.payload) || "{}") }
    catch (e) { payload = ({}) }
    if (!payload || typeof payload !== "object") payload = ({})
    var family = Safe.bounded(payload.fontFamily, Safe.LIMITS.fontFamily)
    if (family !== "") root.fontFamily = family
    if (payload.sound !== undefined) root.soundWanted = payload.sound !== false
    var balls = Number(payload.balls)
    if (isFinite(balls) && balls >= 1 && balls <= 9) root.ballsPerGame = Math.round(balls)

    root.reloadStats()
    // A game left mid-ball is picked back up; only a finished or missing one
    // starts fresh. Quitting to answer a message should not cost a ball.
    if (!root.game || root.game.state === "over" || payload.restart === true) newGame()
    root.paused = false
    root.opened = true
    Qt.callLater(function () { keys.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    root.paused = true
  }

  function dismiss() {
    close()
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "luotao.pinball")
  }

  function toggle() {
    if (root.opened) dismiss()
    else open("{}")
  }

  // ------------------------------------------------------------------ window

  PanelWindow {
    id: panel
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "pinball-table"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    readonly property real margin: Math.round(Math.min(width, height) * 0.03)
    readonly property real hudWidth: Math.max(280, Math.min(420, width * 0.24))
    readonly property real scaleK: root.table
      ? Math.max(0.2, Math.min((width - hudWidth - margin * 3) / root.table.width,
                               (height - margin * 2) / root.table.height))
      : 1

    Rectangle {
      anchors.fill: parent
      color: Neon.bg
    }

    // Backdrop: deep space and a smoulder of nebula behind the cabinet, the
    // same sky the backglass wears -- a cabinet needs a room to stand in, and
    // this machine's room is space, not a synthwave grid.
    Canvas {
      anchors.fill: parent
      renderTarget: Canvas.Image
      renderStrategy: Canvas.Threaded
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var g = ctx.createRadialGradient(width * 0.5, height * 0.42, 40, width * 0.5, height * 0.42, Math.max(width, height) * 0.7)
        g.addColorStop(0, Neon.rgba(Neon.steelBlue, 0.16))
        g.addColorStop(0.55, Neon.rgba("#081226", 0.5))
        g.addColorStop(1, Neon.rgba(Neon.bg, 1))
        ctx.fillStyle = g
        ctx.fillRect(0, 0, width, height)

        function blob(bx, by, br, col, a) {
          var bg2 = ctx.createRadialGradient(bx, by, 2, bx, by, br)
          bg2.addColorStop(0, col)
          bg2.addColorStop(1, "rgba(0,0,0,0)")
          ctx.globalAlpha = a
          ctx.fillStyle = bg2
          ctx.beginPath(); ctx.arc(bx, by, br, 0, Math.PI * 2); ctx.fill()
          ctx.globalAlpha = 1
        }
        blob(width * 0.18, height * 0.22, width * 0.32, "#2c2a6e", 0.5)
        blob(width * 0.86, height * 0.62, width * 0.28, "#5a2430", 0.4)
        blob(width * 0.55, height * 0.9, width * 0.3, "#1c2c56", 0.45)
        // The red giant that hangs over the table's arch, out in the room too.
        blob(width * 0.9, height * 0.1, width * 0.1, "#8a3a28", 0.5)

        var seed = 5
        function rnd() { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed / 0x7fffffff }
        for (var i = 0; i < 170; i++) {
          ctx.fillStyle = "rgba(230,240,255," + (0.1 + rnd() * 0.5) + ")"
          ctx.beginPath()
          ctx.arc(rnd() * width, rnd() * height, 0.5 + rnd() * 1.2, 0, Math.PI * 2)
          ctx.fill()
        }
      }
    }

    Item {
      id: stage
      anchors.centerIn: parent
      width: (root.table ? root.table.width * panel.scaleK : 0) + panel.hudWidth + panel.margin
      height: root.table ? root.table.height * panel.scaleK : 0

      // ---- cabinet + playfield
      Item {
        id: cabinet
        width: root.table ? root.table.width * panel.scaleK : 0
        height: parent.height
        x: root.shakeX
        y: root.shakeY

        Rectangle {
          anchors.fill: parent
          anchors.margins: -Math.round(panel.margin * 0.4)
          radius: Math.round(panel.margin * 0.25)
          color: "#04070f"
          border.width: 2
          border.color: Qt.alpha(Neon.metalDark, 0.8)
        }

        TableView {
          id: tableView
          anchors.fill: parent
          table: root.table
          world: root.world
          k: panel.scaleK
          showColliders: root.showColliders
          onShowCollidersChanged: repaintFloor()
        }

        // Big event text, right over the playfield like the real thing.
        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          anchors.verticalCenterOffset: -parent.height * 0.12
          text: root.bigText
          visible: root.bigTextLeft > 0
          color: Neon.gold
          font.family: root.fontFamily
          font.pixelSize: Math.round(parent.width * 0.1)
          font.bold: true
          font.letterSpacing: Math.round(parent.width * 0.012)
          style: Text.Outline
          styleColor: Qt.alpha("#3a2400", 0.9)
          opacity: Math.min(1, root.bigTextLeft * 1.6)
          scale: 1 + Math.max(0, root.bigTextLeft - 1.2) * 0.5
        }

        // Tilt / plunger readouts along the bottom of the cabinet.
        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Math.round(parent.height * 0.012)
          spacing: Math.round(parent.width * 0.03)

          Text {
            textFormat: Text.PlainText
            text: root.ballReady ? "HOLD SPACE" : ""
            color: Qt.alpha(Neon.amber, 0.9)
            font.family: root.fontFamily
            font.pixelSize: Math.round(cabinet.width * 0.026)
            font.bold: true
            // Arcade blink while the plunger waits, like the real attract text.
            SequentialAnimation on opacity {
              loops: Animation.Infinite
              running: root.ballReady
              NumberAnimation { to: 0.25; duration: 420 }
              NumberAnimation { to: 1; duration: 420 }
            }
          }
          Rectangle {
            width: Math.round(cabinet.width * 0.3)
            height: Math.round(cabinet.width * 0.018)
            anchors.verticalCenter: parent.verticalCenter
            visible: root.ballReady
            color: Qt.rgba(1, 1, 1, 0.06)
            border.width: 1
            border.color: Qt.alpha(Neon.amber, 0.5)

            Rectangle {
              width: parent.width * root.charge
              height: parent.height
              color: root.charge > 0.85 ? Neon.red : Neon.amber
              opacity: 0.85
            }
          }
        }
      }

      Hud {
        id: hud
        x: (root.table ? root.table.width * panel.scaleK : 0) + panel.margin
        width: panel.hudWidth
        height: parent.height
        fontFamily: root.fontFamily
        uiScale: Math.max(0.85, Math.min(1.35, panel.hudWidth / 320))
        highScore: Game.highScore(root.stats)
      }
    }

    // ---- full-screen flash on the loud moments
    Rectangle {
      anchors.fill: parent
      color: Neon.ice
      opacity: root.flashLevel * 0.18
      visible: root.flashLevel > 0.01
    }

    // ---- a soft vignette for focus, drawn once and left alone. No scanlines:
    // the original's screen is bright and clean, and the table's own texture
    // is doing the talking now.
    Canvas {
      anchors.fill: parent
      opacity: 0.45
      renderTarget: Canvas.Image
      renderStrategy: Canvas.Threaded
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var v = ctx.createRadialGradient(width / 2, height / 2, Math.min(width, height) * 0.38,
                                         width / 2, height / 2, Math.max(width, height) * 0.78)
        v.addColorStop(0, "rgba(0,0,0,0)")
        v.addColorStop(1, "rgba(0,0,0,0.6)")
        ctx.fillStyle = v
        ctx.fillRect(0, 0, width, height)
      }
    }

    // ---- attract / pause / game over cards
    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0.01, 0.02, 0.05, 0.82)
      visible: root.paused || root.gameState === "over"

      Column {
        anchors.centerIn: parent
        spacing: Math.round(panel.height * 0.02)

        Text {
          textFormat: Text.PlainText
          anchors.horizontalCenter: parent.horizontalCenter
          text: root.paused ? "PAUSED" : "GAME OVER"
          color: "#bfa4fc"
          font.family: root.fontFamily
          font.pixelSize: Math.round(panel.height * 0.09)
          font.bold: true
          font.letterSpacing: Math.round(panel.height * 0.012)
          style: Text.Outline
          styleColor: Qt.alpha("#2a1c58", 0.85)
        }
        Text {
          textFormat: Text.PlainText
          anchors.horizontalCenter: parent.horizontalCenter
          visible: root.game !== null
          text: Game.formatScore(root.scoreNow) + "   ·   " + root.rankNow
          color: Neon.ice
          font.family: root.fontFamily
          font.pixelSize: Math.round(panel.height * 0.035)
        }
        Text {
          textFormat: Text.PlainText
          anchors.horizontalCenter: parent.horizontalCenter
          visible: !root.paused && root.gameState === "over" && Game.highScore(root.stats) <= root.scoreNow
          text: "NEW HIGH SCORE"
          color: Neon.lime
          font.family: root.fontFamily
          font.pixelSize: Math.round(panel.height * 0.028)
          font.bold: true
        }
        // The classic attract screen's high-score roll, three deep. The game
        // just played has already been recorded into root.stats, so the row
        // matching the final score is the one to light up.
        Column {
          anchors.horizontalCenter: parent.horizontalCenter
          visible: !root.paused && root.gameState === "over" && root.stats.best.length > 0
          spacing: Math.round(panel.height * 0.006)

          Text {
            textFormat: Text.PlainText
            anchors.horizontalCenter: parent.horizontalCenter
            text: "— HIGH SCORES —"
            color: Qt.alpha(Neon.gold, 0.85)
            font.family: root.fontFamily
            font.pixelSize: Math.round(panel.height * 0.02)
            font.letterSpacing: Math.round(panel.height * 0.004)
          }
          Repeater {
            model: root.stats.best.slice(0, 3)

            Text {
              textFormat: Text.PlainText
              required property var modelData
              required property int index
              readonly property bool thisGame: modelData.score === root.scoreNow
              anchors.horizontalCenter: parent.horizontalCenter
              text: (index + 1) + ".  " + Game.formatScore(modelData.score)
                  + "  " + Game.RANKS[Math.min(modelData.rank, Game.RANKS.length - 1)]
              color: thisGame ? Neon.lime : Qt.alpha(Neon.ice, 0.75)
              font.family: root.fontFamily
              font.pixelSize: Math.round(panel.height * 0.02)
              font.bold: thisGame
            }
          }
        }
        Text {
          textFormat: Text.PlainText
          anchors.horizontalCenter: parent.horizontalCenter
          text: root.paused ? "P to resume · ESC to leave"
                            : "SPACE or F2 for a new game · ESC to leave"
          color: Qt.alpha(Neon.steel, 0.95)
          font.family: root.fontFamily
          font.pixelSize: Math.round(panel.height * 0.022)
        }
      }
    }

    // ------------------------------------------------------------- the keys

    Item {
      id: keys
      anchors.fill: parent
      focus: true

      function flip(side, down) {
        if (!root.world) return
        root.world.flippers[side].pressed = down
        // Pressing a flipper also walks the lit top lane one over, like the
        // classic table: that is how you aim the skill shot.
        if (down && !root.paused && root.game) Game.rotateLanes(root.game, side === 0 ? -1 : 1)
        // The solenoid clack is half the feel of a real flipper button.
        if (down && !root.paused && root.game && root.game.state === "play" && !root.game.tilted) sfx("flip")
      }

      function shove(dx, dy) {
        if (!root.world || !root.game || root.paused) return
        if (root.game.tilted) return
        Physics.nudge(root.world, dx, dy, 260)
        root.kick(dx * 9, dy * 9 - 2)
        Game.nudge(root.game)
      }

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function (event) {
        event.accepted = true
        switch (event.key) {
        case Qt.Key_Escape:
        case Qt.Key_Q:
          root.dismiss()
          return
        case Qt.Key_Space:
          if (event.isAutoRepeat) return
          if (!root.game || root.game.state === "over") { root.newGame(); return }
          if (root.paused) { root.paused = false; return }
          if (root.ballReady) root.charging = true
          return
        case Qt.Key_F2:
          root.newGame()
          return
        case Qt.Key_P:
          if (root.game && root.game.state !== "over") root.paused = !root.paused
          return
        case Qt.Key_F3:
          root.showColliders = !root.showColliders
          return
        case Qt.Key_M:
          root.soundWanted = !root.soundWanted
          if (root.game) Game.say(root.game, root.soundWanted ? "SOUND ON" : "SOUND OFF")
          return
        case Qt.Key_Z:
        case Qt.Key_Left:
        case Qt.Key_A:
          if (event.isAutoRepeat) return
          flip(0, true)
          return
        case Qt.Key_Slash:
        case Qt.Key_Right:
        case Qt.Key_L:
          if (event.isAutoRepeat) return
          flip(1, true)
          return
        case Qt.Key_X:
          if (event.isAutoRepeat) return
          shove(-1, -0.35)
          return
        case Qt.Key_Period:
          if (event.isAutoRepeat) return
          shove(1, -0.35)
          return
        case Qt.Key_Up:
          if (event.isAutoRepeat) return
          shove(0, -1)
          return
        }
        event.accepted = false
      }

      Keys.onReleased: function (event) {
        if (event.isAutoRepeat) return
        switch (event.key) {
        case Qt.Key_Space:
          if (root.charging) root.launchBall()
          event.accepted = true
          return
        case Qt.Key_Z:
        case Qt.Key_Left:
        case Qt.Key_A:
          flip(0, false)
          event.accepted = true
          return
        case Qt.Key_Slash:
        case Qt.Key_Right:
        case Qt.Key_L:
          flip(1, false)
          event.accepted = true
          return
        }
      }
    }
  }
}
