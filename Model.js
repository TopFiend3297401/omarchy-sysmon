// Pure parsing for the system monitor. Kept out of the QML so the arithmetic
// can be reasoned about (and tested) without a running shell.

// ---- CPU --------------------------------------------------------------------
// /proc/stat's first line is cumulative jiffies since boot, so a single read
// tells you nothing: usage is the DELTA between two reads. Anything that
// reports a number on the first sample is reporting average-since-boot, which
// on a machine that has been up for days barely moves.
function parseCpuTotals(text) {
  var line = String(text || "").split("\n")[0]
  if (line.indexOf("cpu ") !== 0) return null
  var f = line.trim().split(/\s+/).slice(1).map(Number)
  if (f.length < 4) return null
  var idle = f[3] + (f[4] || 0)            // idle + iowait
  var total = f.reduce(function(a, b) { return a + b }, 0)
  return { idle: idle, total: total }
}

function cpuPercent(now, prev) {
  if (!now || !prev) return -1
  var dt = now.total - prev.total
  var di = now.idle - prev.idle
  if (dt <= 0) return -1
  return Math.max(0, Math.min(100, Math.round((1 - di / dt) * 100)))
}

// ---- memory -----------------------------------------------------------------
// MemAvailable, not MemFree. MemFree excludes reclaimable page cache and so
// reports a machine with a warm cache as nearly full, which is alarming and
// wrong. MemAvailable is the kernel's own estimate of what a new allocation
// could actually get.
function parseMem(text) {
  var total = 0, avail = 0
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var m = lines[i].match(/^(MemTotal|MemAvailable):\s+(\d+)/)
    if (!m) continue
    if (m[1] === "MemTotal") total = Number(m[2])
    else avail = Number(m[2])
    if (total && avail) break
  }
  if (!total) return null
  var used = total - avail
  return { usedKb: used, totalKb: total, pct: Math.round(used * 100 / total) }
}

// ---- network ----------------------------------------------------------------
// Sum every interface except loopback and the virtual ones. Counters are
// cumulative, so this is a delta too, and it must be divided by the ACTUAL
// elapsed time rather than the timer interval -- a busy or suspended shell
// fires timers late, and dividing by the nominal interval then over-reports.
function parseNetTotals(text) {
  var rx = 0, tx = 0
  var lines = String(text || "").split("\n")
  for (var i = 2; i < lines.length; i++) {
    var parts = lines[i].trim().split(/\s+/)
    if (parts.length < 10) continue
    var name = parts[0].replace(/:$/, "")
    if (name === "lo") continue
    if (/^(docker|br-|veth|virbr|podman|cni|flannel|tun|tap|wg)/.test(name)) continue
    rx += Number(parts[1]) || 0
    tx += Number(parts[9]) || 0
  }
  return { rx: rx, tx: tx }
}

function netRates(now, prev, elapsedMs) {
  if (!now || !prev || !elapsedMs || elapsedMs <= 0) return null
  var s = elapsedMs / 1000
  // Counters wrap or reset when an interface disappears; a negative delta is
  // not a rate, it is a discontinuity. Report zero rather than a wild number.
  var drx = now.rx - prev.rx, dtx = now.tx - prev.tx
  return {
    rx: drx < 0 ? 0 : drx / s,
    tx: dtx < 0 ? 0 : dtx / s
  }
}

// ---- disk -------------------------------------------------------------------
// `df -P` output, second line, "Use%" column.
function parseDf(text) {
  var lines = String(text || "").trim().split("\n")
  if (lines.length < 2) return -1
  var m = lines[lines.length - 1].match(/(\d+)%/)
  return m ? Number(m[1]) : -1
}

// ---- formatting -------------------------------------------------------------
function gib(kb) {
  var g = kb / 1048576
  return (g >= 10 ? g.toFixed(0) : g.toFixed(1)) + "G"
}

// Bar width is precious, so rates get one significant decimal at most and a
// single-letter unit.
function rate(bps) {
  if (!isFinite(bps) || bps < 0) bps = 0
  if (bps >= 1048576) return (bps / 1048576).toFixed(1) + "M"
  if (bps >= 1024) return Math.round(bps / 1024) + "K"
  return Math.round(bps) + "B"
}

if (typeof module !== "undefined") {
  module.exports = { parseCpuTotals: parseCpuTotals, cpuPercent: cpuPercent,
                     parseMem: parseMem, parseNetTotals: parseNetTotals,
                     netRates: netRates, parseDf: parseDf, gib: gib, rate: rate }
}
