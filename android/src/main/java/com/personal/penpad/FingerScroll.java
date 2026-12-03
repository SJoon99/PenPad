package com.personal.penpad;

import java.util.function.IntConsumer;

final class FingerScroll {
    private static final int WHEEL_DELTA = 120;
    private static final int MAX_NOTCHES = Short.MAX_VALUE / WHEEL_DELTA;

    private final IntConsumer sendWheel;
    private final float step;
    private final float directionSlop;
    private boolean active;
    private boolean vertical;
    private float startX;
    private float startY;
    private float previousY;
    private double pending;

    FingerScroll(float density, IntConsumer sendWheel) {
        this.sendWheel = sendWheel;
        step = 40 * density;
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
        }

        pending += y - previousY;
        previousY = y;
        int notches = (int) (pending / step);
        pending -= notches * (double) step;
        while (notches != 0) {
            int count = Math.max(-MAX_NOTCHES, Math.min(MAX_NOTCHES, notches));
            sendWheel.accept(count * WHEEL_DELTA);
            notches -= count;
        }
    }

    void cancel() {
        active = false;
    }
}
