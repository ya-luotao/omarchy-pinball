// gen-sounds.js — builds the machine's voice: a set of small retro wavs in
// sounds/, synthesized from scratch so the table sounds like the classic one
// instead of borrowing desktop notification beeps. No dependencies; run with:
//
//   node tools/gen-sounds.js
//
// Everything is 22050 Hz 16-bit mono PCM. Each sound is a few lines of
// oscillator arithmetic — short, bright, and over quickly, because a pinball
// sound that lingers muddies the next one.
const fs = require("fs")
const path = require("path")

const SR = 22050
const OUT = path.join(__dirname, "..", "sounds")

const sine = (f, t) => Math.sin(2 * Math.PI * f * t)
const square = (f, t) => (sine(f, t) >= 0 ? 1 : -1)
const saw = (f, t) => 2 * ((f * t) % 1) - 1
const noise = () => Math.random() * 2 - 1
const decay = (t, tau) => Math.exp(-t / tau)

function make(dur, fn) {
  const n = Math.round(dur * SR)
  const s = new Array(n)
  for (let i = 0; i < n; i++) s[i] = fn(i / SR, i / n)
  return s
}

// Peak-normalize so everything lands at the same loudness and never clips.
function normalize(s, peak) {
  let p = 0
  for (const v of s) p = Math.max(p, Math.abs(v))
  const k = p > 0 ? (peak || 0.8) / p : 1
  return s.map(v => v * k)
}

function wav(samples) {
  const n = samples.length
  const buf = Buffer.alloc(44 + n * 2)
  buf.write("RIFF", 0); buf.writeUInt32LE(36 + n * 2, 4); buf.write("WAVE", 8)
  buf.write("fmt ", 12); buf.writeUInt32LE(16, 16); buf.writeUInt16LE(1, 20)
  buf.writeUInt16LE(1, 22); buf.writeUInt32LE(SR, 24); buf.writeUInt32LE(SR * 2, 28)
  buf.writeUInt16LE(2, 32); buf.writeUInt16LE(16, 34)
  buf.write("data", 36); buf.writeUInt32LE(n * 2, 40)
  for (let i = 0; i < n; i++)
    buf.writeInt16LE(Math.round(Math.max(-1, Math.min(1, samples[i])) * 32767), 44 + i * 2)
  return buf
}

function save(name, samples) {
  fs.writeFileSync(path.join(OUT, name + ".wav"), wav(normalize(samples)))
  console.log("  " + name + ".wav  " + (samples.length / SR).toFixed(2) + "s")
}

// A run of notes back to back: [[freq, secs], ...], soft square with decay.
function arpeggio(notes, tau) {
  let out = []
  for (const [f, d] of notes) {
    out = out.concat(make(d, t => (0.6 * sine(f, t) + 0.25 * sine(f * 2, t)) * decay(t, tau || 0.09)))
  }
  return out
}

fs.mkdirSync(OUT, { recursive: true })

// Solenoid clack: a noise burst with a high click on top, gone in 50 ms.
save("flip", make(0.06, t => (noise() * 0.5 + sine(950, t) * 0.6) * decay(t, 0.012)))

// Pop bumper: the classic "boip" — a fast pitch drop with a hard attack. The
// base pitch climbs with the combo chain, the way the real table's chimes
// rise while you keep the rally alive.
function bumperSnd(base) {
  return make(0.14, t => {
    const f = base * (1 - 5 * t)
    return (sine(f, t) * 0.9 + square(f * 2, t) * 0.15) * decay(t, 0.045)
  })
}
save("bumper", bumperSnd(480))
save("bumper2", bumperSnd(640))
save("bumper3", bumperSnd(840))

// Slingshot: a rubbery thunk.
save("sling", make(0.1, t => (square(150, t) * 0.7 + noise() * 0.25) * decay(t, 0.03)))

// Drop target: a metallic clank, two detuned squares.
save("target", make(0.1, t => (square(320, t) + square(483, t)) * 0.45 * decay(t, 0.032)))

// Standup node: a short bright blip.
save("node", make(0.08, t => sine(700 + 1600 * t, t) * decay(t, 0.028)))

// Lane rollover: a small chime with an overtone.
save("lane", make(0.14, t => (sine(880, t) * 0.7 + sine(1320, t) * 0.3) * decay(t, 0.055)))

// Lane-lamp rotation and the bonus tally share a dry click family.
save("shift", make(0.035, t => sine(1400, t) * decay(t, 0.008)))
save("tick", make(0.03, t => sine(1900, t) * decay(t, 0.006)))

// The plunger spring: a low boing with a wobble, like a released coil.
save("launch", make(0.45, t => {
  const wob = 75 + 30 * Math.sin(2 * Math.PI * 9 * t)
  return (sine(wob, t) * 0.9 + sine(wob * 3.1, t) * 0.2) * decay(t, 0.13)
}))

// Hole eject: a rising whoop as the kicker fires.
save("eject", make(0.22, t => sine(250 + 2800 * t, t) * decay(t, 0.11)))

// Kickback: a zap across the outlane.
save("kickback", make(0.18, t => saw(180 + 3200 * t, t) * 0.6 * decay(t, 0.06)))

// Drain: the ball falls away — a long slide down with a breath of noise.
save("drain", make(0.55, t => {
  const f = 380 - 570 * t
  return (sine(f, t) * 0.8 + noise() * 0.15 * t) * decay(t, 0.22)
}))

// Mission armed: a two-note horn.
save("arm", arpeggio([[440, 0.12], [660, 0.22]], 0.1))

// Mission complete: the little victory arpeggio.
save("complete", arpeggio([[523, 0.11], [659, 0.11], [784, 0.11], [1047, 0.24]]))

// Skill shot: a fast rising run.
save("skill", arpeggio([[660, 0.09], [880, 0.09], [1320, 0.18]], 0.07))

// Tilt: the buzzer, amplitude wobble and all.
save("tilt", make(0.65, t => square(100, t) * (0.6 + 0.4 * Math.sin(2 * Math.PI * 12 * t)) * Math.min(1, decay(t, 0.4) * 3)))

// Game over: three notes down the stairs.
save("over", arpeggio([[392, 0.22], [311, 0.22], [262, 0.4]], 0.16))

console.log("sounds written to " + OUT)
