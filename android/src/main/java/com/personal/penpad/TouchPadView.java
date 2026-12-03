package com.personal.penpad;

import android.content.Context;
import android.view.MotionEvent;
import android.view.View;

final class TouchPadView extends View {
    private static final int NO_POINTER = -1;

    private final TouchPadGesture gesture;
    private final FingerScroll scroll;
    private final float palmWidth;
    private int contactPointer = NO_POINTER;
    private int fingerPointer = NO_POINTER;

    TouchPadView(Context context, PenConnection connection) {
        super(context);
        float density = getResources().getDisplayMetrics().density;
        palmWidth = 48 * density;
        scroll = new FingerScroll(density, delta -> connection.send(PenConnection.WHEEL, 0, delta, 0));
        gesture = new TouchPadGesture(density, new TouchPadGesture.Sink() {
            @Override
            public void move(int dx, int dy) {
                connection.send(PenConnection.RELATIVE_MOVE, dx, dy, 0);
            }

            @Override
            public void click() {
                connection.send(PenConnection.LEFT_CLICK, 0, 0, 0);
            }
        });
        setBackgroundColor(0xff161e2b);
        setContentDescription("S펜 터치패드");
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        int index = event.getActionIndex();
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
            case MotionEvent.ACTION_POINTER_DOWN:
                beginPointer(event, index);
                break;
            case MotionEvent.ACTION_MOVE:
                movePointers(event);
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_POINTER_UP:
                endPointer(event, index);
                break;
            case MotionEvent.ACTION_CANCEL:
                releaseGesture();
                break;
            default:
                break;
        }
        return true;
    }

    private void beginPointer(MotionEvent event, int index) {
        stopFingerScroll();
        if (contactPointer != NO_POINTER) {
            return;
        }
        int tool = event.getToolType(index);
        if (tool == MotionEvent.TOOL_TYPE_STYLUS || tool == MotionEvent.TOOL_TYPE_ERASER) {
            contactPointer = event.getPointerId(index);
            gesture.begin(event.getX(index), event.getY(index), event.getEventTime());
        } else if (isSingleFinger(event)) {
            gesture.cancel();
            fingerPointer = event.getPointerId(index);
            scroll.begin(event.getX(index), event.getY(index));
        }
    }

    private void movePointers(MotionEvent event) {
        if (contactPointer != NO_POINTER) {
            int penIndex = event.findPointerIndex(contactPointer);
            if (penIndex < 0) {
                releaseGesture();
                return;
            }
            for (int sample = 0; sample < event.getHistorySize(); sample++) {
                gesture.move(event.getHistoricalX(penIndex, sample), event.getHistoricalY(penIndex, sample));
            }
            gesture.move(event.getX(penIndex), event.getY(penIndex));
        } else if (fingerPointer != NO_POINTER) {
            if (!isSingleFinger(event) || event.getPointerId(0) != fingerPointer) {
                stopFingerScroll();
                return;
            }
            for (int sample = 0; sample < event.getHistorySize(); sample++) {
                if (event.getHistoricalTouchMajor(0, sample) >= palmWidth) {
                    stopFingerScroll();
                    return;
                }
            }
            for (int sample = 0; sample < event.getHistorySize(); sample++) {
                scroll.move(event.getHistoricalX(0, sample), event.getHistoricalY(0, sample));
            }
            scroll.move(event.getX(0), event.getY(0));
        }
    }

    private void endPointer(MotionEvent event, int index) {
        int pointer = event.getPointerId(index);
        if (pointer == contactPointer) {
            if (isCancelled(event)) {
                releaseGesture();
            } else {
                contactPointer = NO_POINTER;
                gesture.end(event.getX(index), event.getY(index), event.getEventTime());
            }
        } else if (pointer == fingerPointer) {
            if (isSingleFinger(event)) {
                scroll.move(event.getX(index), event.getY(index));
            }
            stopFingerScroll();
        }
    }

    private boolean isSingleFinger(MotionEvent event) {
        return event.getPointerCount() == 1 && event.getToolType(0) == MotionEvent.TOOL_TYPE_FINGER
                && event.getTouchMajor(0) < palmWidth && !isCancelled(event);
    }

    private static boolean isCancelled(MotionEvent event) {
        return (event.getFlags() & MotionEvent.FLAG_CANCELED) != 0;
    }

    private void stopFingerScroll() {
        fingerPointer = NO_POINTER;
        scroll.cancel();
    }

    @Override
    protected void onSizeChanged(int width, int height, int oldWidth, int oldHeight) {
        super.onSizeChanged(width, height, oldWidth, oldHeight);
        releaseGesture();
    }

    @Override
    public void onWindowFocusChanged(boolean hasWindowFocus) {
        super.onWindowFocusChanged(hasWindowFocus);
        if (!hasWindowFocus) {
            releaseGesture();
        }
    }

    @Override
    protected void onDetachedFromWindow() {
        releaseGesture();
        super.onDetachedFromWindow();
    }

    void releaseGesture() {
        contactPointer = NO_POINTER;
        gesture.cancel();
        stopFingerScroll();
    }
}
