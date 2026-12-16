# Decisions

## 2026-11-30 – First version

- **Dice model.** A random phase is a sum of dice groups (`count × min–max`)
  plus a flat bonus. Standard dice are `min = 1` (shown as `2d20`); custom
  ranges cover "1–20 minutes" style input. Multiply reuses the same dice
  editor, so there is one thing to learn.
- **Multiply with nothing before it** (first phase, first round) lasts 1s
  and the editor says so. In a loop it uses the previous round's last phase.
- **No zero-length phases.** Every resolved phase is at least 1s so a
  round of zeros can't spin forever.
- **Time from timestamps.** The run stores when the phase ends; after the
  app sleeps it catches up, starting each next phase when the previous
  one ended.
- **Storage:** one JSON list in shared preferences — tiny data, works on
  every platform without a database.
- **UI guide deviations:** no bottom NavigationBar (one main screen;
  Settings is an icon in the header). The timer screen uses `displayLarge`
  for the countdown instead of `displayMedium`, as it is the whole point
  of that screen.
- **Desktop:** content is capped at 720 px wide and centred; drag handles
  are explicit so mouse reordering works; landscape timer puts the ring
  left and info/controls right.

## Known gaps

- On desktop and iOS, alerts only fire while the app is open; the
  background service is Android-only.

## 2026-11-30 – v0.1.0, first release

- **App ID** `io.github.puzzle4286svg.pomodice` (same scheme as Lifestring);
  fixed forever now that it is released.
- **Debug builds** install as "Pomodice Dev" (`.dev` suffix) with their own
  data, so testing never touches the released app.
- **Release signing:** own keystore at `~/.android-keys/randoro/`
  (kept from before the rename to Pomodice), read from
  `android/key.properties` (never committed). Certificate SHA-256:
  `05:6B:9D:97:C2:92:08:35:DE:60:C4:34:9C:B3:B6:69:74:AE:D8:45:57:B2:20:09:DE:60:A5:74:29:DB:6B:C3`.
  Losing this key means users must uninstall to update — back it up.
- **Releases:** split APKs per ABI plus SHA256SUMS.txt on GitHub Releases,
  installable through Obtainium.

## 2026-11-30 – v0.1.1

- **Android alerts are native:** sound via SoundPool and vibration via the
  Vibrator, both with alarm usage, over a `pomodice/alerts` MethodChannel.
  Flutter's haptics were ignored with touch haptics off, and audioplayers
  lost audio focus once the app was cached.
- **Background runs:** a foreground service (specialUse) with a partial wake
  lock and a countdown notification keeps loops going with the screen off.
- **Permissions page** in Settings; tapping an allowed one opens the phone's
  settings so it can be turned off again.

## 2026-11-30 – Desktop layout

- From 900 px wide (`lib/ui/layout.dart`): home shows timers as a card grid
  (min 340 px per card, drag a handle onto another card to move it); timer
  editor, phase editor and Settings split into two columns. Content caps at
  1600 px. Phones keep the single column.
- Mouse: right-click a card or phase row for Edit / Duplicate / Delete
  (swiping still works).
- Keyboard: Escape goes back (asks first if there are unsaved changes);
  timer screen Space = pause/resume, → = skip, Enter = run again; home
  Ctrl+N = new timer.
- Desktop shows vibration settings with a note that they have no effect
  there; the Phone/Permissions section is hidden.
- Linux window minimum 380 × 560.
- **window_manager** for the desktop window: minimum 380 × 560 (replaces
  the Linux-only size request), size and position remembered in
  `ui.window.*` prefs (not in backups; position is ignored on Wayland),
  Always on top (Settings → Timer, and a pin on the timer screen), and
  clicking a notification brings the window forward where the desktop
  allows it.
- Desktop notifications via flutter_local_notifications, only while the
  window isn't in front; silent, since Pomodice plays its own sound.
  One per new phase. Progress (live countdown and bar) is phone only: on
  desktop its button is greyed out and a stored Progress acts as New
  phase, so a backup from the phone still works.
- **Known Flutter bug (debug builds only):** on Linux under X11 (which we
  force, see above) the engine copies each frame through the CPU. When the
  window grows and no frame of the new size arrives within 100 ms, it
  uploads the old, smaller pixel buffer as if it were window-sized and
  reads past its end (segfault in Mesa, e.g. smallest window -> maximized).
  Debug builds are slow enough to hit this; release builds kept up in 18 of
  18 tiny -> maximized jumps. Running Dart on its own thread doesn't help;
  the software renderer avoids it but costs ~150 % CPU. Engine code:
  `fl_compositor_opengl.cc`, `fl_compositor_opengl_render`.
  `POMODICE_DEBUG_START=<n>` (debug builds) opens timer n at launch, for
  testing window behaviour.
- Small windows are laid out small, never scaled: tighter margins, a
  small add button and a slimmer header on home below 360 wide or 400
  tall; the custom-dice row stacks below 300 wide. The timer shows only
  its ring when its normal layout doesn't fit (landscape under 480 × 260,
  portrait under 300 × 420); its text and stroke grow with the ring.
  Home cards fill each row: as many columns as fit at 300 px (never more
  than there are cards); every card has the same width, so a short last
  row keeps its empty slots. Smallest window:
  a square app area (Linux: the title bar's own minimum width, about
  208 px; macOS/Windows 200 × 230 including the title bar).

