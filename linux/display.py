"""Find the desktop output size used to shape the tablet input area."""

import os
import re
import subprocess


def detect_display() -> tuple[int, int] | None:
    session = os.environ.get("XDG_SESSION_TYPE", "").lower()
    if session == "wayland" or (
        session != "x11" and (os.environ.get("WAYLAND_DISPLAY") or os.environ.get("WAYLAND_SOCKET"))
    ):
        # XWayland reports an emulated X11 layout. Use the Wayland outputs instead.
        return _wayland_size(_query("wayland-info"))
    if os.environ.get("DISPLAY"):
        return _x11_size(_query("xrandr", "--listactivemonitors"))
    return None


def _query(*command: str) -> str:
    try:
        return subprocess.run(
            command,
            check=True,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            env={**os.environ, "LC_ALL": "C"},
            timeout=2,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def _x11_size(output: str) -> tuple[int, int] | None:
    monitors = re.findall(r"^\s*\d+:\s+(\S+)\s+(\d+)/\d+x(\d+)/\d+", output, re.MULTILINE)
    primary = [monitor for monitor in monitors if monitor[0].lstrip("+").startswith("*")]
    candidates = primary or monitors
    if len(candidates) != 1:
        return None
    _, width, height = candidates[0]
    return _positive_size(int(width), int(height))


def _wayland_size(output: str) -> tuple[int, int] | None:
    # Wayland's standard output protocols do not identify a primary monitor.
    outputs = re.findall(r"^interface: 'wl_output',.*\n((?:\t[^\n]*\n?)*)", output, re.MULTILINE)
    if len(outputs) != 1:
        return None
    logical = re.search(r"logical_width: (\d+), logical_height: (\d+)", output)
    if logical:
        size = _positive_size(int(logical[1]), int(logical[2]))
        if size:
            return size

    # Compositors without xdg-output still expose the current mode and transform.
    core = outputs[0]
    current = re.search(
        r"width: (\d+) px, height: (\d+) px,[^\n]*\n\s*flags: [^\n]*\bcurrent\b", core
    )
    transform = re.search(r"output_transform: (?:flipped )?(90|270)°", core)
    scale = re.search(r"\bscale: (\d+)", core)
    if not current:
        return None
    width, height = int(current[1]), int(current[2])
    if transform:
        width, height = height, width
    divisor = int(scale[1]) if scale else 1
    if divisor < 1:
        return None
    return _positive_size(width // divisor, height // divisor)


def _positive_size(width: int, height: int) -> tuple[int, int] | None:
    if width > 0 and height > 0:
        return width, height
    return None
