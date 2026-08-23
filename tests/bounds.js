// Bounds on everything that enters the plugin from outside it: the stats file
// and the summon payload. Two surfaces read the stats file -- a bar widget and
// a keepLoaded overlay -- and both live for the whole session, so an oversized
// or garbled file must be refused before it is retained, not after. These
// tests run the real read command against a real oversized file rather than
// trusting the cap in the source.
const fs = require("fs")
const os = require("os")
const path = require("path")
const { execFileSync } = require("child_process")
const { load } = require("./harness")
const Safe = load("Safe.js")
const Game = load("Game.js")

let pass = 0, fail = 0
function check(name, cond, detail) {
  if (cond) { pass++; console.log(`  ✓ ${name}`) }
  else { fail++; console.log(`  ✗ ${name}${detail ? "  — " + detail : ""}`) }
}

const CAP = Safe.LIMITS.document

console.log("文档上限")
{
  check("恰好等于上限的文档保留", Safe.capDocument("x".repeat(CAP)).length === CAP)
  check("超出上限一字节整份拒绝", Safe.capDocument("x".repeat(CAP + 1)) === "")
  check("空输入不抛异常", Safe.capDocument(undefined) === "" && Safe.capDocument(null) === "")
  check("超限文档解析为默认值", Game.parseStats(Safe.capDocument("x".repeat(CAP + 1))).games === 0)
}

console.log("读取命令")
{
  const cmd = Safe.readCommand("/tmp/x.json", CAP)
  check("多取一字节以区分恰好到限与超限", cmd[2] === String(CAP + 1), cmd.join(" "))
  check("路径经 -- 传递", cmd[3] === "--" && cmd[4] === "/tmp/x.json", cmd.join(" "))
  const flagish = Safe.readCommand("--version", CAP)
  check("形似选项的路径仍当作路径", flagish[flagish.length - 1] === "--version", flagish.join(" "))
}

console.log("真实读取")
{
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "pinball-bounds-"))
  const big = path.join(dir, "stats.json")
  try {
    // 8 MiB: well past the cap, and the point is that the helper -- not the
    // shell -- is what stops reading.
    fs.writeFileSync(big, Buffer.alloc(8 * 1024 * 1024, 0x78))
    const cmd = Safe.readCommand(big, CAP)
    const out = execFileSync(cmd[0], cmd.slice(1), { maxBuffer: 64 * 1024 * 1024 })
    check("读取在上限后一字节停止", out.length === CAP + 1, `${out.length} 字节`)
    check("读到的内容随后被整份拒绝", Safe.capDocument(out.toString()) === "")

    const missing = Safe.readCommand(path.join(dir, "nope.json"), CAP)
    let empty = ""
    try { empty = execFileSync(missing[0], missing.slice(1), { stdio: ["ignore", "pipe", "ignore"] }).toString() }
    catch (e) { empty = e.stdout ? e.stdout.toString() : "" }
    check("缺失的档读作空", empty === "" && Game.parseStats(empty).games === 0)

    const okDoc = JSON.stringify({ best: [{ score: 12345, rank: 2, date: "2026-08-23" }], games: 4, bestRank: 2, missions: 1 })
    fs.writeFileSync(big, okDoc)
    const readOk = execFileSync(cmd[0], cmd.slice(1)).toString()
    const s = Game.parseStats(Safe.capDocument(readOk))
    check("正常大小的档照常读出", s.games === 4 && s.best[0].score === 12345, JSON.stringify(s))
  } finally {
    fs.rmSync(dir, { recursive: true, force: true })
  }
}

