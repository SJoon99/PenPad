package com.personal.penpad;

import java.util.function.IntConsumer;

final class FingerScroll {
    private final IntConsumer sendWheel;
    private final double unitsPerPixel;
    private final float directionSlop;
    private boolean active;
    private boolean vertical;
    private float startX;
    private float startY;
    private float previousY;
    private double pending;

    FingerScroll(float density, IntConsumer sendWheel) {
        this.sendWheel = sendWheel;
        unitsPerPixel = 120.0 / (40 * density);
        directionSlop = 8 * density;
    }

    void begin(float x, float y) {
        active = true;
        vertical = false;
        startX = x;
        startY = y;
        previousY = y;
        pending = 0;
    }

    void move(float x, float y) {
        if (!active) {
            return;
        }
        if (!vertical) {
            float horizontal = Math.abs(x - startX);
            float verticalDistance = Math.abs(y - startY);
            if (Math.max(horizontal, verticalDistance) < directionSlop) {
                return;
            }
            if (horizontal > verticalDistance) {
                cancel();
                return;
            }
            vertical = true;
            previousY = startY + Math.copySign(directionSlop, y - startY);
        }

        pending += (y - previousY) * unitsPerPixel;
        previousY = y;
        int units = (int) pending;
        pending -= units;
        while (units != 0) {
            int delta = Math.max(Short.MIN_VALUE, Math.min(Short.MAX_VALUE, units));
            sendWheel.accept(delta);
            units -= delta;
        }
    }

    void cancel() {
        active = false;
    }
}
