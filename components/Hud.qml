import QtQuick
import "../Neon.js" as Neon
import "../Game.js" as Game

// The backglass: score, rank ladder, current mission and the running commentary.
// Text is pushed in by refresh() rather than bound to the game object, because
// a plain JS object cannot notify QML that a number changed.
Item {
  id: hud

  property string fontFamily: "monospace"
  property real uiScale: 1
  property int highScore: 0

  property string scoreText: "0"
  property string ballCaption: "OF 3"
  property int ballNumber: 1
  property string rankText: "CADET"
  property int rankIndex: 0
  property string multText: "x1"
  property string comboText: ""
  property string missionName: ""
  property string missionHint: ""
  property string missionClock: ""
  property real tiltLevel: 0
  property bool tilted: false
  property bool multiball: false
  property bool saveLit: false
  property int hyper: 0
  property bool xballLit: false
  property int fuel: 0
  property var goals: []
  property var lines: []
  property int lineCount: 0
  property real shownScore: 0       // lags the true score so it rolls up

  function px(v) { return Math.max(8, Math.round(v * hud.uiScale)) }

  function refresh(game, stats) {
    if (!game) return
    // The score rolls up to its target instead of snapping there, like a real
    // reel counter -- refresh() runs every frame, so the easing lives here.
    if (game.score < shownScore || game.score - shownScore > game.score * 0.5) shownScore = game.score
    else if (shownScore < game.score)
      shownScore = Math.min(game.score, shownScore + Math.max(1, (game.score - shownScore) * 0.16))
    // The original's readout has no thousands separators: bare lavender digits.
    scoreText = String(Math.round(shownScore))
    ballNumber = game.ball
    ballCaption = "OF " + game.ballsTotal + (game.extraBalls > 0 ? "  +" + game.extraBalls : "")
    rankText = Game.rankName(game)
    rankIndex = game.rank
    multText = "x" + game.multiplier
    comboText = game.combo >= 2 ? "COMBO x" + game.combo : ""
    missionName = Game.missionHeadline(game)
    missionHint = Game.missionHint(game)
    missionClock = (game.missionActive && game.missionTimeLeft > 0) ? Game.formatClock(game.missionTimeLeft) : ""
    tiltLevel = game.tilt
    tilted = game.tilted
    multiball = game.multiballActive
    saveLit = game.ballSaveLeft > 0 && game.state === "play"
    hyper = game.hyper || 0
    xballLit = game.xballLit === true
    fuel = game.fuel || 0
    goals = Game.missionLines(game)
    if (game.messages.length !== lineCount) {
      lineCount = game.messages.length
      var out = []
      for (var i = game.messages.length - 1; i >= 0 && out.length < 4; i--) out.push(game.messages[i])
      lines = out
    }
  }

  Rectangle {
    anchors.fill: parent
    color: Qt.rgba(0.03, 0.05, 0.11, 0.94)
    border.width: 1
    border.color: Qt.alpha(Neon.steelBlue, 0.4)
    radius: hud.px(6)
  }

  // The backglass is a sky, not a panel: stars and a smoulder of nebula
  // behind everything, the same sky the playfield bed wears.
  Canvas {
    id: sky
    anchors.fill: parent
    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var seed = 11
      function rnd() { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed / 0x7fffffff }
      function blob(bx, by, br, col, a) {
        var g = ctx.createRadialGradient(bx, by, 2, bx, by, br)
        g.addColorStop(0, col)
        g.addColorStop(1, "rgba(0,0,0,0)")
        ctx.globalAlpha = a
        ctx.fillStyle = g
        ctx.beginPath(); ctx.arc(bx, by, br, 0, Math.PI * 2); ctx.fill()
        ctx.globalAlpha = 1
      }
      blob(width * 0.15, height * 0.12, width * 0.55, "#3a3080", 0.5)
      blob(width * 0.9, height * 0.55, width * 0.4, "#6a2a38", 0.35)
      blob(width * 0.3, height * 0.9, width * 0.5, "#243a6a", 0.4)
      for (var i = 0; i < 90; i++) {
        ctx.fillStyle = "rgba(230,240,255," + (0.12 + rnd() * 0.5) + ")"
        ctx.beginPath()
        ctx.arc(rnd() * width, rnd() * height, 0.4 + rnd() * 1.0, 0, Math.PI * 2)
        ctx.fill()
      }
    }
  }

  Column {
    id: col
    anchors.fill: parent
    anchors.margins: hud.px(16)
    spacing: hud.px(10)

    // ---- backglass banner: the arched silver title over a shuttle with
    // solar-panel wings, the way the original's backglass leads with its name
    Canvas {
      id: banner
      width: parent.width
      height: hud.px(112)

      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var w = width, h = height

        // The ship, drawn first so the title's arc clears it: a dart wedge
        // with two solar-panel wings, climbing to the right. It dominates the
        // backglass the way the original's shuttle does.
        ctx.save()
        ctx.translate(w * 0.5, h * 0.62)
        ctx.rotate(-0.32)
        var s = w / 230
        function panel(px, py, pw, ph) {
          ctx.save()
          ctx.translate(px, py)
          ctx.beginPath()
          ctx.moveTo(0, 0)
          ctx.lineTo(pw - 8 * s, -6 * s)
          ctx.lineTo(pw, ph - 6 * s)
          ctx.lineTo(8 * s, ph)
          ctx.closePath()
          ctx.fillStyle = "#3a5a96"
          ctx.fill()
          ctx.strokeStyle = "#1c2c4c"
          ctx.lineWidth = 1.4
          ctx.stroke()
          ctx.strokeStyle = "rgba(16,26,46,0.7)"
          ctx.lineWidth = 1
          for (var gi = 1; gi < 4; gi++) {
            ctx.beginPath()
            ctx.moveTo(gi * pw / 4, -6 * s * (1 - gi / 4) + 0)
            ctx.lineTo(gi * pw / 4 + 8 * s, ph - 6 * s * (1 - gi / 4))
            ctx.stroke()
          }
          ctx.restore()
        }
        panel(-88 * s, -40 * s, 62 * s, 24 * s)
        panel(26 * s, 16 * s, 62 * s, 24 * s)
        // Engine glow, behind the tail.
        var eg = ctx.createRadialGradient(-44 * s, 0, 1, -44 * s, 0, 18 * s)
        eg.addColorStop(0, "rgba(255,190,90,0.95)")
        eg.addColorStop(1, "rgba(200,60,20,0)")
        ctx.fillStyle = eg
        ctx.beginPath(); ctx.arc(-44 * s, 0, 18 * s, 0, Math.PI * 2); ctx.fill()
        // The hull: a silver dart shading to slate underneath.
        var hull = ctx.createLinearGradient(0, -16 * s, 0, 16 * s)
        hull.addColorStop(0, "#d8dee8")
        hull.addColorStop(0.55, "#8a94a8")
        hull.addColorStop(1, "#3c4456")
        ctx.beginPath()
        ctx.moveTo(52 * s, 0)
        ctx.lineTo(-18 * s, -15 * s)
        ctx.lineTo(-40 * s, -8 * s)
        ctx.lineTo(-40 * s, 8 * s)
        ctx.lineTo(-18 * s, 15 * s)
        ctx.closePath()
        ctx.fillStyle = hull
        ctx.fill()
        ctx.strokeStyle = "#141a28"
        ctx.lineWidth = 1.4
        ctx.stroke()
        // Canopy.
        ctx.beginPath()
        ctx.ellipse(14 * s, -5 * s, 9 * s, 4.5 * s, -0.15, 0, Math.PI * 2)
        ctx.fillStyle = "#9ad0e8"
        ctx.fill()
        ctx.strokeStyle = "#24344a"
        ctx.lineWidth = 1
        ctx.stroke()
        ctx.restore()

        // The title, arched like the original's backglass: silver letters on
        // a wide ∩, each one standing on the curve.
        var title = "NEON CADET"
        ctx.font = "bold " + hud.px(19) + "px " + hud.fontFamily
        ctx.textAlign = "center"
        ctx.textBaseline = "middle"
        var R = w * 1.05
        var cx = w / 2, cy = h * 0.30 + R
        var span = 0.92
        for (var i = 0; i < title.length; i++) {
          var a = -span / 2 + span * (i / (title.length - 1))
          ctx.save()
          ctx.translate(cx + R * Math.sin(a), cy - R * Math.cos(a))
          ctx.rotate(a)
          ctx.lineWidth = 3
          ctx.strokeStyle = "rgba(10,12,24,0.85)"
          ctx.strokeText(title[i], 0, 0)
          ctx.fillStyle = "#e9edf5"
          ctx.fillText(title[i], 0, 0)
          ctx.restore()
        }
      }
    }

    // ---- score: the original's readout is a lavender LCD in a metal frame,
    // the player number boxed off to its left
    Rectangle {
      width: parent.width
      height: hud.px(84)
      color: Qt.rgba(0.01, 0.02, 0.05, 0.6)
      border.width: 2
      border.color: Qt.alpha(Neon.metalDark, 0.9)
      radius: hud.px(4)

      Rectangle {
        id: playerBox
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: hud.px(8)
        width: hud.px(30)
        color: "transparent"
        border.width: 2
        border.color: Qt.alpha(Neon.metalDark, 0.9)
        radius: hud.px(3)
        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: "1"
          color: "#bfa4fc"
          font.family: hud.fontFamily
          font.pixelSize: hud.px(24)
          font.bold: true
        }
      }

      Column {
        anchors.left: playerBox.right
        anchors.leftMargin: hud.px(12)
        anchors.right: ballBox.left
        anchors.rightMargin: hud.px(12)
        anchors.verticalCenter: parent.verticalCenter
        spacing: hud.px(2)

        Text {
          textFormat: Text.PlainText
          text: "SCORE"
          color: Qt.alpha(Neon.steel, 0.9)
          font.family: hud.fontFamily
          font.pixelSize: hud.px(11)
          font.letterSpacing: hud.px(3)
        }
        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: hud.scoreText
          color: "#bfa4fc"
          font.family: hud.fontFamily
          font.pixelSize: hud.px(34)
          font.bold: true
          horizontalAlignment: Text.AlignRight
          style: Text.Outline
          styleColor: Qt.alpha("#6a54c8", 0.5)
        }
        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: "BEST " + hud.highScore
          color: Qt.alpha(Neon.steel, 0.9)
          font.family: hud.fontFamily
          font.pixelSize: hud.px(11)
          horizontalAlignment: Text.AlignRight
        }
      }

      // The ball number sits in its own framed box off the right edge, where
      // the original backglass keeps it.
      Rectangle {
        id: ballBox
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: hud.px(8)
        width: hud.px(38)
        color: "transparent"
        border.width: 2
        border.color: Qt.alpha(Neon.metalDark, 0.9)
        radius: hud.px(3)

        Column {
          anchors.centerIn: parent
          spacing: 0
          Text {
            textFormat: Text.PlainText
            anchors.horizontalCenter: parent.horizontalCenter
            text: hud.ballNumber
            color: "#bfa4fc"
            font.family: hud.fontFamily
            font.pixelSize: hud.px(22)
            font.bold: true
          }
          Text {
            textFormat: Text.PlainText
            anchors.horizontalCenter: parent.horizontalCenter
            text: hud.ballCaption
            color: Qt.alpha(Neon.steel, 0.9)
            font.family: hud.fontFamily
            font.pixelSize: hud.px(8)
          }
        }
      }
    }

    // ---- multiplier / combo (the ball number lives beside the score now,
    // where the original backglass keeps it)
    Row {
      width: parent.width
      spacing: hud.px(8)

      Repeater {
        model: [
          { k: "BONUS", v: hud.multText, c: Neon.lime },
          { k: "CHAIN", v: hud.comboText === "" ? "—" : hud.comboText.replace("COMBO ", ""), c: Neon.violet }
        ]

        Rectangle {
          required property var modelData
          width: (col.width - hud.px(8)) / 2
          height: hud.px(44)
          color: Qt.rgba(1, 1, 1, 0.03)
          border.width: 1
          border.color: Qt.alpha(modelData.c, 0.35)
          radius: hud.px(3)

          Column {
            anchors.centerIn: parent
            spacing: 0
            Text {
              textFormat: Text.PlainText
              anchors.horizontalCenter: parent.horizontalCenter
              text: modelData.k
              color: Qt.alpha(modelData.c, 0.75)
              font.family: hud.fontFamily
              font.pixelSize: hud.px(9)
              font.letterSpacing: hud.px(1.5)
            }
            Text {
              textFormat: Text.PlainText
              anchors.horizontalCenter: parent.horizontalCenter
              text: modelData.v
              color: modelData.c
              font.family: hud.fontFamily
              font.pixelSize: hud.px(14)
              font.bold: true
            }
          }
        }
      }
    }

    // ---- cabinet lamps, like the classic info bar: ball save, the four
    // hyperspace lamps, extra ball, and the three fuel lights
    Rectangle {
      width: parent.width
      height: hud.px(30)
      color: Qt.rgba(1, 1, 1, 0.03)
      border.width: 1
      border.color: Qt.alpha(Neon.steelBlue, 0.3)
      radius: hud.px(3)

      Row {
        anchors.centerIn: parent
        spacing: hud.px(12)

        Repeater {
          model: [
            { label: "SAVE", on: hud.saveLit, c: Neon.gold },
            { label: "X-BALL", on: hud.xballLit, c: Neon.lime }
          ]

          Row {
            required property var modelData
            spacing: hud.px(4)
            Rectangle {
              width: hud.px(8); height: hud.px(8)
              radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: modelData.on ? modelData.c : Qt.alpha(modelData.c, 0.12)
              Behavior on color { ColorAnimation { duration: 160 } }
            }
            Text {
              textFormat: Text.PlainText
              text: modelData.label
              color: modelData.on ? modelData.c : Qt.alpha(Neon.steel, 0.5)
              font.family: hud.fontFamily
              font.pixelSize: hud.px(9)
              font.bold: modelData.on
              anchors.verticalCenter: parent.verticalCenter
            }
          }
        }

        Row {
          spacing: hud.px(4)
          Text {
            textFormat: Text.PlainText
            text: "HYPER"
            color: Qt.alpha(Neon.steel, 0.8)
            font.family: hud.fontFamily
            font.pixelSize: hud.px(9)
            anchors.verticalCenter: parent.verticalCenter
          }
          Repeater {
            model: 4
            Rectangle {
              required property int index
              width: hud.px(8); height: hud.px(8)
              radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: index < hud.hyper ? Neon.ice : Qt.alpha(Neon.ice, 0.12)
              Behavior on color { ColorAnimation { duration: 160 } }
            }
          }
        }

        Row {
          spacing: hud.px(4)
          Text {
            textFormat: Text.PlainText
            text: "FUEL"
            color: Qt.alpha(Neon.steel, 0.8)
            font.family: hud.fontFamily
            font.pixelSize: hud.px(9)
            anchors.verticalCenter: parent.verticalCenter
          }
          Repeater {
            model: 3
            Rectangle {
              required property int index
              width: hud.px(8); height: hud.px(8)
              radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: index < hud.fuel ? Neon.amber : Qt.alpha(Neon.amber, 0.12)
              Behavior on color { ColorAnimation { duration: 160 } }
            }
          }
        }
      }
    }

    // ---- mission: the original's message box is a black panel in a metal
    // frame with lavender text, so this one wears the same
    Rectangle {
      width: parent.width
      height: Math.max(hud.px(88), missionCol.implicitHeight + hud.px(20))
      color: Qt.rgba(0.01, 0.02, 0.05, 0.6)
      border.width: 2
      border.color: Qt.alpha(Neon.metalDark, 0.9)
      radius: hud.px(4)

      Column {
        id: missionCol
        anchors.centerIn: parent
        width: parent.width - hud.px(20)
        spacing: hud.px(6)

        Row {
          width: parent.width
          Text {
            textFormat: Text.PlainText
            width: parent.width - clock.width
            text: hud.missionName
            color: "#c8b0f8"
            font.family: hud.fontFamily
            font.pixelSize: hud.px(13)
            font.bold: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
          }
          Text {
            textFormat: Text.PlainText
            id: clock
            text: hud.missionClock
            color: hud.missionClock !== "" ? Neon.red : "transparent"
            font.family: hud.fontFamily
            font.pixelSize: hud.px(13)
            font.bold: true
          }
        }
        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: hud.missionHint
          color: "#a08ad4"
          font.family: hud.fontFamily
          font.pixelSize: hud.px(10)
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.WordWrap
        }

        Repeater {
          model: hud.goals

          Row {
            required property var modelData
            width: missionCol.width
            spacing: hud.px(6)

            Text {
              textFormat: Text.PlainText
              width: hud.px(92)
              text: modelData.label
              color: modelData.done ? Neon.lime : Qt.alpha(Neon.ice, 0.85)
              font.family: hud.fontFamily
              font.pixelSize: hud.px(10)
              elide: Text.ElideRight
            }
            Rectangle {
              width: missionCol.width - hud.px(150)
              height: hud.px(8)
              anchors.verticalCenter: parent.verticalCenter
              color: Qt.rgba(1, 1, 1, 0.06)
              radius: hud.px(2)

              Rectangle {
                width: parent.width * Math.min(1, modelData.have / Math.max(1, modelData.need))
                height: parent.height
                radius: parent.radius
                color: modelData.done ? Neon.lime : Neon.violet
                Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
              }
            }
            Text {
              textFormat: Text.PlainText
              text: modelData.have + "/" + modelData.need
              color: Qt.alpha(Neon.steel, 0.95)
              font.family: hud.fontFamily
              font.pixelSize: hud.px(10)
            }
          }
        }
      }
    }

    // ---- rank ladder
    Column {
      width: parent.width
      spacing: hud.px(3)

      Text {
        textFormat: Text.PlainText
        text: "RANK"
        color: Qt.alpha(Neon.steel, 0.9)
        font.family: hud.fontFamily
        font.pixelSize: hud.px(10)
        font.letterSpacing: hud.px(2)
      }

      Repeater {
        model: Game.RANKS

        Row {
          required property var modelData
          required property int index
          readonly property bool current: index === hud.rankIndex
          readonly property bool earned: index <= hud.rankIndex
          width: col.width
          spacing: hud.px(6)

          Rectangle {
            width: hud.px(6)
            height: hud.px(6)
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: current ? Neon.lime : (earned ? Qt.alpha(Neon.lime, 0.5) : Qt.alpha(Neon.steel, 0.25))
          }
          Text {
            textFormat: Text.PlainText
            text: modelData
            color: current ? Neon.lime : (earned ? Qt.alpha(Neon.ice, 0.7) : Qt.alpha(Neon.steel, 0.4))
            font.family: hud.fontFamily
            font.pixelSize: hud.px(current ? 12 : 10)
            font.bold: current
          }
        }
      }
    }

    // ---- tilt meter
    Column {
      width: parent.width
      spacing: hud.px(3)

      Text {
        textFormat: Text.PlainText
        text: hud.tilted ? "TILT — FLIPPERS DEAD" : "TILT"
        color: hud.tilted ? Neon.red : Qt.alpha(Neon.steel, 0.9)
        font.family: hud.fontFamily
        font.pixelSize: hud.px(10)
        font.letterSpacing: hud.px(2)
      }
      Rectangle {
        width: parent.width
        height: hud.px(6)
        color: Qt.rgba(1, 1, 1, 0.06)
        radius: hud.px(2)

        Rectangle {
          width: parent.width * Math.min(1, hud.tiltLevel)
          height: parent.height
          radius: parent.radius
          color: hud.tiltLevel > 0.6 ? Neon.red : Neon.amber
          Behavior on width { NumberAnimation { duration: 120 } }
        }
      }
    }

    // ---- running commentary
    Column {
      width: parent.width
      spacing: hud.px(1)

      Repeater {
        model: hud.lines

        Text {
          textFormat: Text.PlainText
          required property var modelData
          required property int index
          width: col.width
          text: modelData.text.replace(/,/g, "")
          color: modelData.kind === "good" ? Neon.lime
               : modelData.kind === "bad" ? Neon.red
               : Qt.alpha(Neon.ice, 0.8)
          opacity: Math.max(0.25, 1 - index * 0.11)
          font.family: hud.fontFamily
          font.pixelSize: hud.px(10)
          elide: Text.ElideRight
        }
      }
    }
  }

  // ---- keys, pinned to the bottom
  Column {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: hud.px(16)
    spacing: hud.px(2)

    Rectangle {
      width: parent.width
      height: 1
      color: Qt.alpha(Neon.steelBlue, 0.3)
    }
    Text {
      textFormat: Text.PlainText
      width: parent.width
      text: "SPACE plunger · Z / left flip · / right flip\nX . nudge · F2 new game · P pause · ESC quit"
      color: Qt.alpha(Neon.steel, 0.8)
      font.family: hud.fontFamily
      font.pixelSize: hud.px(10)
      wrapMode: Text.WordWrap
      lineHeight: 1.25
    }
  }
}