console.log("外部字符串")
{
  const ctrl = "a" + String.fromCharCode(1) + "b" + String.fromCharCode(127) + "c"
  check("字体名去掉控制字符", Safe.bounded(ctrl) === "abc", JSON.stringify(Safe.bounded(ctrl)))
  check("字体名限长", Safe.bounded("f".repeat(300), Safe.LIMITS.fontFamily).length === Safe.LIMITS.fontFamily)
  check("标签去掉标记分隔符", Safe.plainLabel("<b>x</b> & 5 < 6") === "bx/b 5 6",
        JSON.stringify(Safe.plainLabel("<b>x</b> & 5 < 6")))
  check("标签超长以省略号收尾", Safe.plainLabel("y".repeat(300), 10).slice(-1) === "…")
}

console.log("载荷上限")
{
  // open() 里的两步：先按 payload 上限整份拒绝，再解析。
  const huge = JSON.stringify({ balls: 3, fontFamily: "f".repeat(Safe.LIMITS.payload) })
  check("超限载荷整份拒绝", Safe.capDocument(huge, Safe.LIMITS.payload) === "", `${huge.length} 字符`)
  const ok = JSON.stringify({ balls: 5, sound: false })
  check("正常载荷通过", Safe.capDocument(ok, Safe.LIMITS.payload) === ok)
  check("载荷里的字体名限长",
        Safe.bounded(JSON.parse(JSON.stringify({ fontFamily: "g".repeat(500) })).fontFamily,
                     Safe.LIMITS.fontFamily).length === Safe.LIMITS.fontFamily)
}

console.log("存档字段")
{
  const hostile = JSON.stringify({
    best: [
      { score: "<img src=x onerror=alert(1)>", rank: "<b>9</b>", date: "<b>2026-01-01</b>" },
      { score: 1e400, rank: 1e9, date: "../../etc/passwd" },
      null,
      "not an object",
      { score: 7000, rank: 3, date: "2026-08-23" }
    ],
    games: "NaN", bestRank: -5, missions: {}
  })
  const s = Game.parseStats(hostile)
  check("非对象条目被跳过", s.best.length === 3, `${s.best.length} 条`)
  check("每个分数都是有限数", s.best.every(e => typeof e.score === "number" && isFinite(e.score)),
        JSON.stringify(s.best))
  check("军衔不越出军衔表", s.best.every(e => e.rank >= 0 && e.rank < Game.RANKS.length),
        JSON.stringify(s.best.map(e => e.rank)))
  check("军衔索引取得到名字", s.best.every(e => typeof Game.RANKS[e.rank] === "string"))
  check("日期只保留本插件写出的形状", s.best.every(e => e.date === "" || /^\d{4}-\d{2}-\d{2}$/.test(e.date)),
        JSON.stringify(s.best.map(e => e.date)))
  check("计数器回落到默认值", s.games === 0 && s.bestRank === 0 && s.missions === 0,
        `${s.games}/${s.bestRank}/${s.missions}`)
  check("最好一局排在最前", s.best[0].score === 7000, JSON.stringify(s.best[0]))

  // 手改过的乱序档：面板和 highScore() 都读 best[0]。
  const shuffled = Game.parseStats(JSON.stringify({ best: [{ score: 10 }, { score: 999 }, { score: 500 }] }))
  check("乱序档被重新排序", Game.highScore(shuffled) === 999, JSON.stringify(shuffled.best))
  check("超过 8 条被截断", Game.parseStats(JSON.stringify({
    best: Array.from({ length: 40 }, (_, i) => ({ score: i })) })).best.length === 8)
  check("摘要在敌意档下仍是纯文本", /^[\d,]+ · [A-Za-z ]+$/.test(Game.statsSummary(s)), Game.statsSummary(s))
  // 面板 hero 和吧台 tooltip 的 Text 不属于本插件，摘要再过一道 plainLabel。
  const shown = Safe.plainLabel(Game.statsSummary(s))
  check("交给外部组件的摘要不含标记分隔符", !/[<>&]/.test(shown), shown)
  check("无战绩时摘要照常", Safe.plainLabel(Game.statsSummary(Game.parseStats(""))) === "no games yet")
}

console.log(`\n${pass} 通过, ${fail} 失败`)
process.exit(fail ? 1 : 0)
