// tools/preview-stage.qml — headless render of the full overlay composition
// (backdrop, cabinet frame, table, HUD, vignette) for visual iteration.
// Mirrors PinballOverlay.qml's window layer without the Quickshell imports.
// Usage: QT_QPA_PLATFORM=offscreen qml6 tools/preview-stage.qml -- <outfile.png>
import QtQuick
import "../Table.js" as Table
import "../Game.js" as Game
import "../Neon.js" as Neon
import "../components"

Item {
  id: root
  width: 1280
  height: 800

  property string outfile: "stage.png"
  property var tableData: null
  property var gameData: null

  readonly property real margin: Math.round(Math.min(width, height) * 0.03)
  readonly property real hudWidth: Math.max(280, Math.min(420, width * 0.24))
  readonly property real scaleK: root.tableData
    ? Math.max(0.2, Math.min((width - hudWidth - margin * 3) / root.tableData.width,
                             (height - margin * 2) / root.tableData.height))
    : 1

  Rectangle {
    anchors.fill: parent
    color: Neon.bg
  }

  // Backdrop, mirrored from PinballOverlay.qml.
  Canvas {
    anchors.fill: parent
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
    width: (root.tableData ? root.tableData.width * root.scaleK : 0) + root.hudWidth + root.margin
    height: root.tableData ? root.tableData.height * root.scaleK : 0

    Item {
      id: cabinet
      width: root.tableData ? root.tableData.width * root.scaleK : 0
      height: parent.height

      Rectangle {
        anchors.fill: parent
        anchors.margins: -Math.round(root.margin * 0.4)
        radius: Math.round(root.margin * 0.25)
        color: "#04070f"
        border.width: 2
        border.color: Qt.alpha(Neon.metalDark, 0.8)
      }

      TableView {
        id: tv
        anchors.fill: parent
        table: root.tableData
        k: root.scaleK
        ballGlow: 0
      }
    }

    Hud {
      id: hudItem
      x: (root.tableData ? root.tableData.width * root.scaleK : 0) + root.margin
      width: root.hudWidth
      height: parent.height
      uiScale: Math.max(0.85, Math.min(1.35, root.hudWidth / 320))
      Component.onCompleted: if (root.gameData) refresh(root.gameData, null)
    }
  }

  // Vignette, mirrored from PinballOverlay.qml.
  Canvas {
    anchors.fill: parent
    opacity: 0.45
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

  Component.onCompleted: {
    var args = Qt.application.arguments
    var rest = args.slice(args.indexOf("--") + 1)
    if (rest.length > 0 && rest[0]) root.outfile = rest[0]
    root.tableData = Table.build()
    var g = Game.newGame({ balls: 3 })
    Game.beginBall(g)
    g.score = 1378250
    g.multiplier = 2
    root.gameData = g
    hudItem.refresh(g, null)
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
