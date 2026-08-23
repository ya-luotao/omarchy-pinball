import QtQuick
import "../Neon.js" as Neon

// The playfield. Two layers: everything that never moves is painted once into
// a Canvas (walls, ramps, lane art, labels), and everything that does is a
// real QML item the compositor can move for free. That split is what keeps a
// full table at sixty frames without a shader in sight.
Item {
  id: view

  property var table: null
  property var world: null
  property real k: 1                 // pixels per table unit
  property bool showColliders: false
  property real ballGlow: 1
  property var hints: ({})           // { hintId: true } — which shots are lit
  property bool multiball: false     // tints ball halos and trails magenta
  property real plungerKick: 0       // recoil animation on launch

  onKChanged: floor.requestPaint()
  onTableChanged: floor.requestPaint()

  function u(v) { return v * k }

  // ------------------------------------------------------------ static paint

  Canvas {
    id: floor
    anchors.fill: parent
    // Threaded + Image: the playfield is painted once, on a worker thread. On
    // the render thread the same paint starves the compositor of frames.
    renderTarget: Canvas.Image
    renderStrategy: Canvas.Threaded

    onPaint: {
      if (!view.table) return
      var ctx = getContext("2d")
      var T = view.table
      ctx.reset()
      ctx.save()
      ctx.scale(view.k, view.k)

      // Playfield bed: cold black with a faint wash of blue up in the arch,
      // where all the light on a real table comes from.
      var bed = ctx.createLinearGradient(0, 0, 0, T.height)
      bed.addColorStop(0, Neon.floor0)
      bed.addColorStop(0.55, Neon.floor1)
      bed.addColorStop(1, "#03060c")
      ctx.fillStyle = bed
      ctx.fillRect(0, 0, T.width, T.height)

      var halo = ctx.createRadialGradient(260, 190, 20, 260, 190, 420)
      halo.addColorStop(0, Neon.rgba(Neon.violet, 0.22))
      halo.addColorStop(1, Neon.rgba(Neon.violet, 0))
      ctx.fillStyle = halo
      ctx.fillRect(0, 0, T.width, T.height)

      // Grid: the cheapest way to say "this surface is a machine".
      ctx.lineWidth = 0.6
      ctx.strokeStyle = Neon.rgba(Neon.grid, 0.85)
      for (var gx = 20; gx < T.width; gx += 40) {
        ctx.beginPath(); ctx.moveTo(gx, 0); ctx.lineTo(gx, T.height); ctx.stroke()
      }
      for (var gy = 20; gy < T.height; gy += 40) {
        ctx.beginPath(); ctx.moveTo(0, gy); ctx.lineTo(T.width, gy); ctx.stroke()
      }

      // ---- ramps, drawn as a raised wire: two rails and rungs between them
      for (var r = 0; r < T.rails.length; r++) paintRail(ctx, T.rails[r])

      // ---- walls and guides
      var cols = T.colliders
      for (var i = 0; i < cols.length; i++) {
        var c = cols[i]
        if (c.type !== "seg") continue
        if (c.kind === "target" || c.kind === "node") continue    // live items
        paintWall(ctx, c)
      }
      for (i = 0; i < cols.length; i++) {
        var p = cols[i]
        if (p.type !== "circle" || p.kind !== "post") continue
        ctx.beginPath(); ctx.arc(p.x, p.y, p.r + 2, 0, Math.PI * 2)
        ctx.strokeStyle = Neon.rgba(Neon.violet, 0.2)
        ctx.lineWidth = 4
        ctx.stroke()
        ctx.beginPath(); ctx.arc(p.x, p.y, p.r, 0, Math.PI * 2)
        ctx.strokeStyle = Neon.rgba(Neon.violet, 0.9)
        ctx.lineWidth = 2
        ctx.stroke()
        ctx.fillStyle = Neon.rgba(Neon.violet, 0.18)
        ctx.fill()
      }

      // ---- lane art under the flippers
      for (var l = 0; l < T.lanes.length; l++) paintLane(ctx, T.lanes[l])
      // The in- and outlane rollovers carry no letter, but they are still
      // lanes and want the same chevrons, or the bottom of the table reads as
      // bare floor where the ball actually rolls.
      for (var rv = 0; rv < T.rollovers.length; rv++) paintLane(ctx, T.rollovers[rv])

      // ---- the shooter lane gets its own ladder so the eye reads it as a lane
      ctx.strokeStyle = Neon.rgba(Neon.amber, 0.16)
      ctx.lineWidth = 1
      for (var ly = 300; ly < 860; ly += 26) {
        ctx.beginPath(); ctx.moveTo(T.laneX + 6, ly); ctx.lineTo(T.rightX - 4, ly); ctx.stroke()
      }

      // ---- spinner: a hatched gate across the orbit lane
      var sp = T.spinner
      ctx.strokeStyle = Neon.rgba(Neon.ice, 0.5)
      ctx.lineWidth = 1.4
      for (var s = 0; s <= 6; s++) {
        var sx = sp.x1 + (sp.x2 - sp.x1) * (s / 6)
        ctx.beginPath(); ctx.moveTo(sx, sp.y1 - 7); ctx.lineTo(sx, sp.y1 + 7); ctx.stroke()
      }

      // ---- skill-shot arc at the crown of the arch
      var sk = null
      for (i = 0; i < T.sensors.length; i++) if (T.sensors[i].id === "skill") sk = T.sensors[i]
      if (sk) {
        ctx.strokeStyle = Neon.rgba(Neon.lime, 0.55)
        ctx.lineWidth = 2
        ctx.setLineDash([6, 6])
        ctx.beginPath(); ctx.arc(sk.x, sk.y + 8, sk.r, Math.PI * 1.15, Math.PI * 1.85); ctx.stroke()
        ctx.setLineDash([])
      }

      // ---- ramp mouths: a funnel of chevrons pointing up the ramp
      for (var m = 0; m < T.mouths.length; m++) paintMouth(ctx, T.mouths[m])

      // ---- labels
      ctx.textAlign = "center"
      ctx.textBaseline = "middle"
      for (var t = 0; t < T.labels.length; t++) {
        var lb = T.labels[t]
        ctx.save()
        ctx.translate(lb.x, lb.y)
        if (lb.angle) ctx.rotate(lb.angle * Math.PI / 180)
        ctx.font = "600 " + (lb.size || 13) + "px monospace"
        ctx.fillStyle = Neon.rgba(Neon.steel, 0.75)
        ctx.fillText(lb.text, 0, 0)
        ctx.restore()
      }

      if (view.showColliders) paintDebug(ctx)
      ctx.restore()
    }

    function paintWall(ctx, c) {
      var color = Neon.kindColor(c.kind)
      var thick = (c.w || 0) * 2 + 5
      var gate = c.kind === "gate"
      ctx.lineCap = "round"
      if (gate) ctx.setLineDash([5, 5])
      // Tube light in three passes: wide and faint, then narrower and hotter.
      // A canvas shadow would look the same and cost more than the whole table.
      var passes = [[thick + 9, 0.10], [thick + 3, 0.22], [Math.max(2, thick * 0.45), gate ? 0.5 : 0.95]]
      for (var p = 0; p < passes.length; p++) {
        ctx.strokeStyle = Neon.rgba(color, passes[p][1])
        ctx.lineWidth = gate ? Math.min(2, passes[p][0]) : passes[p][0]
        ctx.beginPath(); ctx.moveTo(c.x1, c.y1); ctx.lineTo(c.x2, c.y2); ctx.stroke()
      }
      if (gate) ctx.setLineDash([])
    }

    function paintRail(ctx, rail) {
      var pts = rail.pts
      ctx.lineCap = "round"
      ctx.lineJoin = "round"
      // Shadow on the playfield below, so the ramp reads as raised.
      ctx.strokeStyle = "rgba(0,0,0,0.55)"
      ctx.lineWidth = 22
      ctx.beginPath()
      ctx.moveTo(pts[0][0] + 5, pts[0][1] + 7)
      for (var i = 1; i < pts.length; i++) ctx.lineTo(pts[i][0] + 5, pts[i][1] + 7)
      ctx.stroke()

      ctx.strokeStyle = Neon.rgba(Neon.magenta, 0.12)
      ctx.lineWidth = 26
      ctx.beginPath()
      ctx.moveTo(pts[0][0], pts[0][1])
      for (i = 1; i < pts.length; i++) ctx.lineTo(pts[i][0], pts[i][1])
      ctx.stroke()

      // Rungs between the two rails.
      ctx.strokeStyle = Neon.rgba(Neon.magenta, 0.45)
      ctx.lineWidth = 1.2
      for (i = 0; i + 1 < pts.length; i++) {
        var dx = pts[i + 1][0] - pts[i][0], dy = pts[i + 1][1] - pts[i][1]
        var len = Math.sqrt(dx * dx + dy * dy)
        var nx = -dy / len, ny = dx / len
        var steps = Math.max(1, Math.round(len / 18))
        for (var s = 0; s <= steps; s++) {
          var px = pts[i][0] + dx * (s / steps), py = pts[i][1] + dy * (s / steps)
          ctx.beginPath()
          ctx.moveTo(px - nx * 11, py - ny * 11)
          ctx.lineTo(px + nx * 11, py + ny * 11)
          ctx.stroke()
        }
      }

      ctx.strokeStyle = Neon.rgba(Neon.magenta, 0.95)
      ctx.lineWidth = 2.2
      for (var side = -1; side <= 1; side += 2) {
        ctx.beginPath()
        for (i = 0; i + 1 < pts.length; i++) {
          var ex = pts[i + 1][0] - pts[i][0], ey = pts[i + 1][1] - pts[i][1]
          var el = Math.sqrt(ex * ex + ey * ey)
          var ox = -ey / el * 11 * side, oy = ex / el * 11 * side
          if (i === 0) ctx.moveTo(pts[i][0] + ox, pts[i][1] + oy)
          ctx.lineTo(pts[i + 1][0] + ox, pts[i + 1][1] + oy)
        }
        ctx.stroke()
      }
    }

    function paintLane(ctx, lane) {
      ctx.strokeStyle = Neon.rgba(Neon.cyan, 0.35)
      ctx.lineWidth = 1.6
      for (var i = 0; i < 2; i++) {
        var y = lane.y - 12 + i * 12
        ctx.beginPath()
        ctx.moveTo(lane.x - 9, y)
        ctx.lineTo(lane.x, y + 7)
        ctx.lineTo(lane.x + 9, y)
        ctx.stroke()
      }
    }

    function paintMouth(ctx, mouth) {
      ctx.strokeStyle = Neon.rgba(Neon.magenta, 0.6)
      ctx.lineWidth = 2
      for (var i = 0; i < 3; i++) {
        var y = mouth.y + 12 + i * 9
        ctx.beginPath()
        ctx.moveTo(mouth.x - 13, y)
        ctx.lineTo(mouth.x, y - 8)
        ctx.lineTo(mouth.x + 13, y)
        ctx.stroke()
      }
    }

    function paintDebug(ctx) {
      var T = view.table
      ctx.strokeStyle = "rgba(255,60,90,0.95)"
      ctx.lineWidth = 1
      for (var i = 0; i < T.colliders.length; i++) {
        var c = T.colliders[i]
        ctx.beginPath()
        if (c.type === "circle") ctx.arc(c.x, c.y, c.r, 0, Math.PI * 2)
        else { ctx.moveTo(c.x1, c.y1); ctx.lineTo(c.x2, c.y2) }
        ctx.stroke()
      }
      ctx.strokeStyle = "rgba(80,255,140,0.9)"
      for (i = 0; i < T.sensors.length; i++) {
        var s = T.sensors[i]
        ctx.beginPath()
        if (s.shape === "circle") ctx.arc(s.x, s.y, s.r, 0, Math.PI * 2)
        else { ctx.moveTo(s.x1, s.y1); ctx.lineTo(s.x2, s.y2) }
        ctx.stroke()
      }
    }
  }

  // ----------------------------------------------------------- live elements

  Item {
    id: live
    anchors.fill: parent

    // ---- pop bumpers
    Repeater {
      id: bumperRep
      model: view.table ? view.table.bumpers.length : 0

      Item {
        required property int index
        property real flash: 0
        readonly property var spec: view.table.bumpers[index]
        x: view.u(spec.x) - width / 2
        y: view.u(spec.y) - height / 2
        width: view.u(spec.r * 2)
        height: width
        scale: 1 + flash * 0.16

        Rectangle {
          anchors.fill: parent
          radius: width / 2
          color: Qt.rgba(0.13, 0.9, 1, 0.06 + parent.flash * 0.3)
          border.width: Math.max(2, view.u(2.4))
          border.color: Qt.alpha(Neon.cyan, 0.55 + parent.flash * 0.45)
        }
        Rectangle {
          anchors.centerIn: parent
          width: parent.width * 0.52
          height: width
          radius: width / 2
          color: Qt.alpha(Neon.ice, 0.12 + parent.flash * 0.7)
          border.width: 1
          border.color: Qt.alpha(Neon.cyan, 0.8)
        }
        Rectangle {
          anchors.centerIn: parent
          width: parent.width * (1.15 + parent.flash * 0.5)
          height: width
          radius: width / 2
          color: "transparent"
          border.width: Math.max(1, view.u(1.2))
          border.color: Qt.alpha(Neon.cyan, parent.flash * 0.7)
          visible: parent.flash > 0.01
        }
      }
    }

    // ---- drop targets
    Repeater {
      id: targetRep
      model: view.table ? view.table.targets.length : 0

      Item {
        required property int index
        property real flash: 0
        property bool down: false
        readonly property var spec: view.table.targets[index]
        x: view.u(spec.x1) - width / 2
        y: view.u(spec.y1)
        width: view.u(9)
        height: view.u(spec.y2 - spec.y1)

        Rectangle {
          anchors.fill: parent
          radius: view.u(2)
          color: parent.down ? Qt.alpha(Neon.amber, 0.05) : Qt.alpha(Neon.amber, 0.18 + parent.flash * 0.5)
          border.width: Math.max(1, view.u(1.6))
          border.color: Qt.alpha(Neon.amber, parent.down ? 0.18 : 0.95)
          scale: parent.down ? 0.35 : 1
          opacity: parent.down ? 0.45 : 1
          Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
          Behavior on opacity { NumberAnimation { duration: 110 } }
        }
      }
    }

    // ---- standup targets
    Repeater {
      id: nodeRep
      model: view.table ? view.table.nodes.length : 0

      Rectangle {
        required property int index
        property real flash: 0
        readonly property var spec: view.table.nodes[index]
        x: view.u(spec.x1) - width / 2
        y: view.u(spec.y1)
        width: view.u(8)
        height: view.u(spec.y2 - spec.y1)
        radius: view.u(2)
        color: Qt.alpha(Neon.lime, 0.15 + flash * 0.6)
        border.width: Math.max(1, view.u(1.4))
        border.color: Qt.alpha(Neon.lime, 0.6 + flash * 0.4)
      }
    }

    // ---- swallowing holes
    Repeater {
      id: holeRep
      model: view.table ? view.table.holes.length : 0

      Item {
        required property int index
        property real flash: 0
        property bool armed: false
        readonly property var spec: view.table.holes[index]
        x: view.u(spec.x) - width / 2
        y: view.u(spec.y) - height / 2
        width: view.u(spec.r * 2.4)
        height: width

        Rectangle {
          anchors.fill: parent
          radius: width / 2
          color: "#01030a"
          border.width: Math.max(1, view.u(1.4))
          border.color: Qt.alpha(parent.armed ? Neon.lime : Neon.violet, 0.5 + parent.flash * 0.5)
        }
        // The swirl: a dashed ring that never stops turning.
        Canvas {
          id: swirl
          anchors.fill: parent
          onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var c = width / 2
            for (var ring = 0; ring < 3; ring++) {
              var rr = c * (0.9 - ring * 0.26)
              ctx.strokeStyle = Neon.rgba(ring === 0 ? Neon.violet : Neon.magenta, 0.75 - ring * 0.18)
              ctx.lineWidth = Math.max(1, c * 0.09)
              ctx.beginPath()
              ctx.arc(c, c, rr, ring * 1.2, ring * 1.2 + Math.PI * 1.35)
              ctx.stroke()
            }
          }
          RotationAnimator on rotation {
            from: 0; to: 360
            duration: 2600 + index * 700
            loops: Animation.Infinite
            running: true
          }
        }
        Rectangle {
          anchors.centerIn: parent
          width: parent.width * (1 + parent.flash * 0.7)
          height: width
          radius: width / 2
          color: "transparent"
          border.width: Math.max(1, view.u(1.4))
          border.color: Qt.alpha(Neon.magenta, parent.flash * 0.8)
          visible: parent.flash > 0.01
        }
      }
    }

    // ---- DATA lane lamps
    Repeater {
      id: laneRep
      model: view.table ? view.table.lanes.length : 0

      Item {
        required property int index
        property bool lit: false
        property real flash: 0
        readonly property var spec: view.table.lanes[index]
        x: view.u(spec.x) - width / 2
        y: view.u(spec.y) - height / 2
        width: view.u(26)
        height: view.u(26)

        Rectangle {
          anchors.centerIn: parent
          width: view.u(20)
          height: width
          radius: width / 2
          color: parent.lit ? Qt.alpha(Neon.lime, 0.28) : Qt.alpha(Neon.cyan, 0.06)
          border.width: 1
          border.color: parent.lit ? Qt.alpha(Neon.lime, 0.9) : Qt.alpha(Neon.cyan, 0.35)
          Behavior on color { ColorAnimation { duration: 140 } }
        }
        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: spec.letter
          color: parent.lit ? Neon.lime : Qt.alpha(Neon.cyan, 0.55)
          font.family: "monospace"
          font.bold: true
          font.pixelSize: Math.max(8, view.u(12))
        }
      }
    }

    // ---- plunger
    Rectangle {
      id: plunger
      property real charge: 0
      visible: view.table !== null
      width: view.table ? view.u(view.table.plunger.laneRight - view.table.plunger.laneLeft - 6) : 0
      height: view.u(16)
      x: view.table ? view.u(view.table.plunger.laneLeft + 3) : 0
      y: view.table ? view.u(view.table.plunger.y) + view.u(charge * 26) - view.u(plungerKick * 20) : 0
      radius: view.u(4)
      color: Qt.alpha(Neon.amber, 0.25 + charge * 0.5)
      border.width: Math.max(1, view.u(1.4))
      border.color: Qt.alpha(Neon.amber, 0.9)

      // Spring: a stack of bars that squashes as the plunger is drawn back.
      Column {
        y: parent.height
        width: parent.width
        spacing: view.u(4) * (1 - plunger.charge * 0.7)
        Repeater {
          model: 4
          Rectangle {
            width: plunger.width
            height: Math.max(1, view.u(2))
            color: Qt.alpha(Neon.amber, 0.35 + plunger.charge * 0.5)
          }
        }
      }
    }

    // ---- flippers
    Repeater {
      id: flipperRep
      model: view.table ? 2 : 0

      Item {
        required property int index
        readonly property var spec: index === 0 ? view.table.flippers.left : view.table.flippers.right
        property real angle: 0
        property real hit: 0
        property bool live: true
        opacity: live ? 1 : 0.35          // dead flippers on tilt read as dead
        width: view.u(spec.len + spec.w)
        height: view.u(spec.w * 2 + 4)
        x: view.u(spec.px)
        y: view.u(spec.py) - height / 2
        // Left edge, vertically centred: the pivot the physics arm turns on.
        transformOrigin: Item.Left
        rotation: angle * 180 / Math.PI

        Rectangle {
          anchors.fill: parent
          radius: height / 2
          gradient: Gradient {
            GradientStop { position: 0; color: Qt.alpha(Neon.ice, 0.85) }
            GradientStop { position: 0.5; color: Qt.alpha(Neon.cyan, 0.5) }
            GradientStop { position: 1; color: Qt.alpha(Neon.violet, 0.75) }
          }
          border.width: Math.max(1, view.u(1.4))
          border.color: Qt.alpha(Neon.ice, 0.9)
        }
        Rectangle {
          anchors.fill: parent
          anchors.margins: -view.u(3)
          radius: height / 2
          color: "transparent"
          border.width: Math.max(1, view.u(2))
          border.color: Qt.alpha(Neon.cyan, parent.hit * 0.85)
          visible: parent.hit > 0.01
        }
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          x: 0
          width: view.u(14)
          height: width
          radius: width / 2
          color: Qt.alpha(Neon.violet, 0.5)
          border.width: 1
          border.color: Qt.alpha(Neon.ice, 0.6)
        }
      }
    }

    // ---- particles: sparks off every hard hit
    Repeater {
      id: partRep
      model: 80

      Rectangle {
        required property int index
        property real life: 0
        visible: life > 0
        width: view.u(3.5)
        height: width
        radius: width / 2
        color: Neon.cyan
        opacity: Math.min(1, life)
      }
    }

    Repeater {
      id: trailRep
      model: 3 * 8

      Rectangle {
        required property int index
        property real frac: 0
        visible: opacity > 0.02
        width: view.u(view.table ? view.table.ballRadius * 2 : 22) * (0.35 + frac * 0.5)
        height: width
        radius: width / 2
        color: Neon.cyan
        opacity: 0
      }
    }

    // ---- shot-guidance lights: a pulsing ring at every shot the table is
    // asking for right now. Lit by Game.shotHints(), synced once a frame.
    Repeater {
      id: hintRep
      model: view.table ? view.table.hintSpots.length : 0

      Item {
        required property int index
        readonly property var spec: view.table.hintSpots[index]
        readonly property bool on: view.hints && view.hints[spec.id] === true
        readonly property color tint: Neon[spec.color] || Neon.cyan
        x: view.u(spec.x) - width / 2
        y: view.u(spec.y) - height / 2
        width: view.u(58)
        height: width
        visible: on

        SequentialAnimation on scale {
          loops: Animation.Infinite
          running: parent.on
          NumberAnimation { to: 1.22; duration: 460; easing.type: Easing.OutCubic }
          NumberAnimation { to: 0.88; duration: 460; easing.type: Easing.InCubic }
        }
        SequentialAnimation on opacity {
          loops: Animation.Infinite
          running: parent.on
          NumberAnimation { to: 0.35; duration: 460 }
          NumberAnimation { to: 1; duration: 460 }
        }

        Rectangle {
          anchors.centerIn: parent
          width: parent.width * 0.62
          height: width
          radius: width / 2
          color: "transparent"
          border.width: Math.max(1, view.u(2))
          border.color: Qt.alpha(parent.tint, 0.85)
        }
        Rectangle {
          anchors.centerIn: parent
          width: parent.width * 0.92
          height: width
          radius: width / 2
          color: "transparent"
          border.width: Math.max(1, view.u(1.2))
          border.color: Qt.alpha(parent.tint, 0.3)
        }
      }
    }

    // ---- balls
    Repeater {
      id: ballRep
      model: view.table ? 3 : 0

      Item {
        required property int index
        property bool alive: false
        property real bx: 0
        property real by: 0
        property real speedFrac: 0
        visible: alive
        width: view.u(view.table ? view.table.ballRadius * 2 : 22)
        height: width
        x: view.u(bx) - width / 2
        y: view.u(by) - height / 2

        // Speed halo: the faster it goes the harder it burns; multiball burns
        // magenta so the extra balls read at a glance.
        Rectangle {
          anchors.fill: parent
          anchors.margins: -view.u(6)
          radius: width / 2
          color: "transparent"
          border.width: Math.max(1, view.u(1.4))
          border.color: view.multiball
            ? Qt.alpha(Neon.magenta, 0.2 + parent.speedFrac * 0.6)
            : Qt.alpha(Neon.cyan, 0.14 + parent.speedFrac * 0.5)
        }
        Rectangle {
          anchors.fill: parent
          radius: width / 2
          gradient: Gradient {
            GradientStop { position: 0; color: "#ffffff" }
            GradientStop { position: 0.45; color: "#a9c6d8" }
            GradientStop { position: 1; color: "#2c3c4e" }
          }
          border.width: 1
          border.color: Qt.alpha(Neon.ice, 0.8)
        }
        Rectangle {
          x: parent.width * 0.22
          y: parent.height * 0.18
          width: parent.width * 0.26
          height: width
          radius: width / 2
          color: "#ffffff"
          opacity: 0.9
        }
      }
    }
  }

  // ------------------------------------------------------------------- sync

  property var parts: []

  function burst(x, y, color, count, power) {
    for (var i = 0; i < count; i++) {
      var a = Math.random() * Math.PI * 2
      var sp = power * (0.4 + Math.random() * 0.9)
      view.parts.push({
        x: x, y: y,
        vx: Math.cos(a) * sp, vy: Math.sin(a) * sp,
        life: 0.35 + Math.random() * 0.4,
        color: color
      })
    }
    if (view.parts.length > 80) view.parts.splice(0, view.parts.length - 80)
  }

  function stepParts(dt) {
    var live = view.parts
    for (var i = live.length - 1; i >= 0; i--) {
      var p = live[i]
      p.life -= dt
      if (p.life <= 0) { live.splice(i, 1); continue }
      p.vy += 900 * dt
      p.x += p.vx * dt
      p.y += p.vy * dt
    }
    for (i = 0; i < partRep.count; i++) {
      var it = partRep.itemAt(i)
      if (!it) continue
      if (i < live.length) {
        var q = live[i]
        it.life = q.life * 2.2
        it.x = view.u(q.x) - it.width / 2
        it.y = view.u(q.y) - it.height / 2
        it.color = q.color
      } else {
        it.life = 0
      }
    }
  }

  // Called once a frame by the overlay: pushes physics state onto the items.
  function sync(dt) {
    if (!view.world || !view.table) return
    var T = view.table
    var W = view.world
    var i, it

    for (i = 0; i < W.flippers.length && i < flipperRep.count; i++) {
      it = flipperRep.itemAt(i)
      if (!it) continue
      it.angle = W.flippers[i].angle
      it.hit = W.flippers[i].hit
      it.live = W.flippers[i].live !== false
    }

    for (i = 0; i < bumperRep.count; i++) {
      it = bumperRep.itemAt(i)
      if (it) it.flash = T.bumpers[i].flash
    }
    for (i = 0; i < targetRep.count; i++) {
      it = targetRep.itemAt(i)
      if (it) {
        it.flash = T.targets[i].flash
        it.down = T.targets[i].active === false
      }
    }
    for (i = 0; i < nodeRep.count; i++) {
      it = nodeRep.itemAt(i)
      if (it) it.flash = T.nodes[i].flash
    }
    for (i = 0; i < holeRep.count; i++) {
      it = holeRep.itemAt(i)
      if (it) it.flash = T.holes[i].flash
    }
    for (i = 0; i < laneRep.count; i++) {
      it = laneRep.itemAt(i)
      if (it) it.flash = T.lanes[i].flash
    }

    for (i = 0; i < ballRep.count; i++) {
      it = ballRep.itemAt(i)
      if (!it) continue
      var b = W.balls[i]
      if (!b || b.mode === "gone" || b.mode === "held") {
        it.alive = (b !== undefined && b !== null && b.mode === "held")
        if (b && b.mode === "held") { it.bx = b.x; it.by = b.y; it.speedFrac = 0 }
        for (var g0 = 0; g0 < 8; g0++) {
          var ghost0 = trailRep.itemAt(i * 8 + g0)
          if (ghost0) ghost0.opacity = 0
        }
        continue
      }
      it.alive = true
      it.bx = b.x
      it.by = b.y
      var sp = Math.sqrt(b.vx * b.vx + b.vy * b.vy)
      it.speedFrac = Math.min(1, sp / 2600)

      // Trail: a short ring buffer of past positions, brightest at the head.
      b.trail.push([b.x, b.y])
      if (b.trail.length > 8) b.trail.shift()
      for (var g = 0; g < 8; g++) {
        var ghost = trailRep.itemAt(i * 8 + g)
        if (!ghost) continue
        var idx = b.trail.length - 1 - g
        if (idx < 0) { ghost.opacity = 0; continue }
        var pt = b.trail[idx]
        var frac = 1 - g / 8
        ghost.frac = frac
        ghost.x = view.u(pt[0]) - ghost.width / 2
        ghost.y = view.u(pt[1]) - ghost.height / 2
        ghost.color = view.multiball ? Neon.magenta : Neon.cyan
        ghost.opacity = frac * 0.38 * Math.min(1, sp / 900)
      }
    }

    stepParts(dt)
  }

  function repaintFloor() { floor.requestPaint() }
  function setCharge(v) { plunger.charge = v }
  function setHints(h) { view.hints = h }
  function kickPlunger() { view.plungerKick = 1 }
  function decayKick(dt) {
    if (view.plungerKick > 0) view.plungerKick = Math.max(0, view.plungerKick - dt * 7)
  }
  function setHoleArmed(armed) {
    var it = holeRep.itemAt(0)
    if (it) it.armed = armed
  }
}
