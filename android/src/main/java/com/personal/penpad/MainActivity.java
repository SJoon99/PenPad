package com.personal.penpad;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.text.InputType;
import android.util.AtomicFile;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.DataInputStream;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.security.SecureRandom;

public final class MainActivity extends Activity {
    private static final int BACKGROUND = 0xff0d121a;
    private static final int FOREGROUND = 0xfff2f5f9;
    private static final int SECONDARY = 0xffacb9ca;
    private static final int SURFACE = 0xff1c2634;
    private static final int ACCENT = 0xff9cc6ff;
    private static final int ERROR = 0xffffb4ac;
    private static final int SCAN_REQUEST = 1;
    private static final String CODE_KEY = "pairing_code";
    private static final String USB_KEY = "usb";
    private static final String PEN_MODE_KEY = "pen_mode";

    private SharedPreferences preferences;
    private String displayVersion;
    private EditText pairingInput;
    private RadioGroup connectionMode;
    private RadioButton usbChoice;
    private RadioGroup inputMode;
    private RadioButton touchpadChoice;
    private TextView explanation;
    private TextView errorText;
    private PenConnection connection;
    private View pad;
    private long attempt;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        preferences = getSharedPreferences("penpad", MODE_PRIVATE);
        displayVersion = readDisplayVersion();
        getWindow().setStatusBarColor(BACKGROUND);
        getWindow().setNavigationBarColor(BACKGROUND);
        showSettings(null);
    }

    @Override
    protected void onPause() {
        if (connection != null) {
            disconnect("앱이 백그라운드로 전환되어 연결을 끊었습니다.");
        }
        super.onPause();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus && pad != null) {
            setPadFullscreen(true);
        }
    }

    @Override
    public void onBackPressed() {
        if (connection != null) {
            disconnect(null);
        } else {
            super.onBackPressed();
        }
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request == SCAN_REQUEST && result == RESULT_OK && data != null) {
            String code = data.getStringExtra(QrScannerActivity.PAIRING_EXTRA);
            if (code != null && pairingInput != null) {
                pairingInput.setText(code);
                errorText.setVisibility(View.GONE);
            }
        }
    }

    private void showSettings(String message) {
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(BACKGROUND);
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setGravity(Gravity.CENTER_VERTICAL);
        int horizontal = dp(28);
        layout.setPadding(horizontal, dp(16), horizontal, dp(16));
        layout.setFocusableInTouchMode(true);
        scroll.addView(layout, new ScrollView.LayoutParams(-1, -2));

        LinearLayout heading = new LinearLayout(this);
        heading.setGravity(Gravity.CENTER_VERTICAL);
        TextView title = label("PenPad", 26, FOREGROUND);
        title.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        heading.addView(title);
        if (!displayVersion.isEmpty()) {
            LinearLayout.LayoutParams versionMargin = new LinearLayout.LayoutParams(-2, -2);
            versionMargin.setMarginStart(dp(10));
            heading.addView(label(displayVersion, 14, SECONDARY), versionMargin);
        }
        layout.addView(heading);

        connectionMode = new RadioGroup(this);
        connectionMode.setOrientation(LinearLayout.HORIZONTAL);
        RadioButton wifiChoice = choice("Wi-Fi");
        usbChoice = choice("USB");
        connectionMode.addView(wifiChoice);
        connectionMode.addView(usbChoice);
        connectionMode.check(preferences.getBoolean(USB_KEY, false) ? usbChoice.getId() : wifiChoice.getId());
        layout.addView(connectionMode);

        explanation = label("", 14, SECONDARY);
        layout.addView(explanation);
        updateExplanation();
        connectionMode.setOnCheckedChangeListener((group, id) -> updateExplanation());

        inputMode = new RadioGroup(this);
        inputMode.setOrientation(LinearLayout.HORIZONTAL);
        touchpadChoice = choice("터치패드");
        RadioButton penChoice = choice("펜 태블릿");
        inputMode.addView(touchpadChoice);
        inputMode.addView(penChoice);
        inputMode.check(preferences.getBoolean(PEN_MODE_KEY, false) ? penChoice.getId() : touchpadChoice.getId());
        layout.addView(inputMode);
        TextView inputExplanation = label(inputInstructions(), 14, SECONDARY);
        layout.addView(inputExplanation);
        inputMode.setOnCheckedChangeListener((group, id) -> inputExplanation.setText(inputInstructions()));

        pairingInput = new EditText(this);
        pairingInput.setSingleLine(true);
        pairingInput.setTextColor(FOREGROUND);
        pairingInput.setHintTextColor(SECONDARY);
        pairingInput.setTextSize(16);
        pairingInput.setHint("연결 코드");
        pairingInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
                | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        pairingInput.setImeOptions(EditorInfo.IME_ACTION_DONE | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
        pairingInput.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        pairingInput.setText(preferences.getString(CODE_KEY, ""));
        pairingInput.setOnEditorActionListener((view, action, event) -> {
            if (action == EditorInfo.IME_ACTION_DONE) {
                connect();
                return true;
            }
            return false;
        });
        layout.addView(pairingInput, new LinearLayout.LayoutParams(-1, dp(50)));

        LinearLayout buttons = new LinearLayout(this);
        buttons.setGravity(Gravity.END);
        addButton(buttons, "붙여넣기", false, this::pasteCode);
        addButton(buttons, "QR 스캔", false, () -> startActivityForResult(
                new Intent(this, QrScannerActivity.class), SCAN_REQUEST));
        addButton(buttons, "연결", true, this::connect);
        layout.addView(buttons, new LinearLayout.LayoutParams(-1, -2));

        errorText = label("", 14, ERROR);
        errorText.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        layout.addView(errorText);
        showError(message);
        setContentView(scroll);
        setPadFullscreen(false);
        layout.requestFocus();
    }

    private void updateExplanation() {
        if (isUsb()) {
            explanation.setText("PC에서 USB 연결 준비를 마친 뒤 수신기의 코드를 입력하세요.");
        } else {
            explanation.setText("PC와 탭을 같은 Wi-Fi에 연결하고 수신기의 코드를 입력하세요.");
        }
    }

    private String inputInstructions() {
        return isTouchpad() ? "S펜을 대고 움직이면 커서가 이동합니다. 두 번 탭하면 클릭, 두 번째 탭을 댄 채 움직이면 드래그합니다. 손가락 한두 개로 스크롤합니다."
                : "모니터 비율에 맞춘 영역에서 호버, 클릭, 드래그, 필압을 사용합니다.";
    }

    private String readDisplayVersion() {
        try {
            String version = getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
            return version == null || version.isEmpty() ? "" : "v" + version;
        } catch (PackageManager.NameNotFoundException ignored) {
            return "";
        }
    }

    private void pasteCode() {
        ClipboardManager clipboard = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        ClipData text = clipboard.getPrimaryClip();
        if (text != null && text.getItemCount() > 0) {
            pairingInput.setText(text.getItemAt(0).coerceToText(this));
            showError(null);
        } else {
            showError("클립보드에 연결 코드가 없습니다.");
        }
    }

    private void connect() {
        if (connection != null) {
            return;
        }
        String text = pairingInput.getText().toString().trim();
        PairingCode code;
        byte[] installId;
        try {
            code = PairingCode.parse(text);
            installId = loadInstallId();
        } catch (IllegalArgumentException invalidCode) {
            showError(invalidCode.getMessage());
            return;
        } catch (IOException storageError) {
            showError("탭의 등록 정보를 저장하거나 읽을 수 없습니다.");
            return;
        }
        boolean usb = isUsb();
        boolean touchpad = isTouchpad();
        if (!usb && code.address(false).isLoopbackAddress()) {
            showError("이 코드는 USB 연결용입니다. USB를 선택하거나 수신기의 Wi-Fi 주소를 설정하세요.");
            return;
        }
        preferences.edit().putString(CODE_KEY, text).putBoolean(USB_KEY, usb)
                .putBoolean(PEN_MODE_KEY, !touchpad).apply();
        InputMethodManager keyboard = (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
        keyboard.hideSoftInputFromWindow(pairingInput.getWindowToken(), 0);
        long currentAttempt = ++attempt;
        connection = new PenConnection(code, usb, installId, touchpad, new PenConnection.Listener() {
            @Override
            public void onConnected(int width, int height) {
                runOnUiThread(() -> {
                    if (attempt == currentAttempt && connection != null && !isFinishing()) {
                        showPad(usb, touchpad, width, height);
                    }
                });
            }

            @Override
            public void onDisconnected(String reason) {
                runOnUiThread(() -> {
                    if (attempt == currentAttempt && connection != null && !isFinishing()) {
                        disconnect(reason);
                    }
                });
            }
        });
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        LinearLayout loading = baseLayout();
        loading.setGravity(Gravity.CENTER);
        loading.addView(label(usb ? "USB로 연결 중" : "Wi-Fi로 연결 중", 19, FOREGROUND));
        addButton(loading, "취소", false, () -> disconnect(null));
        setContentView(loading);
        connection.start();
    }

    private void showPad(boolean usb, boolean touchpad, int width, int height) {
        LinearLayout layout = baseLayout();
        LinearLayout controls = new LinearLayout(this);
        controls.setGravity(Gravity.CENTER_VERTICAL);
        controls.setPadding(dp(12), 0, dp(12), 0);
        String status = (usb ? "USB" : "Wi-Fi") + " 연결됨  ·  "
                + (touchpad ? "터치패드" : width + " × " + height);
        if (!displayVersion.isEmpty()) {
            status += "  ·  " + displayVersion;
        }
        controls.addView(label(status, 13, SECONDARY), new LinearLayout.LayoutParams(0, -2, 1));
        addButton(controls, "연결 끊기", false, touchpad ? 0 : 8, () -> disconnect(null));
        layout.addView(controls, new LinearLayout.LayoutParams(-1, -2));
        pad = touchpad ? new TouchPadView(this, connection) : new PenPadView(this, connection, width, height);
        layout.addView(pad, new LinearLayout.LayoutParams(-1, 0, 1));
        setContentView(layout);
        setPadFullscreen(true);
    }

    private void disconnect(String message) {
        attempt++;
        if (pad instanceof PenPadView) {
            ((PenPadView) pad).releasePen();
        } else if (pad instanceof TouchPadView) {
            ((TouchPadView) pad).releaseGesture();
        }
        pad = null;
        if (connection != null) {
            connection.close();
            connection = null;
        }
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        showSettings(message);
    }

    private byte[] loadInstallId() throws IOException {
        AtomicFile file = new AtomicFile(new File(getNoBackupFilesDir(), "installation-id"));
        byte[] id = new byte[16];
        try (DataInputStream input = new DataInputStream(file.openRead())) {
            input.readFully(id);
            if (input.read() >= 0) {
                throw new IOException("Malformed installation ID");
            }
            return id;
        } catch (FileNotFoundException missing) {
            new SecureRandom().nextBytes(id);
            FileOutputStream output = file.startWrite();
            try {
                output.write(id);
                file.finishWrite(output);
            } catch (IOException error) {
                file.failWrite(output);
                throw error;
            }
            return id;
        }
    }

    private boolean isUsb() {
        return connectionMode.getCheckedRadioButtonId() == usbChoice.getId();
    }

    private boolean isTouchpad() {
        return inputMode.getCheckedRadioButtonId() == touchpadChoice.getId();
    }

    private void showError(String message) {
        errorText.setText(message);
        errorText.setVisibility(message == null ? View.GONE : View.VISIBLE);
    }

    private LinearLayout baseLayout() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setBackgroundColor(BACKGROUND);
        return layout;
    }

    private RadioButton choice(String text) {
        RadioButton button = new RadioButton(this);
        button.setId(View.generateViewId());
        button.setText(text);
        button.setTextColor(FOREGROUND);
        button.setButtonTintList(new ColorStateList(
                new int[][] {new int[] {android.R.attr.state_checked}, new int[0]},
                new int[] {ACCENT, SECONDARY}));
        return button;
    }

    private TextView label(String text, int size, int color) {
        TextView label = new TextView(this);
        label.setText(text);
        label.setTextSize(size);
        label.setTextColor(color);
        return label;
    }

    private void addButton(LinearLayout parent, String text, boolean primary, Runnable action) {
        addButton(parent, text, primary, 8, action);
    }

    private void addButton(LinearLayout parent, String text, boolean primary, int verticalMargin, Runnable action) {
        Button button = new Button(this);
        button.setText(text);
        button.setAllCaps(false);
        button.setTextColor(primary ? Color.BLACK : FOREGROUND);
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(primary ? ACCENT : SURFACE);
        shape.setCornerRadius(dp(8));
        button.setBackground(shape);
        button.setPadding(dp(14), 0, dp(14), 0);
        button.setOnClickListener(view -> action.run());
        LinearLayout.LayoutParams dimensions = new LinearLayout.LayoutParams(-2, dp(48));
        dimensions.setMargins(dp(8), dp(verticalMargin), 0, dp(verticalMargin));
        parent.addView(button, dimensions);
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    @SuppressWarnings("deprecation")
    private void setPadFullscreen(boolean immersive) {
        View decor = getWindow().getDecorView();
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController controller = decor.getWindowInsetsController();
            if (controller != null) {
                if (immersive) {
                    controller.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                    controller.hide(WindowInsets.Type.systemBars());
                } else {
                    controller.show(WindowInsets.Type.systemBars());
                }
            }
        } else {
            decor.setSystemUiVisibility(immersive
                    ? View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                            | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                    : 0);
        }
    }
}
