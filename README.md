# Pomodice

A random interval timer for desktop and mobile (Flutter, Material 3, house UI guide).

Make timers out of phases, then run them once or on a loop:

- **Fixed** – always the same length, e.g. 5m.
- **Random** – rolled fresh each time the phase starts. Built from dice:
  `1d20` minutes is 1–20 minutes, all equally likely; `2d20 + 1d5` adds
  several dice, so middle values become more likely (a bell curve). Each
  row can also be a custom range such as 15–30. A chart in the editor
  shows how likely each total is.
- **Multiply** – the previous phase's length × a set number (`× 1.5`) or a
  rolled one (`× 1d12`).

Each phase (or a whole group) can block apps while it runs: on Android
they are closed when opened, on Linux (GNOME) their windows are minimized.

Home lists your timers: tap to start, long-press or ⋮ to edit, duplicate or
delete, drag the handle to rearrange. All data is stored only on the device
(shared preferences).

## Install on Linux

```bash
curl -fsSL https://github.com/puzzle4286-svg/Pomodice/releases/latest/download/install.sh | bash
```

Installs for your user only (no sudo) into `~/.local/share/pomodice`, with
an apps-menu entry and icon. When a new release is out, Pomodice offers
**Update** at start; running the command again does the same. Remove with
`bash ~/.local/share/pomodice/install.sh --uninstall` (timers stay).

**Releasing:** publish the GitHub release as usual (`gh release create …`
with the APKs); `.github/workflows/linux-release.yml` then builds and
attaches the Linux files. Build them locally with `tool/package_linux.sh`.

**Testing on the desktop:** `tool/install_linux_dev.sh` installs the current
code as "Pomodice Dev" next to the real app, with its own data.

## Run

```bash
flutter run -d linux     # or android / ios / windows / macos
flutter test
```

Linux builds need the GStreamer headers for the chime (audioplayers):

```bash
sudo apt install libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev
```

## Layout

| Path | What |
|---|---|
| `lib/models/preset.dart` | Preset, phases, dice expressions, JSON |
| `lib/models/dice.dart` | Distributions for the chart, length ranges |
| `lib/engine/timer_run.dart` | Running state, timestamp based, testable |
| `lib/data/preset_store.dart` | Saved presets |
| `lib/ui/` | Home, editor, phase sheet, dice editor, timer, settings |
| `lib/app/theme/house_theme.dart` | Copied from the UI guide |

## License

GPL-3.0-or-later. Free to use, study, change and share, and it stays free. See [LICENSE](LICENSE).
