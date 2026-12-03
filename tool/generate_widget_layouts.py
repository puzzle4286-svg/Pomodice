"""Generates the home-screen widget's layouts from shared pieces, so their
view ids stay in step with StartWidget.kt.

Three layouts, picked by size:
- small (square, about 2 x 2 cells): phase name, time, round with the
  group ("Round 2 · Focus") and smaller controls;
- narrow (tall, 2 columns): group, phase name, time, round, phase
  counter, and the controls at the bottom;
- wide (tall, 3 columns or more): the same with "Up next" on the right
  and the controls along the bottom.
Not started, both show the timer's name and Start.

The background and the progress ring along the edge are one image drawn
at run time (StartWidget.kt), so the ring can fill up like the app's.

Run after changing them:  python3 tool/generate_widget_layouts.py
"""

from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "android/app/src/main/res/layout"
NS = 'xmlns:android="http://schemas.android.com/apk/res/android"'
# Preview colours only; the real ones come from the app's theme.
TEXT, MUTED, PRIMARY = "#FFE6E1E1", "#FFB3ABAB", "#FF26A69A"


def ind(s, n):
    return "\n".join((" " * n + l) if l.strip() else l for l in s.splitlines())


def attrs(pairs):
    return ind("\n".join(f'android:{k}="{v}"' for k, v in pairs if v is not None), 4)


def text(id, size, color=TEXT, bold=False, lines=1, gravity=None, width="match_parent",
         text_res=None, vis=None, extra=()):
    return "<TextView\n" + attrs([
        ("id", f"@+id/{id}"), ("layout_width", width), ("layout_height", "wrap_content"),
        ("ellipsize", "end"), ("maxLines", lines), ("textColor", color), ("textSize", f"{size}sp"),
        ("textStyle", "bold" if bold else None), ("gravity", gravity), ("text", text_res),
        ("visibility", vis), *extra,
    ]) + " />"


def clock(height):
    """The time left. Plain text the app rewrites for every widget at the
    same moment (StartWidget.kt), so they all tick and blink together. It
    shrinks to fit, so long times fit narrow widgets."""
    return "<TextView\n" + attrs([
        ("id", "@+id/widget_clock"), ("layout_width", "match_parent"), ("layout_height", f"{height}dp"),
        ("autoSizeTextType", "uniform"), ("autoSizeMinTextSize", "14sp"),
        ("autoSizeMaxTextSize", f"{height - 4}sp"), ("fontFamily", "sans-serif-medium"),
        ("fontFeatureSettings", "tnum"), ("gravity", "start|center_vertical"),
        ("maxLines", "1"), ("textColor", PRIMARY), ("text", "00:29"),
    ]) + " />"


def button(id, dp):
    return f'''<ImageView
    android:id="@+id/{id}"
    android:layout_width="{dp}dp"
    android:layout_height="{dp}dp"
    android:scaleType="fitCenter" />'''


def controls(gravity, small=False):
    side, main = (30, 36) if small else (34, 42)
    return f'''<LinearLayout
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:gravity="{gravity}|center_vertical"
    android:orientation="horizontal">
{ind(button("widget_stop", side), 4)}
{ind(button("widget_pause", main), 4)}
{ind(button("widget_skip", side), 4)}
</LinearLayout>'''


def pill(gravity=None):
    g = f'\n    android:layout_gravity="{gravity}"' if gravity else ""
    return f'''<FrameLayout
    android:id="@+id/widget_start"
    android:layout_width="104dp"
    android:layout_height="48dp"{g}>
    <ImageView
        android:id="@+id/widget_start_bg"
        android:layout_width="match_parent"
        android:layout_height="match_parent"
        android:importantForAccessibility="no"
        android:padding="4dp"
        android:scaleType="fitXY"
        android:src="@drawable/widget_pill" />
{ind(text("widget_start_text", 15, "#FF000000", gravity="center", width="wrap_content", text_res="@string/start_widget_start", extra=[("layout_gravity", "center")]), 4)}
</FrameLayout>'''


def spacer():
    # Widgets may only use certain classes; a plain View is not one.
    return '''<FrameLayout
    android:layout_width="match_parent"
    android:layout_height="0dp"
    android:layout_weight="1" />'''


def column(id, body, width="match_parent", weight=None, gravity=None, vis=None, margin_start=None, fill="width"):
    """A vertical stack. With [weight], it takes the spare [fill] ("width"
    in a row, "height" in a column)."""
    return "<LinearLayout\n" + attrs([
        ("id", f"@+id/{id}" if id else None), ("layout_width", "0dp" if weight and fill == "width" else width),
        ("layout_height", "0dp" if weight and fill == "height" else "match_parent"), ("layout_weight", weight), ("layout_marginStart", margin_start),
        ("gravity", gravity), ("orientation", "vertical"), ("visibility", vis),
    ]) + ">\n" + ind("\n".join(body), 4) + "\n</LinearLayout>"


