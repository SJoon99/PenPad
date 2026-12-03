package com.personal.penpad;

final class TouchPadGesture {
    private static final long MAX_TAP_MS = 250;
    private static final long DOUBLE_TAP_MS = 400;
    private static final double MOUSE_UNITS_PER_DP = 2;

    interface Sink {
        void move(int dx, int dy);
        void setLeftButton(boolean pressed);
    }

    private final Sink sink;
    private final float density;
    private final float movementSlop;
    private final double tapSlopSquared;
    private final float doubleTapDistance;
    private boolean contact;
    private boolean moving;
    private boolean tapDrifted;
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
        movementSlop = 6 * density;
        double tapSlop = 8 * density;
        tapSlopSquared = tapSlop * tapSlop;
        doubleTapDistance = 36 * density;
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
        tapDrifted = false;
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
        double offsetX = x - startX;
        double offsetY = y - startY;
        double distanceSquared = offsetX * offsetX + offsetY * offsetY;
        tapDrifted |= distanceSquared > tapSlopSquared;
        if (!moving) {
            if (distanceSquared <= movementSlop * movementSlop) {
                return;
            }
            moving = true;
            // Start at the edge of the dead zone so crossing it does not jump the cursor.
            double fraction = movementSlop / Math.sqrt(distanceSquared);
            previousX = startX + offsetX * fraction;
            previousY = startY + offsetY * fraction;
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
        if (tapDrifted || time - contactTime > MAX_TAP_MS) {
            return;
        }
        pendingTap = true;
        tapX = x;
        tapY = y;
        tapTime = time;
    }

    void cancel() {
        contact = false;
        cancelPendingTap();
        releaseButton();
    }

    void cancelPendingTap() {
        pendingTap = false;
    }

    private void releaseButton() {
        if (leftDown) {
            leftDown = false;
            sink.setLeftButton(false);
        }
    }
}
