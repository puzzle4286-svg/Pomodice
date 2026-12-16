// Pomodice app blocking.
//
// On Wayland only the compositor can minimize another app's window, so
// Pomodice asks GNOME Shell through this small D-Bus service. Pomodice
// sends the apps its running phase blocks; their windows are minimized at
// once and again whenever one opens, comes back or takes focus.
//
// Each Pomodice instance (a release and a dev build can both run) has its
// own list, kept only while it stays on the session bus: if Pomodice quits
// or crashes, its blocking ends with it.
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const PATH = '/io/github/puzzle4286svg/PomodiceBlocker';
// Version: what this file can do; Pomodice reads it to tell whether the
// loaded copy is current (GNOME loads a new one only at the next login).
const VERSION = 1;
const IFACE = `<node>
  <interface name="io.github.puzzle4286svg.PomodiceBlocker">
    <method name="SetBlocked"><arg type="as" direction="in" name="apps"/></method>
    <method name="Version"><arg type="u" direction="out" name="version"/></method>
  </interface>
</node>`;

const TYPES = [Meta.WindowType.NORMAL, Meta.WindowType.DIALOG, Meta.WindowType.MODAL_DIALOG];

/** "firefox_firefox.desktop" -> "firefox_firefox", lower case. */
function bare(id) {
    const s = String(id ?? '').toLowerCase();
    return s.endsWith('.desktop') ? s.slice(0, -8) : s;
}

class Service {
    constructor() {
        this._dbus = Gio.DBusExportedObject.wrapJSObject(IFACE, this);
        this._dbus.export(Gio.DBus.session, PATH);
        /** Bus name of each Pomodice -> {apps: Set, watch: id}. */
        this._clients = new Map();
        this._blocked = new Set();
        this._signals = [];
        this._pending = 0;
        this._later = 0;
        this._sweep = 0;
        const check = () => this._schedule();
        this._signals.push([global.display, global.display.connect('notify::focus-window', check)]);
        this._signals.push([global.display, global.display.connect('window-created', check)]);
        this._signals.push([global.window_manager, global.window_manager.connect('unminimize', check)]);
        this._signals.push([global.window_manager, global.window_manager.connect('map', check)]);
        const tracker = Shell.WindowTracker.get_default();
        this._signals.push([tracker, tracker.connect('tracked-windows-changed', check)]);
    }

    destroy() {
        for (const [obj, id] of this._signals)
            obj.disconnect(id);
        this._signals = [];
        for (const c of this._clients.values())
            Gio.bus_unwatch_name(c.watch);
        this._clients.clear();
        this._blocked.clear();
        this._stopSweep();
        if (this._pending)
            GLib.source_remove(this._pending);
        this._pending = 0;
        if (this._later)
            GLib.source_remove(this._later);
        this._later = 0;
        this._dbus.unexport();
    }

    Version() {
        return VERSION;
    }

    SetBlockedAsync([apps], invocation) {
        const sender = invocation.get_sender();
        const set = new Set(apps.map(bare).filter(a => a.length > 0));
        let client = this._clients.get(sender);
        if (set.size === 0) {
            if (client) {
                Gio.bus_unwatch_name(client.watch);
                this._clients.delete(sender);
            }
        } else if (client) {
            client.apps = set;
        } else {
            // Its list goes when it leaves the bus (quits or crashes).
            const watch = Gio.bus_watch_name_on_connection(
                Gio.DBus.session, sender, Gio.BusNameWatcherFlags.NONE, null,
                () => this._forget(sender));
            this._clients.set(sender, {apps: set, watch});
        }
        this._update();
        invocation.return_value(null);
    }

    _forget(sender) {
        const client = this._clients.get(sender);
        if (!client)
            return;
        Gio.bus_unwatch_name(client.watch);
        this._clients.delete(sender);
        this._update();
    }

    _update() {
        this._blocked = new Set();
        for (const c of this._clients.values()) {
            for (const a of c.apps)
                this._blocked.add(a);
        }
        if (this._blocked.size === 0) {
            this._stopSweep();
            return;
        }
        // A safety net for windows that appear without any signal above.
        if (!this._sweep) {
            this._sweep = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 1000, () => {
                this._minimizeBlocked();
                return GLib.SOURCE_CONTINUE;
            });
        }
        this._minimizeBlocked();
    }

    _stopSweep() {
        if (this._sweep)
            GLib.source_remove(this._sweep);
        this._sweep = 0;
    }

    _schedule() {
        if (this._blocked.size === 0)
            return;
        if (!this._pending) {
            this._pending = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
                this._pending = 0;
                this._minimizeBlocked();
                return GLib.SOURCE_REMOVE;
            });
        }
        // Again once a window's map or unminimize animation is over: a
        // minimize asked for while it plays doesn't stick.
        if (this._later)
            GLib.source_remove(this._later);
        this._later = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 350, () => {
            this._later = 0;
            this._minimizeBlocked();
            return GLib.SOURCE_REMOVE;
        });
    }

    _isBlocked(w) {
        const app = Shell.WindowTracker.get_default().get_window_app(w);
        const ids = [app?.get_id(), w.get_sandboxed_app_id?.(), w.get_wm_class()];
        return ids.some(id => id && this._blocked.has(bare(id)));
    }

    _minimizeBlocked() {
        if (this._blocked.size === 0)
            return;
        for (const w of global.display.list_all_windows()) {
            if (w.minimized || !TYPES.includes(w.get_window_type()))
                continue;
            if (!w.can_minimize() || !this._isBlocked(w))
                continue;
            w.minimize();
        }
    }
}

export default class PomodiceBlockerExtension extends Extension {
    enable() {
        this._service = new Service();
    }

    disable() {
        this._service?.destroy();
        this._service = null;
    }
}
