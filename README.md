# Neon Cadet

A full pinball table on the [Omarchy](https://omarchy.org) shell overlay (Omarchy 4 "Quattro" or later) — plunger, flippers, ramps, missions and nine ranks, in the spirit of *3D Pinball for Windows – Space Cadet*, rebuilt in neon.

<p align="center">
  <img src="screenshots/table.png" alt="The playfield" width="44%" />
  <img src="screenshots/hud.png" alt="Score, mission and rank ladder" width="31%" />
</p>

Summon it, play a ball, press `ESC`. The game is left exactly where you stopped, so the next summon picks the same ball back up — it is a break from work, not another thing to finish.

- **A real table, not a toy** — a shooter lane with a one-way gate, an orbit around the arch, a pop-bumper cluster, a drop-target bank, two climbing ramps, two saucers, a spinner, slingshots, in- and outlanes, and a drain between the flippers.
- **Physics in table units** — a 22-unit ball, a playfield tilted about six degrees, flipper tips that sweep at six metres a second. Contact points carry the flipper's own velocity, so a ball met at the tip leaves harder than one met at the base, and aiming off the tip is a thing you can learn. The stroke is asymmetric like a real machine's: the solenoid snaps the flipper up at full speed and gravity brings it back at less than half that, so trapping is something you do rather than something that happens.
- **Ball save** — the first eight seconds of every ball are on the house. A drain in the window comes straight back out of the lane at three-quarter power, and the mission you were flying carries on through it.
- **Shot lights** — a pulsing ring marks every shot the table is asking for right now: the mission's remaining goals, the firewall bank when it matters, the wormhole while multiball is paying jackpots.
- **Nine missions, nine ranks** — knock the firewall bank down to light the black hole, shoot it to fly a mission, finish one to be promoted. Cadet to Fleet Admiral, with an extra ball at two of the rungs.
- **Skill shot, combos, D-A-T-A lanes, multiball and jackpots** — and a tilt that goes dead if you shove the cabinet three times, same as leaning on the real thing. One of the four top lanes is always lit: the flipper keys walk the lamp along, a lit pass pays triple, and the plunge that drops into it is the skill shot. A drained ball tallies its bonus with the lights ticking, and a tilt forfeits it.
- **Bar widget** — the table in eight strokes; the tooltip carries your best score and highest rank, the panel sets balls per game and sound.

## Install

```bash
omarchy plugin add https://github.com/ya-luotao/omarchy-pinball.git --enable
```

Everything it needs is already on an Omarchy box: `head` from coreutils for the
bounded stats read, and `omarchy-notification-send` for the game-over notice.
Sound is optional — the table carries its own synthesized retro effects in
`sounds/` (rebuild them any time with `node tools/gen-sounds.js`) and plays
them through `pw-play` or `paplay`, falling back to the freedesktop system
sounds when the wavs are missing, and staying quiet if neither player is
installed.

## Uninstall

```bash
omarchy plugin remove luotao.pinball
```

That removes the plugin and its bar widget. Two things it does not touch, both
yours to delete if you want them gone:

```bash
# the keybinding, if you added one
$EDITOR ~/.config/hypr/bindings.lua

# high scores, best rank and games played
rm -rf ~/.local/state/omarchy/pinball
```

## Keybinding

Add to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + SHIFT + P", "Pinball",
  [[omarchy-shell shell summon luotao.pinball '{}']])
```

The payload takes `balls` (1–9) and `sound`, and `{"restart": true}` forces a fresh game:

```bash
omarchy-shell shell summon luotao.pinball '{"balls": 5, "sound": false}'
```

## Controls

| Key | |
|---|---|
| `SPACE` | hold to charge the plunger, release to launch |
| `Z` / `/` | left and right flipper — each press also walks the lit D-A-T-A lamp one lane over |
| `X` / `.` | nudge the cabinet — three hard shoves and it tilts |
| `F2` | new game |
| `P` | pause |
| `F3` | show the collision geometry |
| `ESC` | leave the game where it stands |

## Shots

| Shot | |
|---|---|
| **SKILL** | drop the plunge into the lit D-A-T-A lane — walk the lamp with the flipper keys before you let go of SPACE |
| **ORBIT** | all the way round the arch and back down the firewall lane |
| **SPIN** | the spinner in the firewall lane; a fast pass spins it several times |
| **FIREWALL** | the three-panel drop bank. The panels stay down between balls; dropping all three lights the black hole and pays a bonus |
| **BLACK HOLE** | launches the mission you are on |
| **WORMHOLE** | teleports the ball out over the left flipper, ready for the catch; worth a jackpot during multiball |
| **BOOST** / **UPLINK** | the two ramps. Both climb, so a soft shot loses its speed and rolls back out — the rejection is part of the shot |
| **D-A-T-A** | the four top lanes. A full set steps the bonus multiplier; the lit lane pays triple |
| **NODE** | two standup targets on the right |

## Missions

| # | Mission | |
|---|---|---|
| 1 | Practice Run | wake the bumpers up |
| 2 | Selection Test | two firewall panels, then the orbit |
| 3 | Cosmic Plague | two uplink runs against the clock |
| 4 | Satellite Rescue | spell D-A-T-A, then find the wormhole |
| 5 | Time Warp | twenty-five turns of the spinner |
| 6 | Maelstrom | two balls, two black holes |
| 7 | Stroud Insurrection | two nodes and two boost runs |
| 8 | Bio Lab Rescue | the firewall twice, the black hole once |
| 9 | Doomsday Machine | both ramps, over and over |

A mission survives the drain: lose the ball mid-mission and it is still running when the next one is served, with its clock stopped in between. Collected progress — the firewall bank, the D-A-T-A letters — carries across balls too.

## Scores

High scores, best rank and games played live in `~/.local/state/omarchy/pinball/stats.json`.

It is the one document this plugin reads that it may not have written, and both
surfaces that read it — a bar widget and a `keepLoaded` overlay — are resident
for the whole session. So it is not read with QML's `FileView`, which hands the
whole file to the shell before any cap could apply: reads go through `head -c`
(`Safe.readCommand`), which cannot produce more than 64 KiB + 1, and the
`FileView` stays only as a change notifier with `preload: false` and
`blockAllReads`. One byte past the cap is asked for deliberately — that is what
tells an at-the-limit file from an oversized one, and an oversized one is
refused whole rather than truncated. Every field that survives is clamped to
the range the game can produce, since a rank of `1e9` indexes past the ladder
and a `NaN` score sorts the board into garbage. Summon payloads are bounded the
same way, and every `Text` in the plugin is `Text.PlainText`.

## How the table was built

`Physics.js`, `Table.js` and `Game.js` are plain ECMAScript with no Qt in them; the QML only draws and takes input. That is deliberate. It means the table can be played headlessly, and every number in it was set by measurement rather than by eye:

```bash
node tests/sim.js 80 30      # escapes, NaNs, stuck balls, is every shot reachable
node tests/game.js 12        # full games; SKILL=0..1 sets how good the bot is, CAP= caps ball time
node tests/shots.js          # shot chart: what each flipper can actually reach
node tests/lifecycle.js      # extra balls, multiball, tilt, game over, stats round-trip
node tests/bounds.js         # the caps on the stats file and the summon payload
```

The simulator is what found the things playing could not: a slingshot geometry that swallowed the ball and fired it two hundred times a second, an outlane a unit narrower than the ball, friction that welded a resting ball to a slope, two lane rollovers that no ball ever reached — which quietly made one mission impossible to finish — and a multiball spawn point inside a bumper.

## Licence

MIT
