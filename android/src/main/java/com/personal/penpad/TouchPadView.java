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
    private int firstFinger = NO_POINTER;
    private int secondFinger = NO_POINTER;

    TouchPadView(Context context, PenConnection connection) {
        super(context);
        float density = getResources().getDisplayMetrics().density;
        palmWidth = 48 * density;
        gesture = new TouchPadGesture(density, new TouchPadGesture.Sink() {
            @Override
            public void move(int dx, int dy) {
                connection.send(PenConnection.RELATIVE_MOVE, dx, dy, 0);
            }

            @Override
            public void setLeftButton(boolean pressed) {
                connection.send(pressed ? PenConnection.LEFT_DOWN : PenConnection.LEFT_UP, 0, 0, 0);
            }
        });
        scroll = new FingerScroll(density, delta -> {
            gesture.cancelPendingTap();
            connection.send(PenConnection.WHEEL, 0, delta, 0);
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
                if (contactPointer != NO_POINTER) {
                    releaseGesture();
                } else {
                    stopFingerScroll();
                }
                break;
            default:
                break;
        }
        return true;
    }

    private void beginPointer(MotionEvent event, int index) {
        if (contactPointer != NO_POINTER) {
            return;
        }
        int tool = event.getToolType(index);
        if (tool == MotionEvent.TOOL_TYPE_STYLUS || tool == MotionEvent.TOOL_TYPE_ERASER) {
            stopFingerScroll();
            contactPointer = event.getPointerId(index);
            gesture.begin(event.getX(index), event.getY(index), event.getEventTime());
        } else {
            updateFingerScroll(event, NO_POINTER, false);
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
        } else {
            updateFingerScroll(event, NO_POINTER, true);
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
                updateFingerScroll(event, index, false);
            }
        } else if (contactPointer == NO_POINTER) {
            if (event.getPointerCount() == 1 && pointer == firstFinger) {
                updateFingerScroll(event, NO_POINTER, true);
            }
            updateFingerScroll(event, index, false);
        }
    }

    private void updateFingerScroll(MotionEvent event, int liftedIndex, boolean move) {
        int count = event.getPointerCount() - (liftedIndex == NO_POINTER ? 0 : 1);
        if (count < 1 || count > 2 || isCancelled(event)) {
            stopFingerScroll();
            return;
        }

        int first = liftedIndex == 0 ? 1 : 0;
        int second = count == 1 ? NO_POINTER : (liftedIndex == 0 || liftedIndex == 1 ? 2 : 1);
        if (!isFinger(event, first) || (second != NO_POINTER && !isFinger(event, second))) {
            stopFingerScroll();
            return;
        }

        int firstId = event.getPointerId(first);
        int secondId = second == NO_POINTER ? NO_POINTER : event.getPointerId(second);
        float x = event.getX(first);
        float y = event.getY(first);
        if (second != NO_POINTER) {
            x = (x + event.getX(second)) / 2;
            y = (y + event.getY(second)) / 2;
        }

        boolean sameFingers = (firstId == firstFinger && secondId == secondFinger)
                || (firstId == secondFinger && secondId == firstFinger);
        if (!sameFingers) {
            firstFinger = firstId;
            secondFinger = secondId;
            scroll.begin(x, y);
            return;
        }
        if (!move) {
            return;
        }

        for (int sample = 0; sample < event.getHistorySize(); sample++) {
            if (event.getHistoricalTouchMajor(first, sample) >= palmWidth
                    || (second != NO_POINTER && event.getHistoricalTouchMajor(second, sample) >= palmWidth)) {
                stopFingerScroll();
                return;
            }
        }
        for (int sample = 0; sample < event.getHistorySize(); sample++) {
            float sampleX = event.getHistoricalX(first, sample);
            float sampleY = event.getHistoricalY(first, sample);
            if (second != NO_POINTER) {
                sampleX = (sampleX + event.getHistoricalX(second, sample)) / 2;
                sampleY = (sampleY + event.getHistoricalY(second, sample)) / 2;
            }
            scroll.move(sampleX, sampleY);
        }
        scroll.move(x, y);
    }

    private boolean isFinger(MotionEvent event, int index) {
        return event.getToolType(index) == MotionEvent.TOOL_TYPE_FINGER && event.getTouchMajor(index) < palmWidth;
    }

    private static boolean isCancelled(MotionEvent event) {
        return (event.getFlags() & MotionEvent.FLAG_CANCELED) != 0;
    }

    private void stopFingerScroll() {
        firstFinger = NO_POINTER;
        secondFinger = NO_POINTER;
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