## 2026-11-30 – Renamed to Pomodice

- Everything renamed from Randoro: app name, Dart package, IDs
  (`io.github.puzzle4286svg.pomodice` on Android, `com.brucewayne.pomodice`
  on Linux and macOS), channels, repo. This breaks the "fixed forever" app
  ID above: on Android Pomodice installs as a new app next to Randoro;
  move timers over with Back up / Restore.
- Linux copies `~/.local/share/com.brucewayne.randoro` data across on
  first start. Backups made by Randoro (`randoro-backup`) still restore.
- The release signing key keeps its old name and path.
- Android build: compile SDK 37, Android Gradle plugin 9.1.0, Gradle 9.3.1
  and core library desugaring, all required by flutter_local_notifications
  23 (added for desktop notifications; the APK hadn't built since).

## 2026-12-01 – Custom sounds and vibrations, app icon, timer shape
- Phases store sound and vibration by id (built-in name or `custom-…`), so
  custom ones work like built-ins. A missing id falls back to the global
  choice. Custom sound files are copied into the app's storage and included
  in backups (base64). Android's SoundPool cuts sounds off after about 5 s,
  so the UI says sounds are limited to 5 seconds. Recorded vibrations are
  capped at 5 s, pauses included.
- Sounds and vibrations can be reordered only in Settings; the phase
  pickers follow that order.
- App icon (user's design): a die showing three inside a rounded-square
  progress ring at 70 %, red ring and teal pips. It follows the Style
  setting (Flat, the default, then Neon and Grayscale), like Lifestring,
  and not the accent. There is no separate icon picker. Made by
  `tool/generate_app_icons.py`; switched through launcher activity-aliases.
  The switch waits until the user leaves the app and no timer is running,
  because it closes the app's screen.
- Timer shape: Rounded (default, matches the icon) or Circle.

## 2026-12-01 – Linux install and updates
- Linux ships as a tarball plus `install.sh` on GitHub Releases, installed
  per user into `~/.local/share/pomodice` (desktop entry, icon, link in
  `~/.local/bin`). No sudo, works on any distro with GTK 3 and GStreamer.
  Chosen over AppImage (needs FUSE and a manual menu entry), Flatpak
  (Flathub review or a self-hosted repo) and .deb (sudo, Debian only).
- Asset names carry no version, so `releases/latest/download/…` is stable.
  The tarball is checked against its `.sha256` before installing.
- Updates: an installed release build asks GitHub at start whether a newer
  release has a Linux build and shows **Update**, which reruns the
  installed `install.sh` and restarts (asks first while a timer runs).
  Builds not installed this way (no `VERSION` file) never check.
- CI attaches the Linux build when a release is published; x64 only.
- `tool/install_linux_dev.sh` installs the current code as "Pomodice Dev"
  (`com.brucewayne.pomodice.dev`, set by `POMODICE_DEV=1` at build time)
  with its own folder, menu entry and data; it never offers updates.
- Settings notes: on phones, notifications are still under development;
  on desktop, there is no sync between devices yet (use Back up/Restore).
- The Linux menu icon follows Style in installed builds: the app points
  the menu entry's `Icon=` at the chosen PNG's full path in its install
  folder. Overwriting one themed icon didn't refresh in GNOME, and icon
  names added after GNOME started showed a cog.

## 2026-12-02 – Groups and round limits

- **Groups:** a timer's list holds phases and groups (`PhaseGroup`); groups
  hold the same, to any depth. Each group runs its list 0–99 times; 0
  repeats it forever, and the group editor warns that what follows will
  never run. Totals then read "Runs forever". The editor stays one flat
  list per page (a group opens its own page); a group's arrow shows its
  contents inline, and tapping anything there edits it in place.
- **Ring text** has a fixed width (the clock at 0:00:00), so its size no
  longer changes with the phase; the pause icon hangs beside the round
  line without widening it.
- **Rounds:** the timer runs forever (Loop) or 1–99 times (`Preset.repeat`,
  0 = forever). JSON keeps writing `loop` so older versions still load it.
- **Counters** show only the innermost list: "Phase x of y" (a group
  counts as one) and "Round a of b", hidden when that list runs once.
  So a timer that is one group never shows its own round.
- A run's phase index points into `Preset.phases` (every phase, depth
  first, once), so sounds, vibrations and macros look phases up as before.
- Multiply uses the phase that ran before it, across group borders.

## 2026-12-02 – Command macros on computers

- A third macro type, **Command**, runs a shell command on Linux, macOS
  and Windows (`sh -c`, `cmd /c`), with the phase in `POMODICE_*`
  environment variables (EVENT, PHASE, NEXT, TIMER, ROUND, PHASE_NUMBER,
  SECONDS, MACRO). It fires at a phase's start or end like an automation
  app macro.
- Each device runs only its own kinds: Automation app and Curbox on
  Android, Command on computers. Others are kept (backups carry them) and
  marked "phone only" / "computer only"; the type menu offers only what
  runs here.
- The log shows Done, "Exit N: first error line", or Running when a
  command is still going after 10 s (it is left to finish, never killed).

## Timer view counts the current group (2026-12-03)

The timer shows only where you are now, the same way for one-time, multi-round and endless timers: the group's name above the phase, then "Phase x of y" and "Round a of b" for that group (or for the timer at its top level; a group inside counts as one). Endless shows "Round a"; once shows no round. Outer rounds are left out. Counting across all levels at once ("Round 1/2 · Warm-Up 2/3") was hard to read. The notification and home-screen widget add the group name the same way. The ring always lays out the same five lines at the clock's width and cuts long ones with "…", so every phase's text is the same size. Paused, the clock blinks each second on the wall clock, as on the widget. The timer's Loop switch became a Rounds counter (0 = endless) like the groups'. "Forever" is called "endless" everywhere. Empty macro lists and the macro log centre their note like the home screen's.

## Curfinity (2026-12-03)

Endless is drawn with Curfinity, the app's own symbol, traced from the user's drawing (turned so its gap is on top) into assets/curfinity.svg and a small font (assets/fonts/Curfinity.ttf: U+E000 as a centred icon, U+221E for text; tool/curfinity_*.py rebuild it). `curfinitySpan` swaps ∞ in app text. Notifications and the home-screen widget show no endless symbol.

## Cross-device backups and new defaults (2026-12-03)

- **Defaults:** a fresh install starts with Showcase Timer and Study Timer (the user's own setup), without macros, since those belong to one device.
- **Timer icon** shows Curfinity when the timer or any group inside it is endless; an endless group's chip reads "∞" (no ×).
- **Restore across devices** recreates what it can: macros of this device's kinds that the backup lacks are kept, and so are their links on the phase at the same place in a timer with the same id. Always on top stays as it is when the backup has none (phones never set it). Macros of the other device's kinds are hidden on this one (kept in data and backups).
- **Desktop sound import** lists the audio extensions itself (with capitals, plus FLAC, M4A, Opus, AIFF): the Linux portal filters by case-sensitive name and the plugin's audio list was short.

## Cleaner widgets (2026-12-03)

The home-screen widgets show what matters while running: the group's name above the phase (as in the app), the time, the round in normal text, then "Phase x of y" in grey. What was rolled is left to the app. The small widget folds the group into its round line ("Round 2 · Focus") and has smaller buttons so nothing clips. Debug builds have `WidgetPreviewActivity`, which draws the real widget views at 2 x 1, 2 x 2, 3 x 2 and 4 x 2 for checking over adb (`adb shell am start -n io.github.puzzle4286svg.pomodice.dev/com.brucewayne.pomodice.WidgetPreviewActivity`); `--ez host true` adds one real, tappable widget (after `adb shell appwidget grantbind --package io.github.puzzle4286svg.pomodice.dev`) and `--ez forget true` makes its timer missing.

Choosing a new timer for a widget whose timer was deleted left the Start button hidden and the whole widget still opening the picker: launchers reapply new views onto the old ones when the layout is unchanged, so every state now sets what the missing-timer state changes.

## App blocking (2026-12-16)

- Phases and groups each choose **blocked apps**. While a phase runs, its own apps and those of every group around it are blocked; paused still blocks, stopping or finishing ends it. In a phase's (or inner group's) picker, apps a group around it blocks show ticked and greyed out with "Blocked by <group>": they can only be changed in that group.
- Apps are stored per device kind (`platform` "android" or "linux", id, name), like macros: the other device's are kept and carried by backups, counted as "N more on your phone/computer", never shown in the picker. Restoring keeps this device's apps on a phase or group at the same place when the backup has none of this device's there.
- **Android:** an accessibility service (`BlockerService`, AppBlocker.kt) the user turns on (Settings → Permissions → App blocking, or the picker's card). A blocked app on screen (split screen too) gets Home, then `killBackgroundProcesses` a second later. The list is only in memory, so nothing stays blocked once the app's process (and timer) is gone. Chosen over polling usage stats: instant, no extra permission page. Sideloaded installs may need "Allow restricted settings" first.
- **Linux:** only GNOME Shell can minimize other apps' windows on Wayland, so Pomodice installs its own small extension (`assets/gnome-extension`, `pomodice-blocker@puzzle4286svg.github.io`, same approach as AnkiGate) from the picker and turns it on; GNOME loads it at the next login. Pomodice sends the ids (desktop file ids) over D-Bus; the extension minimizes matching windows at once, on focus, open, map and unminimize, plus a 1 s sweep. Each Pomodice connection has its own list, dropped when it leaves the bus, so a quit or crash never leaves apps blocked. Pomodice resends every 5 s while blocking. An installed older extension is rewritten at start (loads at next login). Not GNOME, macOS, Windows: the row says it isn't available. Tested in a headless GNOME 50 Shell: minimized within 50 ms of opening or unminimizing.
