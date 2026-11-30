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

- Phase-end chime only plays while the app is running in the foreground.
  On phones a backgrounded app won't chime until reopened; needs scheduled
  local notifications.
