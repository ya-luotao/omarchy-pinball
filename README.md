# Neon Cadet

A full pinball table on the [Omarchy](https://omarchy.org) shell overlay (Omarchy 4 "Quattro" or later) — plunger, flippers, ramps, missions and nine ranks, in the spirit of *3D Pinball for Windows – Space Cadet*, rebuilt in neon.

<p align="center">
  <img src="screenshots/table.png" alt="The playfield" width="44%" />
  <img src="screenshots/hud.png" alt="Score, mission and rank ladder" width="31%" />
</p>

Summon it, play a ball, press `ESC`. The game is left exactly where you stopped, so the next summon picks the same ball back up — it is a break from work, not another thing to finish.

- **A real table, not a toy** — a shooter lane with a one-way gate, an orbit around the arch, a pop-bumper cluster, a drop-target bank, two climbing ramps, two saucers, a spinner, slingshots, in- and outlanes, and a drain between the flippers.
- **Physics in table units** — a 22-unit ball, a playfield tilted about six degrees, flipper tips that sweep at six metres a second. Contact points carry the flipper's own velocity, so a ball met at the tip leaves harder than one met at the base, and aiming off the tip is a thing you can learn.
- **Nine missions, nine ranks** — knock the firewall bank down to light the black hole, shoot it to fly a mission, finish one to be promoted. Cadet to Fleet Admiral, with an extra ball at two of the rungs.
- **Skill shot, combos, D-A-T-A lanes, multiball and jackpots** — and a tilt that goes dead if you shove the cabinet three times, same as leaning on the real thing.
- **Bar widget** — the table in eight strokes; the tooltip carries your best score and highest rank, the panel sets balls per game and sound.

## Install

```bash
omarchy plugin add https://github.com/ya-luotao/omarchy-pinball.git --enable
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
| `Z` / `/` | left and right flipper |
| `X` / `.` | nudge the cabinet — three hard shoves and it tilts |
| `F2` | new game |
| `P` | pause |
| `F3` | show the collision geometry |
| `ESC` | leave the game where it stands |

## Shots

| Shot | |
|---|---|
| **SKILL** | the arch crown, lit for the first six seconds of a ball |
| **ORBIT** | all the way round the arch and back down the firewall lane |
| **SPIN** | the spinner in the firewall lane; a fast pass spins it several times |
| **FIREWALL** | the three-panel drop bank. The panels stay down between balls; dropping all three lights the black hole and pays a bonus |
| **BLACK HOLE** | launches the mission you are on |
| **WORMHOLE** | worth a jackpot during multiball |
| **BOOST** / **UPLINK** | the two ramps. Both climb, so a soft shot loses its speed and rolls back out — the rejection is part of the shot |
| **D-A-T-A** | the four top lanes. A full set steps the bonus multiplier |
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

## How the table was built

`Physics.js`, `Table.js` and `Game.js` are plain ECMAScript with no Qt in them; the QML only draws and takes input. That is deliberate. It means the table can be played headlessly, and every number in it was set by measurement rather than by eye:

```bash
node tests/sim.js 80 30      # escapes, NaNs, stuck balls, is every shot reachable
node tests/game.js 12        # full games; SKILL=0..1 sets how good the bot is, CAP= caps ball time
node tests/shots.js          # shot chart: what each flipper can actually reach
node tests/lifecycle.js      # extra balls, multiball, tilt, game over, stats round-trip
```

The simulator is what found the things playing could not: a slingshot geometry that swallowed the ball and fired it two hundred times a second, an outlane a unit narrower than the ball, friction that welded a resting ball to a slope, two lane rollovers that no ball ever reached — which quietly made one mission impossible to finish — and a multiball spawn point inside a bumper.

## Licence

MIT
