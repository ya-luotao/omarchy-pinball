import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Game.js" as Game
import "Safe.js" as Safe

// Bar widget: a small plunger-and-ball glyph. Click for the score board and
// the coin slot; middle-click drops straight into a game.
Panel {
  id: root
  moduleName: "luotao.pinball"
  ipcTarget: "luotao.pinball"
  manageIpc: false

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  readonly property string statsPath: Quickshell.env("HOME") + "/.local/state/omarchy/pinball/stats.json"
  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color dim: Qt.darker(foreground, 1.55)

  property var stats: Game.parseStats("")
  readonly property int best: Game.highScore(stats)
  // The summary is built from stats-file values, and it is the one string that
  // leaves this file for a Text this plugin does not own -- the panel hero and
  // the bar tooltip. Clamped fields mean it cannot carry markup today; running
  // it through plainLabel is what keeps that true if the summary ever grows a
  // field that is not a number.
  readonly property string summary: Safe.plainLabel(Game.statsSummary(stats))

  property int chosenBalls: Number(setting("balls", 3))
  property bool soundOn: setting("sound", true) !== false

  function persistSetting(key, value) {
    var entry = { id: root.moduleName }
    for (var k in root.settings) if (k !== "id") entry[k] = root.settings[k]
    entry[key] = value
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function chooseBalls(n) {
    chosenBalls = n
    persistSetting("balls", n)
  }

  function toggleSound() {
    soundOn = !soundOn
    persistSetting("sound", soundOn)
  }

  function play(restart) {
    var payload = JSON.stringify({
      balls: root.chosenBalls,
      sound: root.soundOn,
      restart: restart === true,
      fontFamily: root.fontFamily
    })
    if (root.bar && root.bar.shell && typeof root.bar.shell.summon === "function")
      root.bar.shell.summon("luotao.pinball", payload)
    else
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "luotao.pinball", payload])
    root.close()
  }

  // A watch established while the file does not exist yet never fires, so the
  // board is reloaded every time it is actually looked at.
  onOpenedChanged: if (opened) root.reloadStats()

  // The stats file is read through a bounded helper rather than FileView,
  // because FileView would hand the whole file to the shell before any cap
  // could apply -- and this widget lives in the bar for the whole session.
  // See Safe.readCommand. The FileView below stays only as a change notifier
  // and never retains content.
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
    // so a bar started with an already-huge file would still retain it.
    preload: false
    blockAllReads: true
    printErrors: false
    onFileChanged: root.reloadStats()
  }

  // A watch established for a file that does not exist yet never fires, so
  // read once at startup as well.
  Component.onCompleted: root.reloadStats()

  IpcHandler {
    target: root.ipcTarget

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function play(): string { root.play(false); return "ok" }
    function restart(): string { root.play(true); return "ok" }
    function status(): string {
      return JSON.stringify({
        highScore: root.best,
        bestRank: Game.RANKS[Math.min(root.stats.bestRank, Game.RANKS.length - 1)],
        games: root.stats.games,
        balls: root.chosenBalls
      })
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: "Neon Cadet — " + root.summary

    iconComponent: Component {
      Item {
        Canvas {
          anchors.centerIn: parent
          width: Style.space(14)
          height: Style.space(14)

          readonly property color stroke: root.barForeground
          onStrokeChanged: requestPaint()

          onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var w = width, h = height
            ctx.strokeStyle = stroke
            ctx.fillStyle = stroke
            ctx.lineWidth = 1.3
            ctx.lineCap = "round"
            // Cabinet arch and shooter lane: the table in eight strokes.
            ctx.beginPath()
            ctx.arc(w * 0.5, h * 0.42, w * 0.36, Math.PI, Math.PI * 2, false)
            ctx.stroke()
            ctx.beginPath()
            ctx.moveTo(w * 0.14, h * 0.42)
            ctx.lineTo(w * 0.14, h * 0.78)
            ctx.moveTo(w * 0.86, h * 0.42)
            ctx.lineTo(w * 0.86, h * 0.78)
            ctx.stroke()
            // Flippers.
            ctx.beginPath()
            ctx.moveTo(w * 0.26, h * 0.74)
            ctx.lineTo(w * 0.44, h * 0.86)
            ctx.moveTo(w * 0.74, h * 0.74)
            ctx.lineTo(w * 0.56, h * 0.86)
            ctx.stroke()
            // The ball.
            ctx.beginPath()
            ctx.arc(w * 0.5, h * 0.4, Math.max(1.4, w * 0.11), 0, Math.PI * 2)
            ctx.fill()
          }
        }
      }
    }

    onPressed: function (b) {
      if (b === Qt.MiddleButton) root.play(false)
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(320))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(460))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent

      onCloseRequested: root.close()
      onReturnRequested: root.play(false)
      onTextKey: function (text) {
        var k = String(text || "").toLowerCase()
        if (k === "3") root.chooseBalls(3)
        else if (k === "5") root.chooseBalls(5)
        else if (k === "s") root.toggleSound()
        else if (k === "n") root.play(true)
        else if (k === "p" || k === " ") root.play(false)
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(12)

        PanelHero {
          width: parent.width
          title: "Neon Cadet"
          meta: root.summary
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        // Score board: the eight best runs, rank included, because in this
        // game the rank is the real trophy.
        Column {
          width: parent.width
          spacing: Style.space(3)

          PanelSectionHeader {
            width: parent.width
            text: "High scores"
            foreground: root.dim
            fontFamily: root.fontFamily
          }

          Text {
            textFormat: Text.PlainText
            visible: !root.stats.best || root.stats.best.length === 0
            text: "No games logged yet — middle-click to launch."
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Repeater {
            model: root.stats.best || []

            Row {
              required property var modelData
              required property int index
              width: column.width
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                width: Style.space(18)
                text: (index + 1) + "."
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }
              Text {
                textFormat: Text.PlainText
                width: Style.space(78)
                text: Game.formatScore(modelData.score)
                color: index === 0 ? Color.accent : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                horizontalAlignment: Text.AlignRight
              }
              Text {
                textFormat: Text.PlainText
                text: Game.RANKS[Math.min(modelData.rank || 0, Game.RANKS.length - 1)]
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }
          }
        }

        PanelSeparator { width: parent.width }

        Flow {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: [3, 5]

            Button {
              required property int modelData
              text: modelData + " balls"
              bordered: true
              selected: root.chosenBalls === modelData
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.chooseBalls(modelData)
            }
          }

          Button {
            text: root.soundOn ? "Sound on" : "Sound off"
            bordered: true
            selected: root.soundOn
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.toggleSound()
          }
        }

        Flow {
          width: parent.width
          spacing: Style.space(6)

          Button {
            text: "Play"
            bordered: true
            foreground: Color.accent
            fontFamily: root.fontFamily
            onClicked: root.play(false)
          }
          Button {
            text: "New game"
            bordered: true
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.play(true)
          }
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: "In game: SPACE plunger · Z and / flippers · X . nudge · F2 new · P pause · ESC leave (the table keeps your ball)"
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }
      }
    }
  }
}
