import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// CPU | RAM | disk | network throughput, in the Omarchy bar.
//
// WHY IT READS /proc DIRECTLY
//   The obvious implementation shells out to `top`, `free`, `df` and friends on
//   a timer. That is four forks every couple of seconds, forever, for four
//   numbers the kernel is already publishing as plain text. This was written
//   for a laptop with 8 GB of soldered RAM whose whole job is to be a
//   lightweight interface, so everything except disk usage is a FileView read
//   with no subprocess at all. Only the disk needs `df`, because statvfs is not
//   reachable from QML -- and it runs once a minute.
//
//   ⚠️ POLLING INTERVALS ARE DELIBERATELY UNEQUAL. Nothing polls faster than
//   the number it reports actually changes: network 2 s, CPU and RAM 5 s, disk
//   60 s. A single shared 1 s timer would be simpler to write and would cost
//   roughly thirty times as much for no extra information.
BarWidget {
  id: root
  moduleName: "jamie.sysmon"

  readonly property bool showCpu:  setting("showCpu", true) !== false
  readonly property bool showRam:  setting("showRam", true) !== false
  readonly property bool showDisk: setting("showDisk", true) !== false
  readonly property bool showNet:  setting("showNet", true) !== false
  readonly property bool ramAsBytes: setting("ramAsBytes", true) !== false
  readonly property string diskPath: String(setting("diskPath", "/"))
  readonly property int warnPercent:   Number(setting("warnPercent", 75))
  readonly property int urgentPercent: Number(setting("urgentPercent", 90))

  property int cpuPct: -1
  property int ramPct: -1
  property string ramText: ""
  property int diskPct: -1
  property real rxRate: 0
  property real txRate: 0

  property var _cpuPrev: null
  property var _netPrev: null
  property real _netPrevAt: 0

  readonly property color fg: bar ? bar.barForeground : Color.bar.text

  // Themed severity. There is no "warning" colour in the Omarchy palette, so
  // amber is mixed from the foreground and the theme's own urgent colour --
  // that stays inside the theme instead of hardcoding a yellow that clashes.
  function tone(pct) {
    if (pct < 0) return root.fg
    if (pct >= root.urgentPercent) return Color.urgent
    if (pct >= root.warnPercent) return Qt.rgba(
      (root.fg.r + Color.urgent.r) / 2,
      (root.fg.g + Color.urgent.g) / 2,
      (root.fg.b + Color.urgent.b) / 2, 1)
    return root.fg
  }

  implicitWidth: vertical ? barSize : row.implicitWidth
  implicitHeight: vertical ? row.implicitHeight : barSize

  // ---- sources --------------------------------------------------------------
  FileView {
    id: statFile
    path: "/proc/stat"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var now = Model.parseCpuTotals(text())
      var pct = Model.cpuPercent(now, root._cpuPrev)
      if (pct >= 0) root.cpuPct = pct
      root._cpuPrev = now
    }
  }

  FileView {
    id: memFile
    path: "/proc/meminfo"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var m = Model.parseMem(text())
      if (!m) return
      root.ramPct = m.pct
      // Gigabytes, not a percentage, by default: on an 8 GB machine "5.9G"
      // tells you whether the next thing you open will fit. "74%" does not.
      root.ramText = root.ramAsBytes ? Model.gib(m.usedKb) : m.pct + "%"
    }
  }

  FileView {
    id: netFile
    path: "/proc/net/dev"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var now = Model.parseNetTotals(text())
      var t = Date.now()
      var r = Model.netRates(now, root._netPrev, t - root._netPrevAt)
      if (r) { root.rxRate = r.rx; root.txRate = r.tx }
      root._netPrev = now
      root._netPrevAt = t
    }
  }

  Process {
    id: dfProc
    command: ["df", "-P", root.diskPath]
    stdout: StdioCollector {
      onStreamFinished: {
        var p = Model.parseDf(text)
        if (p >= 0) root.diskPct = p
      }
    }
  }

  // ---- timers ---------------------------------------------------------------
  Timer {
    interval: 2000; running: root.showNet; repeat: true; triggeredOnStart: true
    onTriggered: netFile.reload()
  }
  Timer {
    interval: 5000; running: root.showCpu || root.showRam; repeat: true; triggeredOnStart: true
    onTriggered: { if (root.showCpu) statFile.reload(); if (root.showRam) memFile.reload() }
  }
  Timer {
    interval: 60000; running: root.showDisk; repeat: true; triggeredOnStart: true
    onTriggered: dfProc.running = true
  }

  // ---- view -----------------------------------------------------------------
  component Segment: Row {
    id: seg
    property string glyph: ""
    property string value: ""
    property color valueColor: root.fg
    spacing: Style.space(4)
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined

    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: seg.glyph
      color: seg.valueColor
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      opacity: 0.75
    }
    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: seg.value
      color: seg.valueColor
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.space(12)

    Segment {
      visible: root.showRam
      // Glyphs are built from code points, never pasted: these live in Unicode
      // plane 15 (4-byte UTF-8) and a literal paste can be truncated in transit,
      // which renders as stray ASCII rather than failing loudly.
      glyph: String.fromCodePoint(0xF061A)          // nf-md-memory (the RAM glyph; nf-md-memory at
                                                    // U+F035B is a chip and reads as a
                                                    // second CPU icon at bar size)
      value: root.ramText || "--"
      valueColor: root.tone(root.ramPct)
    }
    Segment {
      visible: root.showCpu
      glyph: String.fromCodePoint(0xF0EE0)          // nf-md-cpu-64-bit
      value: root.cpuPct >= 0 ? root.cpuPct + "%" : "--"
      valueColor: root.tone(root.cpuPct)
    }
    Segment {
      visible: root.showDisk
      glyph: String.fromCodePoint(0xF02CA)          // nf-md-harddisk
      value: root.diskPct >= 0 ? root.diskPct + "%" : "--"
      valueColor: root.tone(root.diskPct)
    }
    Segment {
      visible: root.showNet
      glyph: String.fromCodePoint(0xF0045)          // nf-md-arrow-down
      value: Model.rate(root.rxRate)
    }
    Segment {
      visible: root.showNet
      glyph: String.fromCodePoint(0xF005D)          // nf-md-arrow-up
      value: Model.rate(root.txRate)
    }
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onEntered: if (root.bar) root.bar.showTooltip(root, "RAM used · CPU · disk on "
      + root.diskPath + " · network down/up  —  click for btop")
    onExited: if (root.bar) root.bar.hideTooltip(root)
    // Same thing SUPER+CTRL+T opens, so the bar and the keybinding agree.
    onClicked: if (root.bar) root.bar.run("omarchy-launch-tui btop")
  }
}
