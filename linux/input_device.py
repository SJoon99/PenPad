from evdev import AbsInfo, UInput, ecodes
from evdev.uinput import UInputError


WIRE_POSITION_MAX = 65535
PRESSURE_MAX = 1024
# libinput uses a 5% pressure threshold rather than BTN_TOUCH on pressure-capable tablets.
CONTACT_PRESSURE_MIN = PRESSURE_MAX // 20 + 1
WHEEL_DETENT = 120
HOVER, DOWN, DRAG, UP, LEAVE = range(1, 6)


class InputDevices:
    """Send PenPad input through a relative mouse and an absolute pen tablet."""

    def __init__(self, width, height):
        if width <= 0 or height <= 0:
            raise ValueError("Display dimensions must be positive")

        mouse_events = {
            ecodes.EV_KEY: [ecodes.BTN_LEFT],
            ecodes.EV_REL: [ecodes.REL_X, ecodes.REL_Y, ecodes.REL_WHEEL, ecodes.REL_WHEEL_HI_RES],
        }
        # Keep square coordinate units and a consistent tablet size across display resolutions.
        self._x_max = width * 16
        self._y_max = height * 16
        resolution = max(1, round(max(self._x_max, self._y_max) / 280))
        tablet_events = {
            ecodes.EV_KEY: [ecodes.BTN_TOOL_PEN, ecodes.BTN_TOUCH, ecodes.BTN_STYLUS],
            ecodes.EV_ABS: [
                (ecodes.ABS_X, AbsInfo(0, 0, self._x_max, 0, 0, resolution)),
                (ecodes.ABS_Y, AbsInfo(0, 0, self._y_max, 0, 0, resolution)),
                (ecodes.ABS_PRESSURE, AbsInfo(0, 0, PRESSURE_MAX, 0, 0, 0)),
            ],
        }

        try:
            self._mouse = UInput(
                mouse_events, name="PenPad Mouse", bustype=ecodes.BUS_VIRTUAL, vendor=0,
                product=1, phys="penpad/mouse", input_props=[ecodes.INPUT_PROP_POINTER],
            )
            try:
                self._tablet = UInput(
                    tablet_events, name="PenPad Tablet", bustype=ecodes.BUS_VIRTUAL, vendor=0,
                    product=2, phys="penpad/tablet", input_props=[ecodes.INPUT_PROP_POINTER],
                )
            except BaseException:
                self._mouse.close()
                raise
        except UInputError as error:
            raise OSError(str(error)) from error

        self._left_down = False
        self._wheel_remainder = 0
        self._pen_near = False
        self._pen_down = False
        self._closed = False

    def mouse_move(self, dx, dy):
        if dx or dy:
            self._mouse.write(ecodes.EV_REL, ecodes.REL_X, dx)
            self._mouse.write(ecodes.EV_REL, ecodes.REL_Y, dy)
            self._mouse.syn()

    def mouse_click(self):
        if not self._left_down:
            self.mouse_button(True)
            self.mouse_button(False)

    def mouse_button(self, down):
        if down != self._left_down:
            self._mouse.write(ecodes.EV_KEY, ecodes.BTN_LEFT, int(down))
            self._left_down = down
            self._mouse.syn()

    def mouse_scroll(self, units):
        if not units:
            return
        self._mouse.write(ecodes.EV_REL, ecodes.REL_WHEEL_HI_RES, units)
        # Both PenPad and Linux count 120 high-resolution units per wheel detent.
        total = self._wheel_remainder + units
        detents = int(total / WHEEL_DETENT)
        if detents:
            self._mouse.write(ecodes.EV_REL, ecodes.REL_WHEEL, detents)
        self._wheel_remainder = total - detents * WHEEL_DETENT
        self._mouse.syn()

    def pen(self, kind, x, y, pressure):
        if kind == LEAVE:
            self._leave_pen()
            return

        if kind in (HOVER, DOWN) and not self._pen_near:
            self._write_position(x, y)
            self._tablet.write(ecodes.EV_KEY, ecodes.BTN_TOOL_PEN, 1)
            self._pen_near = True
            self._tablet.syn()
            if kind == HOVER:
                return

        if kind in (DRAG, UP) and not self._pen_down:
            return
        if kind == DOWN and self._pen_down:
            return

        touching = kind in (DOWN, DRAG)
        self._write_contact(touching)
        self._write_position(x, y)
        reported_pressure = 0
        if touching:
            span = PRESSURE_MAX - CONTACT_PRESSURE_MIN
            reported_pressure = CONTACT_PRESSURE_MIN + (pressure * span + PRESSURE_MAX // 2) // PRESSURE_MAX
        self._tablet.write(ecodes.EV_ABS, ecodes.ABS_PRESSURE, reported_pressure)
        self._tablet.syn()

    def _write_position(self, x, y):
        px = (x * self._x_max + WIRE_POSITION_MAX // 2) // WIRE_POSITION_MAX
        py = (y * self._y_max + WIRE_POSITION_MAX // 2) // WIRE_POSITION_MAX
        self._tablet.write(ecodes.EV_ABS, ecodes.ABS_X, px)
        self._tablet.write(ecodes.EV_ABS, ecodes.ABS_Y, py)

    def _write_contact(self, down):
        if down != self._pen_down:
            self._tablet.write(ecodes.EV_KEY, ecodes.BTN_TOUCH, int(down))
            self._pen_down = down

    def _leave_pen(self):
        if self._pen_down:
            self._write_contact(False)
            self._tablet.write(ecodes.EV_ABS, ecodes.ABS_PRESSURE, 0)
            self._tablet.syn()
        if self._pen_near:
            self._tablet.write(ecodes.EV_KEY, ecodes.BTN_TOOL_PEN, 0)
            self._pen_near = False
            self._tablet.syn()

    def reset(self):
        self._wheel_remainder = 0
        try:
            self.mouse_button(False)
        finally:
            self._leave_pen()

    def close(self):
        if self._closed:
            return
        self._closed = True
        try:
            self.reset()
        finally:
            try:
                self._tablet.close()
            finally:
                self._mouse.close()
