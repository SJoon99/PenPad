package com.personal.penpad;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.InputDevice;
import android.view.MotionEvent;
import android.view.View;

final class PenPadView extends View {
    private static final int NO_POINTER = -1;

    private final PenConnection connection;
    private final double monitorAspect;
    private final float padInset;
    private final RectF activeArea = new RectF();
    private final Paint areaFill = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint areaBorder = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int contactPointer = NO_POINTER;
    private boolean inRange;
    private int lastX;
    private int lastY;

    PenPadView(Context context, PenConnection connection, int monitorWidth, int monitorHeight) {
        super(context);
        this.connection = connection;
        this.monitorAspect = (double) monitorWidth / monitorHeight;
        float density = getResources().getDisplayMetrics().density;
        padInset = 10 * density;
        setBackgroundColor(0xff0d121a);
        areaFill.setColor(0xff161e2b);
        areaBorder.setColor(0xff3c4b60);
        areaBorder.setStyle(Paint.Style.STROKE);
        areaBorder.setStrokeWidth(density);
        setContentDescription("S펜 입력판");
    }

    @Override
    protected void onSizeChanged(int width, int height, int oldWidth, int oldHeight) {
        super.onSizeChanged(width, height, oldWidth, oldHeight);
        releasePen();
        float availableWidth = Math.max(0, width - 2 * padInset);
        float availableHeight = Math.max(0, height - 2 * padInset);
        float activeWidth = (float) Math.min(availableWidth, availableHeight * monitorAspect);
        float activeHeight = (float) (activeWidth / monitorAspect);
        activeArea.set((width - activeWidth) / 2, (height - activeHeight) / 2,
                (width + activeWidth) / 2, (height + activeHeight) / 2);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        canvas.drawRect(activeArea, areaFill);
        canvas.drawRect(activeArea, areaBorder);
    }

    @Override
    public boolean onHoverEvent(MotionEvent event) {
        int index = event.getActionIndex();
        if (!isPen(event, index)) {
            return false;
        }
        if (contactPointer == NO_POINTER) {
            int action = event.getActionMasked();
            if (action == MotionEvent.ACTION_HOVER_EXIT || !inside(event, index)) {
                releasePen();
            } else if (action == MotionEvent.ACTION_HOVER_ENTER || action == MotionEvent.ACTION_HOVER_MOVE) {
                sendPosition(PenConnection.HOVER, event, index, 0);
            }
        }
        return true;
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        int index = event.getActionIndex();
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
            case MotionEvent.ACTION_POINTER_DOWN:
                if (contactPointer == NO_POINTER && isPen(event, index) && inside(event, index)) {
                    contactPointer = event.getPointerId(index);
                    sendPosition(PenConnection.DOWN, event, index, normalizedPressure(event, index));
                }
                break;
            case MotionEvent.ACTION_MOVE:
                int penIndex = event.findPointerIndex(contactPointer);
                if (penIndex >= 0) {
                    sendPosition(PenConnection.DRAG, event, penIndex, normalizedPressure(event, penIndex));
                }
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_POINTER_UP:
                if (event.getPointerId(index) == contactPointer) {
                    contactPointer = NO_POINTER;
                    sendPosition(PenConnection.UP, event, index, 0);
                    if (!inside(event, index)) {
                        releasePen();
                    }
                }
                break;
            case MotionEvent.ACTION_CANCEL:
                releasePen();
                break;
            default:
                break;
        }
        // Consume the gesture stream so a pen can enter an existing touch with palm contact.
        return true;
    }

    void releasePen() {
        if (inRange) {
            connection.send(PenConnection.LEAVE, lastX, lastY, 0);
        }
        inRange = false;
        contactPointer = NO_POINTER;
    }

    private boolean inside(MotionEvent event, int index) {
        return activeArea.contains(event.getX(index), event.getY(index));
    }

    private void sendPosition(int kind, MotionEvent event, int index, int pressure) {
        if (activeArea.isEmpty()) {
            releasePen();
            return;
        }
        lastX = normalize((event.getX(index) - activeArea.left) / activeArea.width(), 65535);
        lastY = normalize((event.getY(index) - activeArea.top) / activeArea.height(), 65535);
        inRange = true;
        connection.send(kind, lastX, lastY, pressure);
    }

    private static boolean isPen(MotionEvent event, int index) {
        int tool = event.getToolType(index);
        return tool == MotionEvent.TOOL_TYPE_STYLUS || tool == MotionEvent.TOOL_TYPE_ERASER;
    }

    private static int normalizedPressure(MotionEvent event, int index) {
        float pressure = event.getPressure(index);
        InputDevice device = event.getDevice();
        if (device != null) {
            InputDevice.MotionRange range = device.getMotionRange(MotionEvent.AXIS_PRESSURE, event.getSource());
            if (range == null) {
                range = device.getMotionRange(MotionEvent.AXIS_PRESSURE);
            }
            if (range != null && range.getRange() > 0) {
                pressure = (pressure - range.getMin()) / range.getRange();
            }
        }
        return normalize(pressure, 1024);
    }

    private static int normalize(float value, int maximum) {
        return Math.round(Math.max(0, Math.min(1, value)) * maximum);
    }
}
