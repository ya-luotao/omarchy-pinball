// tools/preview.qml — headless renderer for visual iteration and screenshots.
// Usage: QT_QPA_PLATFORM=offscreen qml6 tools/preview.qml -- <outfile.png> [scale] [debug|hud]
// Renders TableView with the built table (and optionally the HUD beside it)
// and grabs the result to a PNG.
import QtQuick
import "../Table.js" as Table
import "../Game.js" as Game
import "../Physics.js" as Physics
import "../components"

Item {
  id: root
  width: 520 * scaleFactor
  height: 940 * scaleFactor

  property real scaleFactor: 1.5
  property string outfile: "preview.png"
  property string mode: ""
  property var tableData: null
  property var gameData: null

  TableView {
    id: tv
    anchors.left: parent.left
    anchors.top: parent.top
    width: root.tableData ? root.tableData.width * root.scaleFactor : 0
    height: root.tableData ? root.tableData.height * root.scaleFactor : 0
    table: root.tableData
    k: root.scaleFactor
    showColliders: root.mode === "debug"
    ballGlow: 0
  }

  Hud {
    id: hudItem
    visible: root.mode === "hud"
    anchors.left: tv.right
    anchors.leftMargin: 24
    anchors.top: parent.top
    width: 300 * root.scaleFactor
    height: tv.height
    uiScale: root.scaleFactor
    Component.onCompleted: if (root.gameData) refresh(root.gameData, null)
  }

  Component.onCompleted: {
    var args = Qt.application.arguments
    var rest = args.slice(args.indexOf("--") + 1)
    if (rest.length > 0 && rest[0]) root.outfile = rest[0]
    if (rest.length > 1 && rest[1]) root.scaleFactor = parseFloat(rest[1])
    if (rest.length > 2) root.mode = rest[2]
    root.tableData = Table.build()
    if (root.mode === "ball") {
      // A ball mid-flight, so the trail and halo can be judged too.
      var W = Physics.makeWorld({
        width: root.tableData.width, height: root.tableData.height,
        ballRadius: root.tableData.ballRadius, drainY: root.tableData.drainY,
        gravity: 1250, drag: 0.05
      })
      W.colliders = root.tableData.colliders
      W.sensors = root.tableData.sensors
      W.flippers = [Physics.makeFlipper(root.tableData.flippers.left),
                    Physics.makeFlipper(root.tableData.flippers.right)]
      var b = Physics.makeBall(300, 500, root.tableData.ballRadius)
      b.vx = 700
      b.vy = -1500
      b.launched = true
      W.balls = [b]
      tv.world = W
      for (var s = 0; s < 26; s++) {
        Physics.stepWorld(W, 0.016)
        W.events.length = 0
        tv.sync(0.016)
      }
    }
    if (root.mode === "hud") {
      // Dress the HUD as mid-game: a mission accepted, some letters, a combo.
      var g = Game.newGame({ balls: 3 })
      Game.beginBall(g)
      Game.launched(g, 0.62)
      g.score = 1378250
      g.multiplier = 2
      g.combo = 3
      Game.handleEvent(g, { tag: "mtarget", id: "sel2", x: 40, y: 390 })
      Game.handleEvent(g, { tag: "rampRightDone", x: 400, y: 290 })
      Game.handleEvent(g, { tag: "lane", id: "laneD", sensor: { letter: "D" } })
      g.progress.rampRight = 1
      root.gameData = g
      hudItem.refresh(g, null)
    }
    root.width = tv.width + (root.mode === "hud" ? hudItem.width + 24 : 0)
    root.height = tv.height
    grabTimer.start()
  }

  Timer {
    id: grabTimer
    interval: 1500
    onTriggered: {
      root.grabToImage(function (result) {
        result.saveToFile(root.outfile)
        console.log("saved", root.outfile)
        Qt.quit()
      })
    }
  }
}
