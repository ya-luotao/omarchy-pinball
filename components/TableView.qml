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

      // Crackle: short branching veins wandering across the whole bed. The
      // original's marble reads loud and clear -- the veins are the texture
      // of the table, not a whisper on it.
      ctx.lineCap = "round"
      for (var vn = 0; vn < 120; vn++) {
        var vx = rnd() * T.width
        var vy = rnd() * T.height
        var va = rnd() * Math.PI * 2
        ctx.strokeStyle = Neon.rgba(Neon.vein, 0.14 + rnd() * 0.22)
        ctx.lineWidth = 0.9 + rnd() * 1.1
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

      // The bottom of the original's table shades from blue into lavender --
      // the whole flipper basin sits on purple, not on the blue marble above.
      var dusk = ctx.createLinearGradient(0, T.height * 0.52, 0, T.height)
      dusk.addColorStop(0, "rgba(96,66,150,0)")
      dusk.addColorStop(1, "rgba(110,78,168,0.34)")
      ctx.fillStyle = dusk
      ctx.fillRect(0, T.height * 0.52, T.width, T.height * 0.48)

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
        // The side face first: the triangle dropped down-right in near-black,
        // so the slingshot stands off the floor like a wedge.
        ctx.beginPath()
        ctx.moveTo(PG.pts[0][0] + 2.5, PG.pts[0][1] + 4)
        for (var pj = 1; pj < PG.pts.length; pj++) ctx.lineTo(PG.pts[pj][0] + 2.5, PG.pts[pj][1] + 4)
        ctx.closePath()
        ctx.fillStyle = "rgba(2,4,12,0.8)"
        ctx.fill()
        ctx.beginPath()
        ctx.moveTo(PG.pts[0][0], PG.pts[0][1])
        for (pj = 1; pj < PG.pts.length; pj++) ctx.lineTo(PG.pts[pj][0], PG.pts[pj][1])
        ctx.closePath()
        ctx.fillStyle = "#16225a"
        ctx.fill()
        ctx.strokeStyle = Neon.rgba(Neon.trimRed, 0.95)
        ctx.lineWidth = 3.0
        ctx.stroke()
        // The bolt: a jagged walk from the topmost vertex to the middle of
        // the opposite side, filling the face the way the original's
        // crackling arc does -- a wide dim corona under a hot core. Anchored
        // by geometry rather than vertex order, so the mirrored triangle
        // gets the same bolt.
        var vi = 0
        for (pj = 1; pj < PG.pts.length; pj++) if (PG.pts[pj][1] < PG.pts[vi][1]) vi = pj
        var ox = 0, oy = 0, on = 0
        for (pj = 0; pj < PG.pts.length; pj++) {
          if (pj === vi) continue
          ox += PG.pts[pj][0]; oy += PG.pts[pj][1]; on++
        }
        ox /= on; oy /= on
        var tx = PG.pts[vi][0] + (ox - PG.pts[vi][0]) * 0.3
        var ty = PG.pts[vi][1] + (oy - PG.pts[vi][1]) * 0.3
        var bxp = PG.pts[vi][0] + (ox - PG.pts[vi][0]) * 0.72
        var byp = PG.pts[vi][1] + (oy - PG.pts[vi][1]) * 0.72
        for (var bp = 0; bp < 3; bp++) {
          ctx.strokeStyle = bp === 0 ? Neon.rgba("#58a4dc", 0.3)
                          : bp === 1 ? Neon.rgba(Neon.ice, 0.45)
                          : Neon.rgba("#eaf6ff", 0.95)
          ctx.lineWidth = bp === 0 ? 8 : bp === 1 ? 4.6 : 1.8
          ctx.beginPath()
          ctx.moveTo(tx, ty)
          var jag = 5
          for (var bj = 1; bj <= jag; bj++) {
            var f = bj / jag
            var jx = tx + (bxp - tx) * f + (bj % 2 ? 7 : -7) * (bj < jag ? 1 : 0)
            var jy = ty + (byp - ty) * f + (bj % 2 ? -3 : 3)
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
        // A metal post: shadow on the floor, dark body, bright rim.
        ctx.beginPath(); ctx.arc(p.x + 1.5, p.y + 2.5, p.r + 1.5, 0, Math.PI * 2)
        ctx.fillStyle = "rgba(0,0,0,0.35)"
        ctx.fill()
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

      // ---- the shooter lane is a solid wooden channel on the original:
      // warm brown boards with a soft sheen, not bare playfield with a ladder
      // drawn on it
      var chan = ctx.createLinearGradient(T.laneX, 0, T.rightX, 0)
      chan.addColorStop(0, "#3c2a1a")
      chan.addColorStop(0.45, "#5a4026")
      chan.addColorStop(1, "#322216")
      ctx.fillStyle = chan
      ctx.fillRect(T.laneX + 2, 212, T.rightX - T.laneX - 4, 506)
      // Board seams across the channel.
      ctx.strokeStyle = "rgba(16,8,2,0.5)"
      ctx.lineWidth = 1
      for (var ly = 240; ly < 712; ly += 30) {
        ctx.beginPath(); ctx.moveTo(T.laneX + 3, ly); ctx.lineTo(T.rightX - 3, ly); ctx.stroke()
      }
      // The sheen down the middle of the wood.
      var sheen = ctx.createLinearGradient(T.laneX, 0, T.rightX, 0)
      sheen.addColorStop(0, "rgba(255,220,170,0)")
      sheen.addColorStop(0.5, "rgba(255,220,170,0.10)")
      sheen.addColorStop(1, "rgba(255,220,170,0)")
      ctx.fillStyle = sheen
      ctx.fillRect(T.laneX + 2, 212, T.rightX - T.laneX - 4, 506)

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
      // A rail reads as sculpted furniture only once it has some meat on it;
      // hairline guides are what made the bottom of the table look like wire.
      var thick = (c.w || 0) * 2 + 8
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
      // Painted metal standing off the playfield: first the side face -- the
      // same rail dropped down-right in near-black, so every guide reads as
      // a solid block lit from the top-left -- then the body, the red trim
      // stripe the original wears on nearly every guide, and a pale edge
      // down the middle where the light catches the top of the rail. Below
      // the slingshots the original's guides are sculpted lavender claws, so
      // the body shades purple down there.
      var claw = (c.y1 + c.y2) / 2 > 560
      ctx.strokeStyle = "rgba(2,4,12,0.8)"
      ctx.lineWidth = thick + 4
      ctx.beginPath(); ctx.moveTo(c.x1 + 2.5, c.y1 + 4); ctx.lineTo(c.x2 + 2.5, c.y2 + 4); ctx.stroke()
      ctx.strokeStyle = Neon.rgba(claw ? "#46347e" : Neon.wallBody, 0.96)
      ctx.lineWidth = thick + 4
      ctx.beginPath(); ctx.moveTo(c.x1, c.y1); ctx.lineTo(c.x2, c.y2); ctx.stroke()
      ctx.strokeStyle = Neon.rgba(Neon.trimRed, 0.85)
      ctx.lineWidth = Math.max(2.2, thick * 0.52)
      ctx.beginPath(); ctx.moveTo(c.x1, c.y1); ctx.lineTo(c.x2, c.y2); ctx.stroke()
      ctx.strokeStyle = Neon.rgba(claw ? "#b9a8ec" : Neon.wallHi, 0.75)
      ctx.lineWidth = Math.max(1.2, thick * 0.18)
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
      // sparse rungs between them, no glow -- mostly empty air between the
      // wires, so the playfield shows through.
      ctx.strokeStyle = Neon.rgba(Neon.metalDark, 0.5)
      ctx.lineWidth = 18
      ctx.beginPath()
      ctx.moveTo(pts[0][0], pts[0][1])
      for (i = 1; i < pts.length; i++) ctx.lineTo(pts[i][0], pts[i][1])
      ctx.stroke()

      // Rungs between the two rails.
      ctx.strokeStyle = Neon.rgba(Neon.metal, 0.6)
      ctx.lineWidth = 1.3
      for (i = 0; i + 1 < pts.length; i++) {
        var dx = pts[i + 1][0] - pts[i][0], dy = pts[i + 1][1] - pts[i][1]
        var len = Math.sqrt(dx * dx + dy * dy)
        var nx = -dy / len, ny = dx / len
        var steps = Math.max(1, Math.round(len / 30))
        for (var s = 0; s <= steps; s++) {
          var px = pts[i][0] + dx * (s / steps), py = pts[i][1] + dy * (s / steps)
          ctx.beginPath()
          ctx.moveTo(px - nx * 9, py - ny * 9)
          ctx.lineTo(px + nx * 9, py + ny * 9)
          ctx.stroke()
        }
      }

      ctx.strokeStyle = Neon.rgba("#eef4fa", 0.95)
      ctx.lineWidth = 2.2
      for (var side = -1; side <= 1; side += 2) {
        ctx.beginPath()
        for (i = 0; i + 1 < pts.length; i++) {
          var ex = pts[i + 1][0] - pts[i][0], ey = pts[i + 1][1] - pts[i][1]
          var el = Math.sqrt(ex * ex + ey * ey)
          var ox = -ey / el * 9 * side, oy = ex / el * 9 * side
          if (i === 0) ctx.moveTo(pts[i][0] + ox, pts[i][1] + oy)
          ctx.lineTo(pts[i + 1][0] + ox, pts[i + 1][1] + oy)
        }
        ctx.stroke()
      }
    }

    function paintLane(ctx, lane) {
      // The original marks its lanes with small yellow arrows.
      ctx.strokeStyle = Neon.rgba(Neon.gold, 0.55)
      ctx.lineWidth = 1.8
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
        // Trace the outline with rounded corners: the original's mass is an
        // organic curl, not a cut gem. Corners pull in by at most 20 units
        // (and never past a wall vertex's edge midpoint), so the painted
        // edge still hugs the edge the ball meets.
        ctx.beginPath()
        var wn = d.pts.length
        for (var wv = 0; wv < wn; wv++) {
          var vp = d.pts[(wv + wn - 1) % wn], vv = d.pts[wv], vn = d.pts[(wv + 1) % wn]
          var d1 = Math.hypot(vv[0] - vp[0], vv[1] - vp[1])
          var d2 = Math.hypot(vn[0] - vv[0], vn[1] - vv[1])
          var rr = Math.min(20, d1 / 2, d2 / 2)
          var a1x = vv[0] + (vp[0] - vv[0]) * rr / d1, a1y = vv[1] + (vp[1] - vv[1]) * rr / d1
          var a2x = vv[0] + (vn[0] - vv[0]) * rr / d2, a2y = vv[1] + (vn[1] - vv[1]) * rr / d2
          if (wv === 0) ctx.moveTo(a1x, a1y)
          else ctx.lineTo(a1x, a1y)
          ctx.quadraticCurveTo(vv[0], vv[1], a2x, a2y)
        }
        ctx.closePath()
        // The mass is raised: same outline dropped down-right as its shadow
        // and footing before the lit body goes on.
        ctx.save()
        ctx.translate(3, 5)
        ctx.fillStyle = "rgba(2,4,12,0.7)"
        ctx.fill()
        ctx.restore()
        var wg = ctx.createLinearGradient(d.pts[0][0], d.pts[0][1], 174, 440)
        wg.addColorStop(0, "#8a76d8")
        wg.addColorStop(0.5, "#6a54b8")
        wg.addColorStop(1, "#46348a")
        ctx.fillStyle = wg
        ctx.fill()
        ctx.strokeStyle = Neon.rgba("#b9a8ec", 0.9)
        ctx.lineWidth = 2.2
        ctx.stroke()
        // The mass is corrugated on the original: ribbed shading running down
        // the slope, every ridge catching the light in turn.
        ctx.save()
        ctx.clip()
        ctx.strokeStyle = "rgba(28,18,58,0.4)"
        ctx.lineWidth = 3.2
        for (var rib = 0; rib < 22; rib++) {
          var rx0 = d.pts[0][0] - 80 + rib * 13
          ctx.beginPath()
          ctx.moveTo(rx0, d.pts[0][1] - 50)
          ctx.lineTo(rx0 + 130, d.pts[0][1] + 420)
          ctx.stroke()
        }
        ctx.strokeStyle = "rgba(200,180,250,0.28)"
        ctx.lineWidth = 1.4
        for (var rib2 = 0; rib2 < 22; rib2++) {
          var rx1 = d.pts[0][0] - 76 + rib2 * 13
          ctx.beginPath()
          ctx.moveTo(rx1, d.pts[0][1] - 50)
          ctx.lineTo(rx1 + 130, d.pts[0][1] + 420)
          ctx.stroke()
        }
        // The crest overhang: a shadow band just under the top edge, so the
        // mass reads as a curling wave rather than a flat slab.
        ctx.strokeStyle = "rgba(20,10,44,0.45)"
        ctx.lineWidth = 13
        ctx.lineCap = "round"
        ctx.beginPath()
        ctx.moveTo(d.pts[0][0] + 8, d.pts[0][1] + 11)
        ctx.lineTo(d.pts[1][0], d.pts[1][1] + 13)
        ctx.lineTo(d.pts[2][0] - 4, d.pts[2][1] + 10)
        ctx.stroke()
        ctx.lineCap = "butt"
        ctx.restore()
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
        // A soft teal glow spilling past the lamp rings.
        var glow = ctx.createRadialGradient(d.x, d.y, d.r * 0.5, d.x, d.y, d.r * 1.12)
        glow.addColorStop(0, "rgba(70,180,200,0.22)")
        glow.addColorStop(1, "rgba(70,180,200,0)")
        ctx.fillStyle = glow
        ctx.beginPath(); ctx.arc(d.x, d.y, d.r * 1.12, 0, Math.PI * 2); ctx.fill()
        var gwg = ctx.createRadialGradient(d.x, d.y, 4, d.x, d.y, d.r * 0.76)
        gwg.addColorStop(0, "#46b4c8")
        gwg.addColorStop(0.7, "#226a80")
        gwg.addColorStop(1, "#123850")
        ctx.fillStyle = gwg
        ctx.beginPath(); ctx.arc(d.x, d.y, d.r * 0.76, 0, Math.PI * 2); ctx.fill()
        // Cracks across the disc, the way the original's ice is veined.
        ctx.strokeStyle = Neon.rgba("#b8e8f8", 0.55)
        ctx.lineWidth = 1.3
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
          ctx.fillStyle = dot % 2 ? "#e4f2fc" : "#2a4a92"
          ctx.beginPath(); ctx.arc(d.x + Math.cos(a) * d.r * 0.9, d.y + Math.sin(a) * d.r * 0.9, 5.0, 0, Math.PI * 2); ctx.fill()
        }
        for (var dt2 = 0; dt2 < 13; dt2++) {
          var a2 = dt2 / 13 * Math.PI * 2 + 0.35
          ctx.fillStyle = dt2 % 2 ? "#f4bc40" : "#d86824"
          ctx.beginPath(); ctx.arc(d.x + Math.cos(a2) * d.r * 0.62, d.y + Math.sin(a2) * d.r * 0.62, 5.2, 0, Math.PI * 2); ctx.fill()
        }
        ctx.fillStyle = "#0a1630"
        ctx.beginPath(); ctx.arc(d.x, d.y, 9, 0, Math.PI * 2); ctx.fill()
        ctx.fillStyle = "#d03020"
        ctx.beginPath(); ctx.arc(d.x, d.y, 4.6, 0, Math.PI * 2); ctx.fill()
        ctx.restore()
      } else if (d.kind === "hyperspace") {
        // The hyperspace chamber is a kickout wearing a red-and-white striped
        // collar -- one of the original's most recognisable pieces of
        // hardware. Corner saucer trim plus the four progress lamps beside it.
        ctx.save()
        for (var st2 = 0; st2 < 12; st2++) {
          var sa = st2 / 12 * Math.PI * 2
          ctx.strokeStyle = st2 % 2 ? Neon.rgba("#d8dce8", 0.9) : Neon.rgba(Neon.deepRed, 0.9)
          ctx.lineWidth = 4.2
          ctx.beginPath()
          ctx.arc(d.x, d.y, d.r + 2, sa, sa + Math.PI / 6)
          ctx.stroke()
        }
        ctx.strokeStyle = Neon.rgba(Neon.ice, 0.6)
        ctx.lineWidth = 1.4
        ctx.beginPath(); ctx.arc(d.x, d.y, d.r + 4.4, 0, Math.PI * 2); ctx.stroke()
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
        // The original's top rail is studded with red reflector bands the
        // whole way round the arch -- little rectangular plaques straddling
        // the wall, and they are the one warm accent up there.
        ctx.save()
        for (var ad = 0; ad < d.n; ad++) {
          var aa = (d.from + (d.to - d.from) * (ad / (d.n - 1))) * Math.PI / 180
          var ax = d.cx + d.rx * Math.cos(aa), ay = d.cy - d.ry * Math.sin(aa)
          var ta = Math.atan2(-d.ry * Math.cos(aa), -d.rx * Math.sin(aa))
          ctx.save()
          ctx.translate(ax, ay)
          ctx.rotate(ta)
          ctx.fillStyle = Neon.rgba(Neon.deepRed, 0.9)
          ctx.fillRect(-3.8, -2, 7.6, 4)
          ctx.strokeStyle = "rgba(10,8,16,0.7)"
          ctx.lineWidth = 0.8
          ctx.strokeRect(-3.8, -2, 7.6, 4)
          ctx.restore()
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
        // Rollover buttons: on the original these are solid cream discs with
        // a dark rim and a specular dot, not glowing rings -- hardware, not
        // light bulbs.
        ctx.save()
        for (var lp = 0; lp < d.pts.length; lp++) {
          var L = d.pts[lp]
          var lc = L.c === "ice" ? "#e8ddc0" : (L.c === "amber" ? "#e8c040" : "#f0d878")
          ctx.fillStyle = Neon.rgba(lc, 0.14)
          ctx.beginPath(); ctx.arc(L.x, L.y, 8, 0, Math.PI * 2); ctx.fill()
          ctx.fillStyle = Neon.rgba(lc, 0.92)
          ctx.beginPath(); ctx.arc(L.x, L.y, 4.6, 0, Math.PI * 2); ctx.fill()
          ctx.strokeStyle = "rgba(8,10,20,0.7)"
          ctx.lineWidth = 1.1
          ctx.beginPath(); ctx.arc(L.x, L.y, 4.6, 0, Math.PI * 2); ctx.stroke()
          ctx.fillStyle = "rgba(255,255,255,0.75)"
          ctx.beginPath(); ctx.arc(L.x - 1.3, L.y - 1.4, 1.2, 0, Math.PI * 2); ctx.fill()
        }
        ctx.restore()
      } else if (d.kind === "planet") {
        // A small ringed planet sitting on the marble, lit like everything
        // else from the top-left. The ring passes behind the body's top and
        // in front of its bottom.
        ctx.save()
        ctx.save()
        ctx.translate(d.x, d.y)
        ctx.rotate(-0.38)
        ctx.strokeStyle = "rgba(190,200,228,0.4)"
        ctx.lineWidth = 2
        ctx.beginPath(); ctx.ellipse(0, 0, d.r * 1.75, d.r * 0.5, 0, Math.PI, Math.PI * 2); ctx.stroke()
        ctx.restore()
        var pg = ctx.createRadialGradient(d.x - d.r * 0.4, d.y - d.r * 0.4, d.r * 0.15, d.x, d.y, d.r)
        pg.addColorStop(0, "#96a2c0")
        pg.addColorStop(0.6, "#4c567a")
        pg.addColorStop(1, "#20263e")
        ctx.fillStyle = pg
        ctx.beginPath(); ctx.arc(d.x, d.y, d.r, 0, Math.PI * 2); ctx.fill()
        ctx.strokeStyle = "rgba(24,30,52,0.55)"
        ctx.lineWidth = 1.4
        for (var pb = -1; pb <= 1; pb++) {
          ctx.beginPath()
          ctx.ellipse(d.x, d.y + pb * d.r * 0.35, d.r * 0.88, d.r * 0.26, 0, 0.15, Math.PI - 0.15)
          ctx.stroke()
        }
        ctx.save()
        ctx.translate(d.x, d.y)
        ctx.rotate(-0.38)
        ctx.strokeStyle = "rgba(205,215,238,0.6)"
        ctx.lineWidth = 2.2
        ctx.beginPath(); ctx.ellipse(0, 0, d.r * 1.75, d.r * 0.5, 0, 0, Math.PI); ctx.stroke()
        ctx.restore()
        ctx.restore()
      } else if (d.kind === "crater") {
        // A meteor pit: dark floor shading to nothing, with the rim catching
        // the light on the top-left like every other raised lip on the table.
        ctx.save()
        var cg = ctx.createRadialGradient(d.x, d.y, 1, d.x, d.y, d.r)
        cg.addColorStop(0, "rgba(8,12,26,0.85)")
        cg.addColorStop(0.7, "rgba(18,26,52,0.45)")
        cg.addColorStop(1, "rgba(18,26,52,0)")
        ctx.fillStyle = cg
        ctx.beginPath(); ctx.arc(d.x, d.y, d.r, 0, Math.PI * 2); ctx.fill()
        ctx.strokeStyle = "rgba(160,180,220,0.45)"
        ctx.lineWidth = 1.3
        ctx.beginPath(); ctx.arc(d.x, d.y, d.r * 0.8, Math.PI * 0.65, Math.PI * 1.45)
        ctx.stroke()
        ctx.restore()
      } else if (d.kind === "starburst") {
        // The purple burst behind the flippers -- on the original it is a
        // crown of sharp lavender spikes, narrow at the base and pointed at
        // the tip, tallest in the middle, the brightest thing at the bottom
        // of the table, so it gets real paint rather than a tint.
        ctx.save()
        ctx.fillStyle = Neon.rgba("#8a70dc", 0.72)
        ctx.strokeStyle = Neon.rgba("#3a2a70", 0.8)
        ctx.lineWidth = 1.4
        for (var i = -5; i <= 5; i++) {
          var a = -Math.PI / 2 + i * 0.21
          var reach = 200 - Math.abs(i) * 13 - (Math.abs(i) % 2 ? 12 : 0)
          // Wide bases that overlap the neighbours into a solid mass, so the
          // burst reads as one splash with sharp spikes rising out of it.
          ctx.beginPath()
          ctx.moveTo(d.x + Math.cos(a - 0.10) * 46, d.y + Math.sin(a - 0.10) * 46)
          ctx.lineTo(d.x + Math.cos(a) * reach, d.y + Math.sin(a) * reach)
          ctx.lineTo(d.x + Math.cos(a + 0.10) * 46, d.y + Math.sin(a + 0.10) * 46)
          ctx.closePath(); ctx.fill(); ctx.stroke()
        }
        ctx.restore()
      } else if (d.kind === "engine") {
        // The red thrust feathers under the right bumper: one jagged flame
        // cluster leaning down-left, feather grooves and an ice-blue arc
        // across it, the original's exhaust art between the black hole and
        // the right rail.
        ctx.save()
        ctx.translate(d.x, d.y)
        var ang = 1.95
        var edx = Math.cos(ang), edy = Math.sin(ang)
        var epx = -edy, epy = edx
        var elen = 112, ewid = 26
        // Outline: a zigzag band, big teeth on the trailing side, smaller on
        // the leading side, blunt at the tip.
        ctx.beginPath()
        ctx.moveTo(epx * ewid * 0.9, epy * ewid * 0.9)
        var teeth = 6
        for (var et = 1; et <= teeth; et++) {
          var etf = et / teeth
          var eoff = (et % 2 ? 1.0 : 0.42) * ewid * (1 - etf * 0.35)
          ctx.lineTo(edx * elen * etf + epx * eoff, edy * elen * etf + epy * eoff)
        }
        ctx.lineTo(edx * (elen + 8), edy * (elen + 8))
        for (et = teeth; et >= 1; et--) {
          etf = et / teeth
          eoff = (et % 2 ? -0.45 : -1.05) * ewid * (1 - etf * 0.35)
          ctx.lineTo(edx * elen * etf + epx * eoff, edy * elen * etf + epy * eoff)
        }
        ctx.lineTo(-epx * ewid * 0.9, -epy * ewid * 0.9)
        ctx.closePath()
        var efg = ctx.createLinearGradient(0, 0, edx * elen, edy * elen)
        efg.addColorStop(0, "#e8502e")
        efg.addColorStop(0.6, "#c02a24")
        efg.addColorStop(1, "#6e1218")
        ctx.fillStyle = efg
        ctx.fill()
        ctx.strokeStyle = "rgba(28,6,12,0.9)"
        ctx.lineWidth = 2
        ctx.stroke()
        // Feather grooves: two jagged seams splitting the cluster into blades.
        ctx.strokeStyle = "rgba(60,8,14,0.75)"
        ctx.lineWidth = 2.2
        for (var eg = 0; eg < 2; eg++) {
          var goff = eg === 0 ? ewid * 0.32 : -ewid * 0.34
          ctx.beginPath()
          ctx.moveTo(epx * goff, epy * goff)
          for (var ej = 1; ej <= 5; ej++) {
            var gj = ej / 5
            ctx.lineTo(edx * elen * 0.92 * gj + epx * (goff + (ej % 2 ? 6 : -6)),
                       edy * elen * 0.92 * gj + epy * (goff + (ej % 2 ? 6 : -6)))
          }
          ctx.stroke()
        }
        // The arc: a jagged ice-blue walk, corona under a hot core like the
        // slingshot bolts.
        for (var ebp = 0; ebp < 2; ebp++) {
          ctx.strokeStyle = ebp === 0 ? "rgba(88,164,220,0.35)" : "rgba(230,244,255,0.85)"
          ctx.lineWidth = ebp === 0 ? 5 : 1.6
          ctx.beginPath()
          ctx.moveTo(edx * 8, edy * 8)
          for (ej = 1; ej <= 6; ej++) {
            ctx.lineTo(edx * (8 + 16 * ej) + epx * (ej % 2 ? 10 : -10),
                       edy * (8 + 16 * ej) + epy * (ej % 2 ? 10 : -10))
          }
          ctx.stroke()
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

        // Drop shadow, thrown down-right by the top-left light.
        Rectangle {
          anchors.centerIn: parent
          anchors.horizontalCenterOffset: view.u(2)
          anchors.verticalCenterOffset: view.u(4)
          width: parent.width * 1.3
          height: width
          radius: width / 2
          color: Qt.rgba(0, 0, 0, 0.4)
        }
        // The cylinder body under the cap, dropped a touch so the cap sits on
        // it -- light across the top, shade pooling at the bottom.
        Rectangle {
          anchors.centerIn: parent
          anchors.verticalCenterOffset: view.u(2.5)
          width: parent.width * 1.24
          height: width
          radius: width / 2
          gradient: Gradient {
            GradientStop { position: 0; color: "#2c2654" }
            GradientStop { position: 1; color: "#0c0a1c" }
          }
          border.width: Math.max(1, view.u(1.2))
          border.color: Qt.alpha("#4a4480", 0.8)
        }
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
        // The green eye at the centre, ringed in cream like the original's.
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
          width: parent.width * 0.20
          height: width
          radius: width / 2
          color: Qt.alpha("#2e9a4e", 0.8 + bump.flash * 0.2)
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
          color: Qt.rgba(0, 0, 0, 0.35)
          transform: Translate { x: view.u(2); y: view.u(3) }
        }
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

        // Drop shadow under the collar.
        Rectangle {
          anchors.centerIn: parent
          anchors.horizontalCenterOffset: view.u(1.5)
          anchors.verticalCenterOffset: view.u(3)
          width: parent.width * 1.04
          height: width
          radius: width / 2
          color: Qt.rgba(0, 0, 0, 0.4)
        }
        // The collar: a metal ring, lit across the top and shading away at
        // the bottom.
        Rectangle {
          anchors.fill: parent
          radius: width / 2
          gradient: Gradient {
            GradientStop { position: 0; color: "#8a7ac0" }
            GradientStop { position: 0.5; color: "#44366e" }
            GradientStop { position: 1; color: "#16102e" }
          }
          border.width: Math.max(1, view.u(1))
          border.color: Qt.alpha(parent.armed ? Neon.lime : Neon.violet, 0.5 + parent.flash * 0.5)
        }
        // The pit sits a touch high inside the collar, so the bottom rim
        // reads thicker -- the cheap trick that makes a flat circle a hole
        // you are looking down into.
        Rectangle {
          id: pit
          anchors.centerIn: parent
          anchors.verticalCenterOffset: -view.u(1.5)
          width: parent.width * 0.82
          height: width
          radius: width / 2
          color: "#01030a"
        }
        // The swirl: a dashed ring that never stops turning.
        Canvas {
          id: swirl
          anchors.fill: pit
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
          anchors.centerIn: parent
          anchors.horizontalCenterOffset: view.u(1.5)
          anchors.verticalCenterOffset: view.u(3)
          width: parent.width
          height: width
          radius: width / 2
          color: Qt.rgba(0, 0, 0, 0.35)
        }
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

        // The cream rollover button the lamp sits in -- hardware first,
        // light second, same as the round buttons dotting the playfield.
        Rectangle {
          anchors.centerIn: parent
          width: view.u(23)
          height: width
          radius: width / 2
          color: "#dcc880"
          border.width: Math.max(1, view.u(1.2))
          border.color: Qt.rgba(0.05, 0.06, 0.12, 0.7)
        }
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
          color: parent.lit ? "#1a7a2e"
               : parent.litNow ? "#966a08"
               : Qt.alpha("#2c3c5c", 0.85)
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

    // ---- plunger: the classic red knob on a bright steel spring, seated in
    // a chrome housing at the foot of the lane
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

      // The chrome collar the knob rides in.
      Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.bottom
        anchors.topMargin: -view.u(1)
        width: parent.width + view.u(4)
        height: view.u(4)
        radius: view.u(2)
        gradient: Gradient {
          GradientStop { position: 0; color: "#c8d4e2" }
          GradientStop { position: 1; color: "#4a5868" }
        }
        border.width: 1
        border.color: Qt.alpha("#1c2430", 0.8)
      }

      // Spring: a stack of bars that squashes as the plunger is drawn back.
      Column {
        y: parent.height + view.u(3)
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

    // The housing plate at the very foot of the lane: brushed steel with a
    // dark lower edge, the thing the spring bottoms out against.
    Rectangle {
      visible: view.table !== null
      width: view.table ? view.u(view.table.plunger.laneRight - view.table.plunger.laneLeft - 2) : 0
      height: view.u(10)
      x: view.table ? view.u(view.table.plunger.laneLeft + 1) : 0
      y: view.table ? view.u(view.table.plunger.y) + view.u(34) : 0
      radius: view.u(2)
      gradient: Gradient {
        GradientStop { position: 0; color: "#aebccf" }
        GradientStop { position: 0.5; color: "#5c6c80" }
        GradientStop { position: 1; color: "#232c3a" }
      }
      border.width: 1
      border.color: Qt.alpha("#141c28", 0.9)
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

        // The bat's shadow on the floor, thrown down-right.
        Rectangle {
          anchors.fill: parent
          radius: height / 2
          color: Qt.rgba(0, 0, 0, 0.35)
          transform: Translate { x: view.u(2.5); y: view.u(4) }
        }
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

        // Speed halo: the faster it goes the harder it burns; multiball turns
        // warm so the extra balls read at a glance. Silver, not neon -- the
        // classic table's ball is chrome, and chrome does not glow cyan.
        Rectangle {
          anchors.fill: parent
          anchors.margins: -view.u(6)
          radius: width / 2
          color: "transparent"
          border.width: Math.max(1, view.u(1.4))
          border.color: view.multiball
            ? Qt.alpha("#e8d8a0", 0.18 + parent.speedFrac * 0.45)
            : Qt.alpha("#e8f0f8", 0.10 + parent.speedFrac * 0.38)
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
        ghost.color = view.multiball ? "#e8d8a0" : "#cfe0ec"
        ghost.opacity = frac * 0.3 * Math.min(1, sp / 900)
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
