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
  property string ballText: "1 / 3"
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
    scoreText = Game.formatScore(shownScore)
    ballText = game.ball + " / " + game.ballsTotal + (game.extraBalls > 0 ? "  +" + game.extraBalls : "")
      + (game.ballSaveLeft > 0 && game.state === "play" ? "  SAVE" : "")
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
      for (var i = game.messages.length - 1; i >= 0 && out.length < 9; i--) out.push(game.messages[i])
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

  Column {
    id: col
    anchors.fill: parent
    anchors.margins: hud.px(16)
    spacing: hud.px(12)

    // ---- title
    Row {
      width: parent.width
      spacing: hud.px(8)

      Rectangle {
        width: hud.px(4); height: hud.px(20)
        color: Neon.gold
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        textFormat: Text.PlainText
        text: "NEON CADET"
        color: "#e8e4f0"          // the original's header is silver, not gold
        font.family: hud.fontFamily
        font.pixelSize: hud.px(18)
        font.bold: true
        font.letterSpacing: hud.px(2)
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    // ---- score: the original's readout is a lavender LCD, not an amber one
    Rectangle {
      width: parent.width
      height: hud.px(84)
      color: Qt.rgba(0.62, 0.5, 0.98, 0.06)
      border.width: 1
      border.color: Qt.alpha("#8a78d8", 0.5)
      radius: hud.px(4)

      Column {
        anchors.centerIn: parent
        width: parent.width - hud.px(20)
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
          text: "BEST " + Game.formatScore(hud.highScore)
          color: Qt.alpha(Neon.steel, 0.9)
          font.family: hud.fontFamily
          font.pixelSize: hud.px(11)
          horizontalAlignment: Text.AlignRight
        }
      }
    }

    // ---- ball / multiplier / combo
    Row {
      width: parent.width
      spacing: hud.px(8)

      Repeater {
        model: [
          { k: "BALL", v: hud.ballText, c: Neon.amber },
          { k: "BONUS", v: hud.multText, c: Neon.lime },
          { k: "CHAIN", v: hud.comboText === "" ? "—" : hud.comboText.replace("COMBO ", ""), c: Neon.violet }
        ]

        Rectangle {
          required property var modelData
          width: (col.width - hud.px(16)) / 3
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

    // ---- mission: the original's message text is the same lavender as the
    // score, so the panel wears violet rather than neon magenta
    Rectangle {
      width: parent.width
      height: missionCol.implicitHeight + hud.px(20)
      color: Qt.rgba(0.55, 0.42, 0.9, 0.06)
      border.width: 1
      border.color: Qt.alpha(Neon.violet, 0.5)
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
          color: Qt.alpha(Neon.steel, 0.95)
          font.family: hud.fontFamily
          font.pixelSize: hud.px(10)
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
          text: modelData.text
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
