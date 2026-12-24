#!/usr/bin/env python3
"""Lists the desktop sessions available on the system as JSON.

Scans the XDG session directories for Wayland and X11 .desktop files, parses
their localized names and turns the Exec line into an argv list usable by
greetd. Extra roots containing wayland-sessions/ and xsessions/ can be added
with QS_GREETER_SESSIONS_DIR (colon separated) for testing without installing a
desktop environment.
"""
import configparser
import json
import os
import shlex
import shutil
import sys

WAYLAND_DIRS = [
    os.path.join(os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share")), "wayland-sessions"),
    "/usr/local/share/wayland-sessions",
    "/usr/share/wayland-sessions",
    "/etc/wayland-sessions",
    "/var/lib/flatpak/exports/share/wayland-sessions",
    os.path.expanduser("~/.local/share/flatpak/exports/share/wayland-sessions"),
]
X11_DIRS = [
    os.path.join(os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share")), "xsessions"),
    "/usr/local/share/xsessions",
    "/usr/share/xsessions",
    "/etc/xsessions",
    "/var/lib/flatpak/exports/share/xsessions",
    os.path.expanduser("~/.local/share/flatpak/exports/share/xsessions"),
]

# Field codes that may appear in Exec (see the Desktop Entry specification).
FIELD_CODES = {"%f", "%F", "%u", "%U", "%d", "%D", "%n", "%N", "%i", "%c", "%k", "%v", "%m"}


def locales():
    """Candidate locale suffixes, most specific first: fr_BE, fr, C."""
    raw = os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG") or ""
    base = raw.split(".")[0].split("@")[0]
    out = []
    if base:
        out.append(base)
        if "_" in base:
            out.append(base.split("_")[0])
    return out


def localized(entry, key, locs):
    for loc in locs:
        for suffix in (f"[{loc}]", f"[{loc.split('_')[0]}]"):
            value = entry.get(key + suffix)
            if value:
                return value.strip()
    return (entry.get(key) or "").strip()


def exec_argv(exec_line):
    """Splits an Exec line like the shell would and drops field codes."""
    try:
        parts = shlex.split(exec_line)
    except ValueError:
        parts = exec_line.split()
    return [p for p in parts if p and p not in FIELD_CODES]


def scan(extra_roots):
    locs = locales()
    sessions = {}
    extra_w = [os.path.join(r, "wayland-sessions") for r in extra_roots]
    extra_x = [os.path.join(r, "xsessions") for r in extra_roots]
    groups = [("wayland", WAYLAND_DIRS + extra_w), ("x11", X11_DIRS + extra_x)]
    for session_type, dirs in groups:
        for d in dirs:
            if not os.path.isdir(d):
                continue
            for name in sorted(os.listdir(d)):
                if not name.endswith(".desktop"):
                    continue
                path = os.path.join(d, name)
                if not os.path.isfile(path):
                    continue
                desktop_id = name[:-len(".desktop")]
                cp = configparser.ConfigParser(interpolation=None, strict=False)
                cp.optionxform = str
                try:
                    cp.read(path, encoding="utf-8")
                    entry = cp["Desktop Entry"]
                except Exception:
                    continue
                if entry.get("Hidden", "").strip().lower() == "true":
                    continue
                if entry.get("NoDisplay", "").strip().lower() == "true":
                    continue
                entry_type = entry.get("Type", "Application").strip()
                if entry_type != "Application":
                    continue
                exec_line = entry.get("Exec", "").strip()
                if not exec_line:
                    continue
                try_exec = entry.get("TryExec", "").strip()
                if try_exec:
                    found = shutil.which(try_exec)
                    if not found and not (os.path.isabs(try_exec) and os.access(try_exec, os.X_OK)):
                        continue
                argv = exec_argv(exec_line)
                if not argv:
                    continue
                if session_type == "x11":       # startx only takes a program by its full path
                    argv[0] = shutil.which(argv[0]) or argv[0]
                display_names = entry.get("DesktopNames", "").strip()
                key = (session_type, desktop_id)
                if key in sessions:
                    continue
                sessions[key] = {
                    "id": desktop_id,
                    "name": localized(entry, "Name", locs) or desktop_id,
                    "comment": localized(entry, "Comment", locs),
                    "exec": exec_line,
                    "argv": argv,
                    "desktop_names": display_names,
                    "session_type": session_type,
                    "source": path,
                }
    out = list(sessions.values())
    # Wayland sessions first, then alphabetical by name.
    out.sort(key=lambda s: (0 if s["session_type"] == "wayland" else 1, s["name"].lower()))
    return out


def main():
    extra = [d for d in os.environ.get("QS_GREETER_SESSIONS_DIR", "").split(":") if d]
    print(json.dumps(scan(extra), ensure_ascii=False))


if __name__ == "__main__":
    sys.exit(main())
