import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import display


class DisplayTest(unittest.TestCase):
    def test_wayland_uses_logical_size_without_querying_xwayland(self):
        info = (
            "interface: 'wl_output', version: 4, name: 17\n"
            "\tx: 0, y: 0, scale: 2,\n"
            "\twidth: 3840 px, height: 2160 px, refresh: 60.000 Hz,\n"
            "\tflags: current preferred\n"
            "interface: 'zxdg_output_manager_v1', version: 3, name: 20\n"
            "\tlogical_width: 2560, logical_height: 1440\n"
        )
        with patch.dict(os.environ, {"XDG_SESSION_TYPE": "wayland", "DISPLAY": ":0"}, clear=True):
            with patch.object(display, "_query", return_value=info) as query:
                self.assertEqual(display.detect_display(), (2560, 1440))
                query.assert_called_once_with("wayland-info")

    def test_wayland_portrait_core_output(self):
        info = (
            "interface: 'wl_output', version: 4, name: 17\n"
            "\tx: 0, y: 0, scale: 2,\n"
            "\toutput_transform: 90°,\n"
            "\twidth: 3840 px, height: 2160 px, refresh: 60.000 Hz,\n"
            "\tflags: current preferred\n"
        )
        self.assertEqual(display._wayland_size(info), (1080, 1920))
        self.assertIsNone(display._wayland_size(info + info))

    def test_x11_primary_output(self):
        info = (
            "Monitors: 2\n"
            " 0: +DP-2 1920/500x1080/281+0+0  DP-2\n"
            " 1: +*DP-1 5120/1190x1440/335+1920+0  DP-1\n"
        )
        with patch.dict(os.environ, {"XDG_SESSION_TYPE": "x11", "DISPLAY": ":0"}, clear=True):
            with patch.object(display, "_query", return_value=info) as query:
                self.assertEqual(display.detect_display(), (5120, 1440))
                query.assert_called_once_with("xrandr", "--listactivemonitors")
        self.assertIsNone(display._x11_size(info.replace("+*", "+")))


if __name__ == "__main__":
    unittest.main()
