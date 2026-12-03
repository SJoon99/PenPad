package com.personal.penpad;

final class TouchPadGesture {
    private static final long MAX_TAP_MS = 200;
    private static final long DOUBLE_TAP_MS = 300;
    private static final double MOUSE_UNITS_PER_DP = 2;

    interface Sink {
        void move(int dx, int dy);
        void setLeftButton(boolean pressed);
    }

    private final Sink sink;
    private final float density;
    private final float tapSlop;
    private final float doubleTapDistance;
    private boolean contact;
    private boolean moving;
    private boolean leftDown;
    private double startX;
    private double startY;
    private double previousX;
    private double previousY;
    private double remainderX;
    private double remainderY;
    private long contactTime;
    private boolean pendingTap;
    private float tapX;
    private float tapY;
    private long tapTime;

    TouchPadGesture(float density, Sink sink) {
        this.density = density;
        this.sink = sink;
        tapSlop = 6 * density;
        doubleTapDistance = 24 * density;
    }

    void begin(float x, float y, long time) {
        if (contact) {
            cancel();
        }
        leftDown = pendingTap && time - tapTime <= DOUBLE_TAP_MS
                && Math.hypot(x - tapX, y - tapY) <= doubleTapDistance;
        pendingTap = false;
        contact = true;
        moving = false;
        startX = x;
        startY = y;
        previousX = x;
        previousY = y;
        remainderX = 0;
        remainderY = 0;
        contactTime = time;
        if (leftDown) {
            sink.setLeftButton(true);
        }
    }

    void move(float x, float y) {
        if (!contact) {
            return;
        }
        if (!moving) {
            double distance = Math.hypot(x - startX, y - startY);
            if (distance <= tapSlop) {
                return;
            }
            moving = true;
            // Start at the edge of the dead zone so crossing it does not jump the cursor.
            double fraction = tapSlop / distance;
            previousX = startX + (x - startX) * fraction;
            previousY = startY + (y - startY) * fraction;
        }

        double deltaX = (x - previousX) / density * MOUSE_UNITS_PER_DP + remainderX;
        double deltaY = (y - previousY) / density * MOUSE_UNITS_PER_DP + remainderY;
        previousX = x;
        previousY = y;
        int wholeX = (int) deltaX;
        int wholeY = (int) deltaY;
        remainderX = deltaX - wholeX;
        remainderY = deltaY - wholeY;
        while (wholeX != 0 || wholeY != 0) {
            int dx = Math.max(Short.MIN_VALUE, Math.min(Short.MAX_VALUE, wholeX));
            int dy = Math.max(Short.MIN_VALUE, Math.min(Short.MAX_VALUE, wholeY));
            sink.move(dx, dy);
            wholeX -= dx;
            wholeY -= dy;
        }
    }

    void end(float x, float y, long time) {
        if (!contact) {
            return;
        }
        move(x, y);
        contact = false;
        if (leftDown) {
            releaseButton();
            return;
        }
        if (moving || time - contactTime > MAX_TAP_MS) {
            return;
        }
        pendingTap = true;
        tapX = x;
        tapY = y;
        tapTime = time;
    }

    void cancel() {
        contact = false;
        pendingTap = false;
        releaseButton();
    }

    private void releaseButton() {
        if (leftDown) {
            leftDown = false;
            sink.setLeftButton(false);
        }
    }
}
