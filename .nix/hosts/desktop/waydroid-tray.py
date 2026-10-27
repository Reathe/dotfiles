# Tray icon while a Waydroid session runs. Without arguments it watches the session's D-Bus name and runs
# itself with --icon while the name exists: DMS's tray still shows Passive items, so the icon process has to
# exit for the icon to go.
# It also opens Waydroid's full UI 460 px wide in niri. A window rule can't: Waydroid's first frame is
# full-screen whatever size niri asks for, and only later resizes are followed. Android still draws at the
# monitor's size, so the narrow window crops it.
import json
import subprocess
import sys
import threading

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("AyatanaAppIndicator3", "0.1")
from gi.repository import AyatanaAppIndicator3 as AppIndicator, Gio, GLib, Gtk


def icon():
    indicator = AppIndicator.Indicator.new(
        "waydroid-tray", "waydroid", AppIndicator.IndicatorCategory.APPLICATION_STATUS
    )
    indicator.set_title("Waydroid")
    menu = Gtk.Menu()
    for label, command in [
        ("Open Waydroid", ["waydroid", "show-full-ui"]),
        ("Stop Waydroid", ["waydroid", "session", "stop"]),
    ]:
        item = Gtk.MenuItem(label=label)
        item.connect(
            "activate", lambda _, c=command: subprocess.Popen(c, start_new_session=True)
        )
        menu.append(item)
    menu.show_all()
    indicator.set_menu(menu)
    indicator.set_status(AppIndicator.IndicatorStatus.ACTIVE)
    Gtk.main()


def narrow_new_windows():
    seen = set()
    events = subprocess.Popen(
        ["niri", "msg", "-j", "event-stream"], stdout=subprocess.PIPE, text=True
    )
    for line in events.stdout:
        window = json.loads(line).get("WindowOpenedOrChanged", {}).get("window", {})
        if window.get("app_id") == "Waydroid" and window["id"] not in seen:
            seen.add(window["id"])
            subprocess.run(
                [
                    "niri",
                    "msg",
                    "action",
                    "set-window-width",
                    "--id",
                    str(window["id"]),
                    "460",
                ]
            )


def watch():
    threading.Thread(target=narrow_new_windows, daemon=True).start()
    child = None

    def appeared(*_):
        nonlocal child
        if child is None:
            child = subprocess.Popen([sys.argv[0], "--icon"])

    def vanished(*_):
        nonlocal child
        if child is not None:
            child.terminate()
            child.wait()
            child = None

    Gio.bus_watch_name(
        Gio.BusType.SESSION,
        "id.waydro.Session",
        Gio.BusNameWatcherFlags.NONE,
        appeared,
        vanished,
    )
    GLib.MainLoop().run()


icon() if sys.argv[1:] == ["--icon"] else watch()
