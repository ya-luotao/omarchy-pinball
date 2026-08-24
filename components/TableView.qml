import QtQuick
import "../Neon.js" as Neon

// The playfield. Two layers: everything that never moves is painted once into
// a Canvas (walls, ramps, lane art, decals), and everything that does is a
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
  property bool attract: false       // ball parked on the plunger: idle light show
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

      // Playfield bed: the classic table's deep blue felt, darkest at the
      // drain, with the light of the arch washing over the top.
      var bed = ctx.createLinearGradient(0, 0, 0, T.height)
      bed.addColorStop(0, Neon.fieldHi)
      bed.addColorStop(0.55, Neon.fieldMid)
      bed.addColorStop(1, Neon.fieldLo)
      ctx.fillStyle = bed
      ctx.fillRect(0, 0, T.width, T.height)

      // The original's playfield is not a starfield: it is dark blue marble,
      // veined all over with a lighter blue crackle, with a few stars only up
      // under the arch. Seeded, so it is the same sky every game.
      var seed = 7
      function rnd() { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed / 0x7fffffff }

      // Crackle: short branching veins wandering across the whole bed.
      ctx.lineCap = "round"
      for (var vn = 0; vn < 90; vn++) {
        var vx = rnd() * T.width
        var vy = rnd() * T.height
        var va = rnd() * Math.PI * 2
        ctx.strokeStyle = Neon.rgba(Neon.vein, 0.10 + rnd() * 0.16)
        ctx.lineWidth = 0.8 + rnd() * 1.2
        ctx.beginPath()
        ctx.moveTo(vx, vy)
        var segs = 2 + Math.floor(rnd() * 4)
        for (var vs = 0; vs < segs; vs++) {
          va += (rnd() - 0.5) * 1.5
          var vl = 14 + rnd() * 30
          vx += Math.cos(va) * vl
          vy += Math.sin(va) * vl
          ctx.lineTo(vx, vy)
        }
        ctx.stroke()
      }

      // Stars, sparse and small, mostly in the top half.
      for (var st = 0; st < 70; st++) {
        var sx = rnd() * T.width
        var sy = rnd() * T.height * 0.62
        var sr = 0.4 + rnd() * 0.9
        ctx.fillStyle = Neon.rgba(Neon.ice, 0.08 + rnd() * 0.3)
        ctx.beginPath(); ctx.arc(sx, sy, sr, 0, Math.PI * 2); ctx.fill()
      }

      // The two red giants of the original's art: a big one looming over the
      // top-right arch and a smaller one smouldering at mid-right.
      function redGiant(gx, gy, gr, ga) {
        ctx.save()
        ctx.globalAlpha = ga
        var g = ctx.createRadialGradient(gx, gy, 4, gx, gy, gr)
        g.addColorStop(0, "#f0a080")
        g.addColorStop(0.35, "#b05038")
        g.addColorStop(1, "rgba(20,10,16,0)")
        ctx.fillStyle = g
        ctx.beginPath(); ctx.arc(gx, gy, gr, 0, Math.PI * 2); ctx.fill()
        ctx.restore()
      }
      redGiant(440, 45, 110, 0.42)
      redGiant(455, 290, 70, 0.30)

      var halo = ctx.createRadialGradient(260, 190, 20, 260, 190, 420)
      halo.addColorStop(0, Neon.rgba(Neon.steelBlue, 0.10))
      halo.addColorStop(1, Neon.rgba(Neon.steelBlue, 0))
      ctx.fillStyle = halo
      ctx.fillRect(0, 0, T.width, T.height)

      // ---- decorations from the original's art: wormhole structure, gravity
      // well spiral, hyperspace ring, the starburst behind the flippers
      for (var dc = 0; dc < (T.decals ? T.decals.length : 0); dc++) paintDecal(ctx, T.decals[dc])

      // ---- ramps, drawn as a raised wire: two rails and rungs between them
      for (var r = 0; r < T.rails.length; r++) paintRail(ctx, T.rails[r])

      // ---- slingshot faces, filled. On the original these are solid dark
      // navy triangles wearing a red trim stripe, with a pale lightning bolt
      // crackling across the face.
      for (var pg = 0; pg < (T.polys ? T.polys.length : 0); pg++) {
        var PG = T.polys[pg]
        if (PG.kind !== "rubber") continue
        ctx.beginPath()
        ctx.moveTo(PG.pts[0][0], PG.pts[0][1])
        for (var pj = 1; pj < PG.pts.length; pj++) ctx.lineTo(PG.pts[pj][0], PG.pts[pj][1])
        ctx.closePath()
        ctx.fillStyle = "#101a44"
        ctx.fill()
        ctx.strokeStyle = Neon.rgba(Neon.trimRed, 0.95)
        ctx.lineWidth = 2.6
        ctx.stroke()
        // The bolt: a jagged walk from the top vertex to the middle of the
        // base, drawn twice -- a wide dim pass under a thin bright one.
        var cx = 0, cy = 0
        for (pj = 0; pj < PG.pts.length; pj++) { cx += PG.pts[pj][0]; cy += PG.pts[pj][1] }
        cx /= PG.pts.length; cy /= PG.pts.length
        var tx = PG.pts[0][0] + (cx - PG.pts[0][0]) * 0.35
        var ty = PG.pts[0][1] + (cy - PG.pts[0][1]) * 0.35
        var bxp = PG.pts[1][0] + (cx - PG.pts[1][0]) * 0.25
        var byp = PG.pts[1][1] + (cy - PG.pts[1][1]) * 0.25
        for (var bp = 0; bp < 2; bp++) {
          ctx.strokeStyle = Neon.rgba(Neon.ice, bp === 0 ? 0.22 : 0.7)
          ctx.lineWidth = bp === 0 ? 3.4 : 1.2
          ctx.beginPath()
          ctx.moveTo(tx, ty)
          var jag = 5
          for (var bj = 1; bj <= jag; bj++) {
            var f = bj / jag
            var jx = tx + (bxp - tx) * f + (bj % 2 ? 4.5 : -4.5) * (bj < jag ? 1 : 0)
            var jy = ty + (byp - ty) * f + (bj % 2 ? -2 : 2)
            ctx.lineTo(jx, jy)
          }
          ctx.stroke()
        }
      }

      // ---- walls and guides
      var cols = T.colliders
      for (var i = 0; i < cols.length; i++) {
        var c = cols[i]
        if (c.type !== "seg") continue
        if (c.kind === "target" || c.kind === "node") continue    // live items
        if (c.kind === "rubber") continue   // the poly fill draws the slingshot
        paintWall(ctx, c)
      }
      for (i = 0; i < cols.length; i++) {
        var p = cols[i]
        if (p.type !== "circle" || p.kind !== "post") continue
        // A metal post: dark body, bright rim, no halo.
        ctx.beginPath(); ctx.arc(p.x, p.y, p.r + 1.5, 0, Math.PI * 2)
        ctx.fillStyle = Neon.rgba(Neon.metalDark, 0.9)
        ctx.fill()
        ctx.beginPath(); ctx.arc(p.x, p.y, p.r, 0, Math.PI * 2)
        ctx.fillStyle = Neon.rgba(Neon.metal, 0.95)
        ctx.fill()
        ctx.beginPath(); ctx.arc(p.x - p.r * 0.3, p.y - p.r * 0.3, p.r * 0.4, 0, Math.PI * 2)
        ctx.fillStyle = Neon.rgba("#ffffff", 0.7)
        ctx.fill()
      }

      // ---- lane art under the flippers
      for (var l = 0; l < T.lanes.length; l++) paintLane(ctx, T.lanes[l])
      // The in- and outlane rollovers carry no letter, but they are still
      // lanes and want the same chevrons, or the bottom of the table reads as
      // bare floor where the ball actually rolls.
      for (var rv = 0; rv < T.rollovers.length; rv++) paintLane(ctx, T.rollovers[rv])

      // ---- the shooter lane gets its own ladder so the eye reads it as a
      // lane; tan, like the original's brown launch channel
      ctx.strokeStyle = Neon.rgba("#967452", 0.3)
      ctx.lineWidth = 1
      for (var ly = 250; ly < 700; ly += 26) {
        ctx.beginPath(); ctx.moveTo(T.laneX + 6, ly); ctx.lineTo(T.rightX - 4, ly); ctx.stroke()
      }

      // ---- ramp mouths: a funnel of chevrons pointing up the ramp
      for (var m = 0; m < T.mouths.length; m++) paintMouth(ctx, T.mouths[m])

      // No text on the playfield. The original names nothing on the table --
      // the art tells you what a thing is and the message box tells you what
      // to shoot -- and a playfield with HYPERSPACE and GRAVITY WELL lettered
      // across it reads as a diagram of a pinball table rather than one.

      if (view.showColliders) paintDebug(ctx)
      ctx.restore()
    }

    function paintWall(ctx, c) {
      var thick = (c.w || 0) * 2 + 5
      var gate = c.kind === "gate"
      ctx.lineCap = "round"
      if (gate) {
        // Gates stay a thin dashed line -- they are wire, not furniture.
        ctx.setLineDash([5, 5])
        ctx.strokeStyle = Neon.rgba(Neon.steel, 0.6)
        ctx.lineWidth = 1.6
        ctx.beginPath(); ctx.moveTo(c.x1, c.y1); ctx.lineTo(c.x2, c.y2); ctx.stroke()
        ctx.setLineDash([])
        return
      }
      // Painted metal, not a light tube: a solid dark navy body with a pale
      // top edge where the light catches it, and the red trim stripe the
      // lower half of the original's table wears on every guide.
      var lowTable = (c.y1 + c.y2) / 2 > 480
      ctx.strokeStyle = Neon.rgba(Neon.wallBody, 0.96)
      ctx.lineWidth = thick + 4
      ctx.beginPath(); ctx.moveTo(c.x1, c.y1); ctx.lineTo(c.x2, c.y2); ctx.stroke()
      ctx.strokeStyle = Neon.rgba(lowTable ? Neon.trimRed : Neon.wallHi, lowTable ? 0.85 : 0.7)
      ctx.lineWidth = Math.max(1.4, thick * 0.28)
      ctx.beginPath(); ctx.moveTo(c.x1, c.y1); ctx.lineTo(c.x2, c.y2); ctx.stroke()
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

      // The original's ramps are plain steel wire: two bright rails with
      // rungs between them, no glow.
      ctx.strokeStyle = Neon.rgba(Neon.metalDark, 0.85)
      ctx.lineWidth = 24
      ctx.beginPath()
      ctx.moveTo(pts[0][0], pts[0][1])
      for (i = 1; i < pts.length; i++) ctx.lineTo(pts[i][0], pts[i][1])
      ctx.stroke()

      // Rungs between the two rails.
      ctx.strokeStyle = Neon.rgba(Neon.metal, 0.75)
      ctx.lineWidth = 1.4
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

      ctx.strokeStyle = Neon.rgba("#e8eef6", 0.95)
      ctx.lineWidth = 2.4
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
      ctx.strokeStyle = Neon.rgba(Neon.steelBlue, 0.4)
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
      ctx.strokeStyle = Neon.rgba(Neon.gold, 0.6)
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

    // Render-only decorations, drawn under the furniture. Each kind mirrors a
    // feature of the original table's art, redone as neon.
    function paintDecal(ctx, d) {
      if (d.kind === "wormhole") {
        // The raised purple mass down the left side, drawn on the outline the
        // colliders were built from, so the lit edge in the picture is the
        // edge the ball meets. On the original it is a solid lavender
        // structure, light on top and shading to plum at the bottom.
        ctx.save()
        ctx.beginPath()
        ctx.moveTo(d.pts[0][0], d.pts[0][1])
        for (var wi = 1; wi < d.pts.length; wi++) ctx.lineTo(d.pts[wi][0], d.pts[wi][1])
        ctx.closePath()
        var wg = ctx.createLinearGradient(d.pts[0][0], d.pts[0][1], 174, 440)
        wg.addColorStop(0, "#8a76d8")
        wg.addColorStop(0.5, "#6a54b8")
        wg.addColorStop(1, "#46348a")
        ctx.fillStyle = wg
        ctx.fill()
        ctx.strokeStyle = Neon.rgba("#b9a8ec", 0.9)
        ctx.lineWidth = 2.2
        ctx.stroke()
        // The pink ramp sweeping down the mass into the portal.
        ctx.strokeStyle = Neon.rgba("#d88ac8", 0.9)
        ctx.lineWidth = 12
        ctx.lineCap = "round"
        ctx.beginPath()
        ctx.moveTo(d.ramp[0][0], d.ramp[0][1])
        for (var ri = 1; ri < d.ramp.length; ri++) ctx.lineTo(d.ramp[ri][0], d.ramp[ri][1])
        ctx.stroke()
        ctx.strokeStyle = Neon.rgba("#f0c8e8", 0.9)
        ctx.lineWidth = 2
        ctx.stroke()
        ctx.lineCap = "butt"
        // The portal's collar.
        ctx.strokeStyle = Neon.rgba("#e0a8dc", 0.9)
        ctx.lineWidth = 2.4
        ctx.beginPath(); ctx.arc(d.portal.x, d.portal.y, d.portal.r, 0, Math.PI * 2); ctx.stroke()
        ctx.restore()
      } else if (d.kind === "gravitywell") {
        // The original's gravity well is the brightest thing on its playfield:
        // a solid cracked teal disc inside two rings of lamps -- pale outside,
        // warm inside -- around one red eye.
        ctx.save()
        var gwg = ctx.createRadialGradient(d.x, d.y, 4, d.x, d.y, d.r * 0.76)
        gwg.addColorStop(0, "#2e7a8e")
        gwg.addColorStop(0.7, "#1a4e66")
        gwg.addColorStop(1, "#0e2c42")
        ctx.fillStyle = gwg
        ctx.beginPath(); ctx.arc(d.x, d.y, d.r * 0.76, 0, Math.PI * 2); ctx.fill()
        // Cracks across the disc, the way the original's ice is veined.
        ctx.strokeStyle = Neon.rgba("#a8dcf0", 0.4)
        ctx.lineWidth = 1.1
        for (var cr = 0; cr < 7; cr++) {
          var ca = cr / 7 * Math.PI * 2 + 0.4
          ctx.beginPath()
          ctx.moveTo(d.x + Math.cos(ca) * 6, d.y + Math.sin(ca) * 6)
          ctx.lineTo(d.x + Math.cos(ca + 0.22) * d.r * 0.62, d.y + Math.sin(ca + 0.22) * d.r * 0.62)
          ctx.stroke()
        }
        // Both rings are dense, alternating pale blue and deep navy lamps.
        for (var dot = 0; dot < 24; dot++) {
          var a = dot / 24 * Math.PI * 2
          ctx.fillStyle = dot % 2 ? "#cfe4f4" : "#24407c"
          ctx.beginPath(); ctx.arc(d.x + Math.cos(a) * d.r * 0.9, d.y + Math.sin(a) * d.r * 0.9, 4.0, 0, Math.PI * 2); ctx.fill()
        }
        for (var dt2 = 0; dt2 < 13; dt2++) {
          var a2 = dt2 / 13 * Math.PI * 2 + 0.35
          ctx.fillStyle = dt2 % 2 ? "#e8a832" : "#c85a20"
          ctx.beginPath(); ctx.arc(d.x + Math.cos(a2) * d.r * 0.62, d.y + Math.sin(a2) * d.r * 0.62, 4.2, 0, Math.PI * 2); ctx.fill()
        }
        ctx.fillStyle = "#0a1630"
        ctx.beginPath(); ctx.arc(d.x, d.y, 9, 0, Math.PI * 2); ctx.fill()
        ctx.fillStyle = "#d03020"
        ctx.beginPath(); ctx.arc(d.x, d.y, 4.6, 0, Math.PI * 2); ctx.fill()
        ctx.restore()
      } else if (d.kind === "hyperspace") {
        // Corner saucer trim plus the four progress lamps beside it.
        ctx.save()
        ctx.strokeStyle = Neon.rgba(Neon.ice, 0.5)
        ctx.lineWidth = 2
        ctx.beginPath(); ctx.arc(d.x, d.y, d.r, 0, Math.PI * 2); ctx.stroke()
        for (var i = 0; i < 4; i++) {
          ctx.fillStyle = Neon.rgba(Neon.ice, 0.28)
          ctx.beginPath(); ctx.arc(d.x - 30 + i * 16, d.y + d.r + 12, 4, 0, Math.PI * 2); ctx.fill()
        }
        ctx.restore()
      } else if (d.kind === "blackhole") {
        // The original sets its black hole in a hazard-striped plate under the
        // bumpers -- yellow and black, the only thing on the table marked like
        // a warning. Ours was a purple ring like everything else.
        ctx.save()
        ctx.fillStyle = "rgba(1,3,10,0.9)"
        ctx.beginPath(); ctx.arc(d.x, d.y, d.r, 0, Math.PI * 2); ctx.fill()
        ctx.save()
        ctx.beginPath()
        ctx.rect(d.x - d.r - 12, d.y + d.r - 3, (d.r + 12) * 2, 13)
        ctx.clip()
        ctx.strokeStyle = Neon.rgba(Neon.gold, 0.75)
        ctx.lineWidth = 5
        for (var hz = -1; hz < 9; hz++) {
          var hx = d.x - d.r - 12 + hz * 10
          ctx.beginPath(); ctx.moveTo(hx, d.y + d.r + 11); ctx.lineTo(hx + 11, d.y + d.r - 3); ctx.stroke()
        }
        ctx.restore()
        ctx.strokeStyle = Neon.rgba(Neon.gold, 0.7)
        ctx.lineWidth = 2.2
        ctx.beginPath(); ctx.arc(d.x, d.y, d.r, 0, Math.PI * 2); ctx.stroke()
        ctx.restore()
      } else if (d.kind === "archdots") {
        // The original's top rail is studded with red posts the whole way
        // round the arch, and they are the one warm accent up there.
        ctx.save()
        for (var ad = 0; ad < d.n; ad++) {
          var aa = (d.from + (d.to - d.from) * (ad / (d.n - 1))) * Math.PI / 180
          var ax = d.cx + d.rx * Math.cos(aa), ay = d.cy - d.ry * Math.sin(aa)
          ctx.fillStyle = Neon.rgba(Neon.deepRed, 0.75)
          ctx.beginPath(); ctx.arc(ax, ay, 3.4, 0, Math.PI * 2); ctx.fill()
        }
        ctx.restore()
      } else if (d.kind === "lanepost") {
        ctx.save()
        ctx.strokeStyle = Neon.rgba(Neon.deepRed, 0.7)
        ctx.lineWidth = 4
        ctx.lineCap = "round"
        ctx.beginPath(); ctx.moveTo(d.x, d.y0); ctx.lineTo(d.x, d.y1); ctx.stroke()
        ctx.lineCap = "butt"
        ctx.restore()
      } else if (d.kind === "lamps") {
        ctx.save()
        for (var lp = 0; lp < d.pts.length; lp++) {
          var L = d.pts[lp]
          var lc = L.c === "ice" ? Neon.ice : (L.c === "amber" ? Neon.amber : Neon.gold)
          ctx.fillStyle = Neon.rgba(lc, 0.10)
          ctx.beginPath(); ctx.arc(L.x, L.y, 8, 0, Math.PI * 2); ctx.fill()
          ctx.fillStyle = Neon.rgba(lc, 0.5)
          ctx.beginPath(); ctx.arc(L.x, L.y, 4.2, 0, Math.PI * 2); ctx.fill()
          ctx.strokeStyle = Neon.rgba(lc, 0.7)
          ctx.lineWidth = 1
          ctx.beginPath(); ctx.arc(L.x, L.y, 4.2, 0, Math.PI * 2); ctx.stroke()
        }
        ctx.restore()
      } else if (d.kind === "starburst") {
        // The purple burst behind the flippers -- on the original it is a
        // solid lavender splash, the brightest thing at the bottom of the
        // table, so it gets real paint rather than a tint.
        ctx.save()
        ctx.fillStyle = Neon.rgba("#7a5fd0", 0.55)
        for (var i = -3; i <= 3; i++) {
          var a = -Math.PI / 2 + i * 0.33
          var reach = i === 0 ? 150 : 128 - Math.abs(i) * 12
          ctx.beginPath()
          ctx.moveTo(d.x, d.y)
          ctx.lineTo(d.x + Math.cos(a - 0.10) * reach, d.y + Math.sin(a - 0.10) * reach)
          ctx.lineTo(d.x + Math.cos(a + 0.10) * reach, d.y + Math.sin(a + 0.10) * reach)
          ctx.closePath(); ctx.fill()
        }
        ctx.restore()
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

      // The original's attack bumpers are the most recognisable thing on the
      // table: a pale cap with a red eight-pointed star painted on it and a
      // green eye at the centre. Ours were bare amber rings, which read as
      // holes rather than as the thing the ball is supposed to go and hammer.
      Item {
        id: bump
        required property int index
        property real flash: 0
        readonly property var spec: view.table.bumpers[index]
        x: view.u(spec.x) - width / 2
        y: view.u(spec.y) - height / 2
        width: view.u(spec.r * 2)
        height: width
        scale: 1 + flash * 0.16

        // The cap: solid ivory, shading to grey at the rim, brightening when
        // it pops.
        Rectangle {
          anchors.fill: parent
          radius: width / 2
          gradient: Gradient {
            GradientStop { position: 0; color: Qt.lighter("#f2ecd8", 1 + bump.flash * 0.05) }
            GradientStop { position: 1; color: "#b8b09a" }
          }
          border.width: Math.max(2, view.u(2.2))
          border.color: Qt.alpha("#6a6250", 0.9)
        }
        // Eight red petals, struck from the centre.
        Repeater {
          model: 8
          Rectangle {
            required property int index
            width: bump.width * 0.38
            height: Math.max(1, view.u(4.2))
            radius: height / 2
            x: bump.width / 2
            y: bump.height / 2 - height / 2
            transformOrigin: Item.Left
            rotation: index * 45
            color: Qt.alpha("#c82818", 0.9 + bump.flash * 0.1)
          }
        }
        // The dark eye with its red pupil.
        Rectangle {
          anchors.centerIn: parent
          width: parent.width * 0.30
          height: width
          radius: width / 2
          color: "#1a1430"
          border.width: 1
          border.color: Qt.alpha("#f2ecd8", 0.7)
        }
        Rectangle {
          anchors.centerIn: parent
          width: parent.width * 0.13
          height: width
          radius: width / 2
          color: Qt.alpha("#e03820", 0.75 + bump.flash * 0.25)
        }
        // The pop, as a ring thrown outward.
        Rectangle {
          anchors.centerIn: parent
          width: parent.width * (1.15 + bump.flash * 0.5)
          height: width
          radius: width / 2
          color: "transparent"
          border.width: Math.max(1, view.u(1.2))
          border.color: Qt.alpha(Neon.gold, bump.flash * 0.7)
          visible: bump.flash > 0.01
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
        // The three mission standups are painted red, yellow and white, the
        // way the original marks its mission bank.
        readonly property var faceColors: ["#c82818", "#e0b028", "#e4e0d4"]
        readonly property color face: faceColors[index % 3]
        readonly property real len: Math.sqrt((spec.x2 - spec.x1) * (spec.x2 - spec.x1)
                                            + (spec.y2 - spec.y1) * (spec.y2 - spec.y1))
        x: view.u((spec.x1 + spec.x2) / 2) - width / 2
        y: view.u((spec.y1 + spec.y2) / 2) - height / 2
        width: view.u(len)
        height: view.u(9)
        rotation: Math.atan2(spec.y2 - spec.y1, spec.x2 - spec.x1) * 180 / Math.PI

        Rectangle {
          anchors.fill: parent
          radius: view.u(2)
          color: parent.down ? Qt.alpha(parent.face, 0.08) : Qt.alpha(parent.face, 0.6 + parent.flash * 0.4)
          border.width: Math.max(1, view.u(1.6))
          border.color: Qt.alpha(parent.flash > 0.02 ? Neon.gold : Qt.lighter(parent.face, 1.3), parent.down ? 0.18 : 0.95)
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
        // Along the segment, same as the mission bank: the fuel targets are
        // the angled head of the right return rail now, and a vertical bar
        // drawn at x1 sits off the face the ball actually meets.
        readonly property real len: Math.sqrt((spec.x2 - spec.x1) * (spec.x2 - spec.x1)
                                            + (spec.y2 - spec.y1) * (spec.y2 - spec.y1))
        x: view.u((spec.x1 + spec.x2) / 2) - width / 2
        y: view.u((spec.y1 + spec.y2) / 2) - height / 2
        width: view.u(len)
        height: view.u(8)
        rotation: Math.atan2(spec.y2 - spec.y1, spec.x2 - spec.x1) * 180 / Math.PI
        radius: view.u(2)
        color: Qt.alpha(Neon.amber, 0.3 + flash * 0.6)
        border.width: Math.max(1, view.u(1.4))
        border.color: Qt.alpha(Neon.amber, 0.75 + flash * 0.25)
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
        // A saucer's mouth is drawn at its own size, not at its catch radius.
        // Those are different quantities: how close the ball's centre has to
        // come is tuning, how wide the hole looks is art, and using the first
        // for the second made the gravity well a portal wide enough to hide
        // the galaxy painted around it the moment the catch was widened.
        readonly property real visR: spec.visR !== undefined ? spec.visR : spec.r
        x: view.u(spec.x) - width / 2
        y: view.u(spec.y) - height / 2
        width: view.u(visR * 2.4)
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

    // ---- re-entry kickers: the grey cylinders of the original, a brushed
    // steel saucer that flashes when it fires
    Repeater {
      id: kickerRep
      model: view.table && view.table.kickers ? view.table.kickers.length : 0

      Item {
        required property int index
        property real flash: 0
        readonly property var spec: view.table.kickers[index]
        x: view.u(spec.x) - width / 2
        y: view.u(spec.y) - height / 2
        width: view.u(spec.r * 2.3)
        height: width

        Rectangle {
          anchors.fill: parent
          radius: width / 2
          gradient: Gradient {
            GradientStop { position: 0; color: "#9fb2c4" }
            GradientStop { position: 0.6; color: "#4e5e72" }
            GradientStop { position: 1; color: "#232c3a" }
          }
          border.width: Math.max(1, view.u(1.4))
          border.color: Qt.alpha("#d8e4f0", 0.6 + parent.flash * 0.4)
        }
        Rectangle {
          anchors.centerIn: parent
          width: parent.width * 0.45
          height: width
          radius: width / 2
          color: "#131a26"
          border.width: 1
          border.color: Qt.alpha(Neon.steel, 0.8)
        }
      }
    }

    // ---- DATA lane lamps. A collected letter burns steady lime; the lit one
    // -- walked along by the flipper keys, and the skill shot's target on a
    // fresh ball -- pulses gold around it.
    Repeater {
      id: laneRep
      model: view.table ? view.table.lanes.length : 0

      Item {
        id: laneLamp
        required property int index
        property bool lit: false       // letter collected this ball
        property bool litNow: false    // the lamp the flippers can walk
        property real flash: 0
        readonly property var spec: view.table.lanes[index]
        x: view.u(spec.x) - width / 2
        y: view.u(spec.y) - height / 2
        width: view.u(26)
        height: view.u(26)

        Rectangle {
          anchors.centerIn: parent
          width: view.u(36)
          height: width
          radius: width / 2
          color: "transparent"
          border.width: Math.max(1, view.u(1.8))
          border.color: Qt.alpha(Neon.gold, 0.95)
          visible: laneLamp.litNow
          SequentialAnimation on opacity {
            loops: Animation.Infinite
            running: laneLamp.litNow
            NumberAnimation { to: 0.2; duration: 300 }
            NumberAnimation { to: 1; duration: 300 }
          }
        }
        Rectangle {
          anchors.centerIn: parent
          width: view.u(20)
          height: width
          radius: width / 2
          color: parent.lit ? Qt.alpha(Neon.lime, 0.28)
               : parent.litNow ? Qt.alpha(Neon.gold, 0.20)
               : Qt.alpha(Neon.cyan, 0.06)
          border.width: 1
          border.color: parent.lit ? Qt.alpha(Neon.lime, 0.9)
                      : parent.litNow ? Qt.alpha(Neon.gold, 0.8)
                      : Qt.alpha(Neon.cyan, 0.35)
          Behavior on color { ColorAnimation { duration: 140 } }
        }
        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: spec.letter
          color: parent.lit ? Neon.lime
               : parent.litNow ? Neon.gold
               : Qt.alpha(Neon.cyan, 0.55)
          font.family: "monospace"
          font.bold: true
          font.pixelSize: Math.max(8, view.u(12))
        }
      }
    }

    // ---- outlane lamp: extra ball (right). The lamp is the sensor: dark
    // means the outlane pays nothing extra.
    Repeater {
      id: lampRep
      model: view.table ? 1 : 0

      Item {
        required property int index
        readonly property var spec: view.table.xball
        readonly property color tint: Neon.lime
        property bool lit: spec && spec.active !== false
        x: view.u(spec ? spec.x : 0) - width / 2
        y: view.u(spec ? spec.y : 0) - height / 2
        width: view.u(18)
        height: width

        Rectangle {
          anchors.centerIn: parent
          width: parent.width * (parent.lit ? 1.7 : 1.15)
          height: width
          radius: width / 2
          color: "transparent"
          border.width: Math.max(1, view.u(1.2))
          border.color: Qt.alpha(parent.tint, parent.lit ? 0.5 : 0.12)
        }
        Rectangle {
          anchors.fill: parent
          radius: width / 2
          color: Qt.alpha(parent.tint, parent.lit ? 0.85 : 0.10)
          border.width: 1
          border.color: Qt.alpha(parent.tint, parent.lit ? 1 : 0.3)
          Behavior on color { ColorAnimation { duration: 160 } }
        }
      }
    }

    // ---- plunger: the classic red knob on a bright steel spring
    Rectangle {
      id: plunger
      property real charge: 0
      visible: view.table !== null
      width: view.table ? view.u(view.table.plunger.laneRight - view.table.plunger.laneLeft - 6) : 0
      height: view.u(16)
      x: view.table ? view.u(view.table.plunger.laneLeft + 3) : 0
      y: view.table ? view.u(view.table.plunger.y) + view.u(charge * 26) - view.u(plungerKick * 20) : 0
      radius: view.u(4)
      color: Qt.alpha("#c82818", 0.75 + charge * 0.25)
      border.width: Math.max(1, view.u(1.4))
      border.color: "#e8dcd0"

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
            color: Qt.alpha(Neon.ice, 0.4 + plunger.charge * 0.45)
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
            GradientStop { position: 0; color: "#f4f2ec" }
            GradientStop { position: 0.55; color: "#d8d4c8" }
            GradientStop { position: 1; color: "#9a9484" }
          }
          border.width: Math.max(1, view.u(1.2))
          border.color: "#4a4438"
        }
        // The red stripe the original's bats wear along the top edge.
        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.leftMargin: parent.height * 0.3
          anchors.rightMargin: parent.height * 0.2
          height: Math.max(2, parent.height * 0.28)
          radius: height / 2
          color: "#c82818"
        }
        Rectangle {
          anchors.fill: parent
          anchors.margins: -view.u(3)
          radius: height / 2
          color: "transparent"
          border.width: Math.max(1, view.u(2))
          border.color: Qt.alpha(Neon.gold, parent.hit * 0.85)
          visible: parent.hit > 0.01
        }
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          x: 0
          width: view.u(14)
          height: width
          radius: width / 2
          color: Qt.alpha(Neon.steelBlue, 0.5)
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
        id: ballItem
        required property int index
        property bool alive: false
        property bool raised: false    // riding a ramp wire, up off the glass
        property real bx: 0
        property real by: 0
        property real speedFrac: 0
        visible: alive
        scale: raised ? 0.92 : 1.0
        Behavior on scale { NumberAnimation { duration: 120 } }
        width: view.u(view.table ? view.table.ballRadius * 2 : 22)
        height: width
        x: view.u(bx) - width / 2
        y: view.u(by) - height / 2

        // Contact shadow, offset down-right: sells the ball floating above
        // the glass, the trick the pre-rendered original leaned on. On a ramp
        // the wire sits higher, so the shadow drops further and fades.
        Rectangle {
          x: parent.width / 2 - width / 2 + view.u(ballItem.raised ? 8 : 3)
          y: parent.height / 2 - height / 2 + view.u(ballItem.raised ? 11 : 5)
          width: parent.width * 1.1
          height: width
          radius: width / 2
          color: Qt.rgba(0, 0, 0, ballItem.raised ? 0.2 : 0.38)
          Behavior on color { ColorAnimation { duration: 120 } }
        }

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
      if (!it) continue
      // Attract mode: with a ball parked on the plunger, the bumpers breathe
      // in turn, like the idle light show on a machine waiting for a coin.
      it.flash = view.attract
        ? 0.3 + 0.25 * Math.sin(W.time * 2.2 + i * 2.1)
        : T.bumpers[i].flash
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
    for (i = 0; i < kickerRep.count; i++) {
      it = kickerRep.itemAt(i)
      if (it) it.flash = T.kickers[i].flash
    }
    for (i = 0; i < laneRep.count; i++) {
      it = laneRep.itemAt(i)
      if (it) it.flash = T.lanes[i].flash
    }
    for (i = 0; i < lampRep.count; i++) {
      it = lampRep.itemAt(i)
      if (it) it.lit = it.spec && it.spec.active !== false
    }

    for (i = 0; i < ballRep.count; i++) {
      it = ballRep.itemAt(i)
      if (!it) continue
      var b = W.balls[i]
      if (!b || b.mode === "gone" || b.mode === "held") {
        it.alive = (b !== undefined && b !== null && b.mode === "held")
        if (b && b.mode === "held") { it.bx = b.x; it.by = b.y; it.speedFrac = 0 }
        it.raised = false
        for (var g0 = 0; g0 < 8; g0++) {
          var ghost0 = trailRep.itemAt(i * 8 + g0)
          if (ghost0) ghost0.opacity = 0
        }
        continue
      }
      it.alive = true
      it.bx = b.x
      it.by = b.y
      it.raised = b.mode === "rail"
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
  // Lane lamps: which letters the set already has, and which one is lit --
  // the lamp the flipper keys walk, and the skill shot's target on a launch.
  // sweepAll is the bonus-tally light chase: every lamp takes its turn.
  function setLaneState(collected, litIndex, active, sweepAll) {
    for (var i = 0; i < laneRep.count; i++) {
      var it = laneRep.itemAt(i)
      if (!it) continue
      it.lit = collected[it.spec.id] === true
      it.litNow = active && i === litIndex && (sweepAll === true || !it.lit)
    }
  }
  function kickPlunger() { view.plungerKick = 1 }
  function decayKick(dt) {
    if (view.plungerKick > 0) view.plungerKick = Math.max(0, view.plungerKick - dt * 7)
  }
  function setHoleArmed(armed) {
    var it = holeRep.itemAt(0)
    if (it) it.armed = armed
  }
}
