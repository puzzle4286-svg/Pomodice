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

- **App ID** `io.github.puzzle4286svg.randoro` (same scheme as Lifestring);
  fixed forever now that it is released.
- **Debug builds** install as "Randoro Dev" (`.dev` suffix) with their own
  data, so testing never touches the released app.
- **Release signing:** own keystore at `~/.android-keys/randoro/`, read from
  `android/key.properties` (never committed). Certificate SHA-256:
  `05:6B:9D:97:C2:92:08:35:DE:60:C4:34:9C:B3:B6:69:74:AE:D8:45:57:B2:20:09:DE:60:A5:74:29:DB:6B:C3`.
  Losing this key means users must uninstall to update — back it up.
- **Releases:** split APKs per ABI plus SHA256SUMS.txt on GitHub Releases,
  installable through Obtainium.

## 2026-11-30 – v0.1.1

- **Android alerts are native:** sound via SoundPool and vibration via the
  Vibrator, both with alarm usage, over a `randoro/alerts` MethodChannel.
  Flutter's haptics were ignored with touch haptics off, and audioplayers
  lost audio focus once the app was cached.
- **Background runs:** a foreground service (specialUse) with a partial wake
  lock and a countdown notification keeps loops going with the screen off.
- **Permissions page** in Settings; tapping an allowed one opens the phone's
  settings so it can be turned off again.