def row(id, body, vis=None):
    return "<LinearLayout\n" + attrs([
        ("id", f"@+id/{id}"), ("layout_width", "match_parent"), ("layout_height", "match_parent"),
        ("orientation", "horizontal"), ("visibility", vis),
    ]) + ">\n" + ind("\n".join(body), 4) + "\n</LinearLayout>"


def group_line():
    """The current group's name, above the phase as in the app."""
    return text("widget_group", 13, MUTED, vis="gone")


def round_line(size=14):
    """The round counter: the most useful number after the time."""
    return text("widget_round", size, TEXT, vis="gone")


def info(wide):
    """Group, phase name, time, round and phase counter, each on its own
    line like the app's timer. What was rolled is left to the app."""
    return [
        group_line(),
        text("widget_phase", 18 if wide else 16, TEXT, text_res="@string/start_widget_preview_name"),
        clock(48 if wide else 40),
        round_line(),
        text("widget_count", 13, MUTED),
    ]


def root(comment, running, idle):
    return f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Generated by tool/generate_widget_layouts.py; do not edit by hand.
     {comment} -->
<FrameLayout {NS}
    android:id="@+id/widget_root"
    android:layout_width="match_parent"
    android:layout_height="match_parent">
    <!-- Background and progress ring, drawn at run time. -->
    <ImageView
        android:id="@+id/widget_bg"
        android:layout_width="match_parent"
        android:layout_height="match_parent"
        android:importantForAccessibility="no"
        android:scaleType="fitXY"
        android:src="@drawable/widget_fill" />
    <FrameLayout
        android:layout_width="match_parent"
        android:layout_height="match_parent"
        android:padding="16dp">
{ind(running, 8)}
{ind(idle, 8)}
    </FrameLayout>
</FrameLayout>
'''


brand = text("widget_brand", 12, MUTED, gravity="end", text_res="@string/start_widget_brand")
name_args = dict(text_res="@string/start_widget_preview_name", extra=[("breakStrategy", "balanced")])

def idle_start(size):
    """Not started: the brand, the timer's name left-aligned and Start."""
    return column("widget_idle", [
        brand,
        column(None, [text("widget_name", size, PRIMARY, True, 3, **name_args)],
               weight="1", gravity="center_vertical", fill="height"),
        pill(),
    ])


small = root(
    "Small (about 2 x 2 cells, square): phase, time, round with the group, and controls; or the name and Start.",
    column("widget_running", [
        text("widget_phase", 16, TEXT, text_res="@string/start_widget_preview_name"),
        clock(32),
        round_line(13),
        spacer(),
        controls("start", small=True),
    ], vis="gone"),
    column("widget_idle", [
        spacer(),
        text("widget_name", 18, PRIMARY, True, 2, **name_args),
        pill(),
    ]),
)

narrow = root(
    "Narrow and tall (2 columns): group, phase, time, round, phase counter, controls; or the name and Start.",
    column("widget_running", [*info(False), spacer(), controls("start")], vis="gone"),
    idle_start(20),
)

next_column = column(None, [
    text("widget_next_title", 13, MUTED, text_res="@string/start_widget_next"),
    *(text(f"widget_next{i}", 15, TEXT, extra=[("layout_marginTop", "4dp")]) for i in (1, 2, 3)),
], weight="1", margin_start="12dp")

wide = root(
    "Wide and tall (3 columns or more): group, phase, time, round and phase counter; up next on the right; the controls along the bottom, right-aligned so they always fit. Or the name and Start.",
    column("widget_running", [
        "<LinearLayout\n" + attrs([("layout_width", "match_parent"), ("layout_height", "0dp"), ("layout_weight", "1"), ("orientation", "horizontal")])
        + ">\n" + ind(column(None, info(True), weight="1") + "\n" + next_column, 4) + "\n</LinearLayout>",
        controls("end"),
    ], vis="gone"),
    column("widget_idle", [
        brand,
        column(None, [text("widget_name", 24, PRIMARY, True, 3, "center", **name_args)],
               weight="1", gravity="center", fill="height"),
        pill("center_horizontal"),
    ]),
)

for old in OUT.glob("start_widget_*.xml"):
    old.unlink()
(OUT / "start_widget_small.xml").write_text(small)
(OUT / "start_widget_narrow.xml").write_text(narrow)
(OUT / "start_widget_wide.xml").write_text(wide)
