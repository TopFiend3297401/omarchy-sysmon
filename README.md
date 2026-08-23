# omarchy-sysmon

**CPU, RAM, disk and network throughput in the Omarchy bar.** Omarchy 4 ships no system-stats
widget — `omarchy.monitor` is a *display/brightness* panel, despite the name.

![bar](screenshot.png)

Click any of it to open `btop` — the same thing `SUPER + CTRL + T` opens, so the bar and the
keybinding agree.

## Install

```bash
omarchy plugin add https://github.com/TopFiend3297401/omarchy-sysmon.git --enable
omarchy bar move jamie.sysmon --section right --index 0
```

## Why it reads `/proc` directly

The obvious implementation shells out to `top`, `free` and `df` on a timer — four forks every
couple of seconds, forever, for numbers the kernel already publishes as plain text. Everything
except disk usage is a `FileView` read with **no subprocess at all**. Only disk needs `df`,
because `statvfs` is not reachable from QML, and it runs once a minute.

⚠️ **The polling intervals are deliberately unequal: network 2 s, CPU and RAM 5 s, disk 60 s.**
Nothing polls faster than the number it reports actually changes. One shared 1-second timer would
be simpler and cost roughly thirty times as much for no extra information.

## Details that matter

- **RAM is shown in gigabytes, not a percentage,** by default. On an 8 GB machine "5.9G" tells you
  whether the next thing you open will fit; "74%" does not. Set `ramAsBytes: false` for a percent.
- **RAM uses `MemAvailable`, not `MemFree`.** `MemFree` excludes reclaimable page cache, so it
  reports a machine with a warm cache as nearly full — alarming and wrong.
- **CPU and network are deltas.** `/proc/stat` and `/proc/net/dev` are cumulative since boot, so a
  single read tells you nothing. Anything reporting a number on its *first* sample is showing you
  average-since-boot, which on a long-uptime machine barely moves.
- **Network rates divide by measured elapsed time, not the timer interval.** A busy or
  just-resumed shell fires timers late, and dividing by the nominal interval over-reports.
- Negative deltas (counter reset, interface removed) report **zero**, not a wild spike.
- Thresholds colour the value amber then red, mixed from your theme's own `urgent` colour rather
  than a hardcoded yellow that would clash.

## Settings

`showCpu`, `showRam`, `showDisk`, `showNet`, `ramAsBytes`, `diskPath`, `warnPercent`,
`urgentPercent` — set inline on the bar entry in `~/.config/omarchy/shell.json`, or via
`omarchy bar set jamie.sysmon <key> <value>`.

## Related

- [omarchy-spaces](https://github.com/TopFiend3297401/omarchy-spaces) — Mission Control on a three-finger swipe
- [galaxybook2-omarchy](https://github.com/TopFiend3297401/galaxybook2-omarchy) — Galaxy Book2 Pro Fn keys and AMOLED brightness

## Licence

MIT — see [LICENSE](LICENSE).
