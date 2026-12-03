package com.personal.penpad;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.ImageFormat;
import android.hardware.Camera;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.Surface;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import com.google.zxing.BinaryBitmap;
import com.google.zxing.PlanarYUVLuminanceSource;
import com.google.zxing.ReaderException;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;
import java.io.IOException;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

@SuppressWarnings("deprecation")
public final class QrScannerActivity extends Activity implements SurfaceHolder.Callback {
    static final String PAIRING_EXTRA = "pairing_code";
    private static final int CAMERA_REQUEST = 1;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService decoder = Executors.newSingleThreadExecutor();
    private SurfaceHolder holder;
    private Camera camera;
    private boolean resumed;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        FrameLayout layout = new FrameLayout(this);
        layout.setBackgroundColor(Color.BLACK);
        SurfaceView preview = new SurfaceView(this);
        holder = preview.getHolder();
        holder.addCallback(this);
        layout.addView(preview, new FrameLayout.LayoutParams(-1, -1));

        LinearLayout controls = new LinearLayout(this);
        controls.setGravity(Gravity.CENTER_VERTICAL);
        controls.setBackgroundColor(0xdd111a26);
        int padding = Math.round(14 * getResources().getDisplayMetrics().density);
        controls.setPadding(padding, 0, padding, 0);
        TextView instruction = new TextView(this);
        instruction.setText("PC 수신기의 QR 코드를 카메라 중앙에 맞추세요.");
        instruction.setTextColor(Color.WHITE);
        instruction.setTextSize(16);
        controls.addView(instruction, new LinearLayout.LayoutParams(0, -2, 1));
        Button cancel = new Button(this);
        cancel.setAllCaps(false);
        cancel.setText("취소");
        cancel.setOnClickListener(view -> finish());
        controls.addView(cancel);
        layout.addView(controls, new FrameLayout.LayoutParams(-1, -2, Gravity.TOP));
        setContentView(layout);

        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[] {Manifest.permission.CAMERA}, CAMERA_REQUEST);
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        resumed = true;
        openPreview();
    }

    @Override
    protected void onPause() {
        resumed = false;
        stopPreview();
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        main.removeCallbacksAndMessages(null);
        decoder.shutdownNow();
        super.onDestroy();
    }

    @Override
    public void onRequestPermissionsResult(int request, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(request, permissions, results);
        if (request == CAMERA_REQUEST) {
            if (results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED) {
                openPreview();
            } else {
                exitWithMessage("카메라 권한이 없어 QR 대신 연결 코드를 붙여넣어 주세요.");
            }
        }
    }

    @Override
    public void surfaceCreated(SurfaceHolder surface) {
        openPreview();
    }

    @Override
    public void surfaceChanged(SurfaceHolder surface, int format, int width, int height) {
        openPreview();
    }

    @Override
    public void surfaceDestroyed(SurfaceHolder surface) {
        stopPreview();
    }

    private void openPreview() {
        if (!resumed || isFinishing() || camera != null || !holder.getSurface().isValid()
                || checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            return;
        }
        int index = rearCamera();
        if (index < 0) {
            exitWithMessage("사용 가능한 카메라가 없습니다. 연결 코드를 붙여넣어 주세요.");
            return;
        }
        try {
            camera = Camera.open(index);
            camera.setDisplayOrientation(previewRotation(index));
            Camera.Parameters parameters = camera.getParameters();
            if (!parameters.getSupportedPreviewFormats().contains(ImageFormat.NV21)) {
                throw new IOException("Camera preview format unsupported");
            }
            parameters.setPreviewFormat(ImageFormat.NV21);
            configurePreviewSize(parameters);
            List<String> modes = parameters.getSupportedFocusModes();
            if (modes != null && modes.contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE)) {
                parameters.setFocusMode(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE);
            }
            camera.setParameters(parameters);
            camera.setPreviewDisplay(holder);
            camera.startPreview();
            requestFrame(camera);
        } catch (IOException | RuntimeException error) {
            stopPreview();
            exitWithMessage("카메라를 열 수 없습니다. 연결 코드를 붙여넣어 주세요.");
        }
    }

    private void configurePreviewSize(Camera.Parameters parameters) {
        List<Camera.Size> supported = parameters.getSupportedPreviewSizes();
        Camera.Size best = null;
        if (supported != null) {
            for (Camera.Size size : supported) {
                int pixels = size.width * size.height;
                if (pixels <= 1280 * 960 && (best == null || pixels > best.width * best.height)) {
                    best = size;
                }
            }
        }
        if (best != null) {
            parameters.setPreviewSize(best.width, best.height);
        }
    }

    private void requestFrame(Camera source) {
        if (source != camera || !resumed || isFinishing()) {
            return;
        }
        source.setOneShotPreviewCallback((data, current) -> {
            if (current != camera || data == null || decoder.isShutdown()) {
                return;
            }
            Camera.Size size = current.getParameters().getPreviewSize();
            decoder.execute(() -> {
                String code = decode(data, size.width, size.height);
                main.postDelayed(() -> finishFrame(current, code), code == null ? 80 : 0);
            });
        });
    }

    private void finishFrame(Camera source, String code) {
        if (source != camera || !resumed || isFinishing()) {
            return;
        }
        if (code == null) {
            requestFrame(source);
        } else {
            Intent result = new Intent().putExtra(PAIRING_EXTRA, code);
            setResult(RESULT_OK, result);
            finish();
        }
    }

    private static String decode(byte[] preview, int width, int height) {
        if (preview.length < width * height) {
            return null;
        }
        int size = Math.min(width, height);
        PlanarYUVLuminanceSource luminance = new PlanarYUVLuminanceSource(preview, width, height,
                (width - size) / 2, (height - size) / 2, size, size, false);
        try {
            String code = new QRCodeReader().decode(new BinaryBitmap(new HybridBinarizer(luminance))).getText();
            PairingCode.parse(code);
            return code;
        } catch (ReaderException | IllegalArgumentException ignored) {
            return null;
        }
    }

    private static int rearCamera() {
        Camera.CameraInfo info = new Camera.CameraInfo();
        for (int index = 0; index < Camera.getNumberOfCameras(); index++) {
            Camera.getCameraInfo(index, info);
            if (info.facing == Camera.CameraInfo.CAMERA_FACING_BACK) {
                return index;
            }
        }
        return -1;
    }

    private int previewRotation(int index) {
        int displayRotation = getWindowManager().getDefaultDisplay().getRotation();
        int degrees = displayRotation == Surface.ROTATION_90 ? 90
                : displayRotation == Surface.ROTATION_180 ? 180
                : displayRotation == Surface.ROTATION_270 ? 270 : 0;
        Camera.CameraInfo info = new Camera.CameraInfo();
        Camera.getCameraInfo(index, info);
        return (info.orientation - degrees + 360) % 360;
    }

    private void stopPreview() {
        if (camera != null) {
            Camera current = camera;
            camera = null;
            current.setOneShotPreviewCallback(null);
            current.stopPreview();
            current.release();
        }
    }

    private void exitWithMessage(String message) {
        Toast.makeText(this, message, Toast.LENGTH_LONG).show();
        finish();
    }
}
