package com.personal.penpad;

import java.io.DataInputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLException;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;

final class PenConnection {
    static final int HOVER = 1;
    static final int DOWN = 2;
    static final int DRAG = 3;
    static final int UP = 4;
    static final int LEAVE = 5;
    static final int RELATIVE_MOVE = 6;
    static final int LEFT_CLICK = 7;
    static final int WHEEL = 8;
    static final int LEFT_DOWN = 9;
    static final int LEFT_UP = 10;

    private static final int CONNECT_TIMEOUT_MS = 5_000;
    private static final int HANDSHAKE_TIMEOUT_MS = 8_000;
    private static final int MAX_PENDING = 128;
    private static final long HEARTBEAT_NANOS = TimeUnit.SECONDS.toNanos(1);
    private static final byte[] PEN_MAGIC = {'S', 'P', 'P', '1'};
    private static final byte[] TOUCHPAD_MAGIC = {'S', 'P', 'M', '3'};
    private static final Frame HEARTBEAT = new Frame(0, 0, 0, 0);

    interface Listener {
        void onConnected(int width, int height);
        void onDisconnected(String reason);
    }

    private final PairingCode code;
    private final boolean usb;
    private final boolean touchpad;
    private final byte[] installId;
    private final Listener listener;
    private final Object lock = new Object();
    private final ArrayDeque<Frame> outgoing = new ArrayDeque<>();
    private Socket transport;
    private boolean stopped;
    private String stopReason;

    PenConnection(PairingCode code, boolean usb, byte[] installId, Listener listener) {
        this(code, usb, installId, false, listener);
    }

    PenConnection(PairingCode code, boolean usb, byte[] installId, boolean touchpad, Listener listener) {
        if (installId.length != 16) {
            throw new IllegalArgumentException("설치 식별자가 올바르지 않습니다.");
        }
        this.code = code;
        this.usb = usb;
        this.touchpad = touchpad;
        this.installId = installId.clone();
        this.listener = listener;
    }

    void start() {
        new Thread(this::run, "PenPad connection").start();
    }

    void send(int kind, int x, int y, int pressure) {
        Frame frame = new Frame(kind, x, y, pressure);
        synchronized (lock) {
            if (stopped) {
                return;
            }
            Frame previous = outgoing.peekLast();
            if (previous != null && previous.kind == kind) {
                Frame combined = previous.coalesce(frame);
                if (combined != null) {
                    outgoing.removeLast();
                    if (!combined.isAdditive() || combined.x != 0 || combined.y != 0) {
                        outgoing.addLast(combined);
                    }
                    lock.notifyAll();
                    return;
                }
            }
            if (outgoing.size() < MAX_PENDING) {
                outgoing.addLast(frame);
                lock.notifyAll();
                return;
            }
            if (frame.isPenMove()) {
                return;
            }
        }
        stop("입력 전송이 지연되어 연결을 끊었습니다.");
    }

    void close() {
        stop(null);
    }

    private void run() {
        boolean awaitingReply = false;
        try (Socket raw = new Socket()) {
            synchronized (lock) {
                if (stopped) {
                    return;
                }
                transport = raw;
            }
            InetAddress address = code.address(usb);
            raw.setTcpNoDelay(true);
            raw.connect(new InetSocketAddress(address, code.port), CONNECT_TIMEOUT_MS);
            raw.setSoTimeout(HANDSHAKE_TIMEOUT_MS);

            SSLContext context = SSLContext.getInstance("TLS");
            context.init(null, new TrustManager[] {new PinnedCertificate(code.certificatePin)}, null);
            try (SSLSocket tls = (SSLSocket) context.getSocketFactory()
                    .createSocket(raw, address.getHostAddress(), code.port, false)) {
                configureProtocols(tls);
                tls.startHandshake();
                DataInputStream input = new DataInputStream(tls.getInputStream());
                OutputStream output = tls.getOutputStream();
                awaitingReply = true;
                sendAuthorization(output);
                int status = input.readUnsignedByte();
                int width = input.readInt();
                int height = input.readInt();
                awaitingReply = false;
                if (status != 0) {
                    stop(touchpad ? "PC가 터치패드 연결을 거절했습니다. PC에 등록된 탭과 연결 코드를 확인해 주세요."
                            : "PC가 연결을 거절했습니다. 등록된 탭과 연결 코드를 확인해 주세요.");
                    return;
                }
                if (width <= 0 || height <= 0) {
                    stop("PC 모니터의 크기를 읽을 수 없습니다.");
                    return;
                }
                tls.setSoTimeout(0);
                startDisconnectWatcher(input);
                listener.onConnected(width, height);
                writeEvents(output);
            }
        } catch (SSLException | GeneralSecurityException exception) {
            stop("PC의 인증 정보를 확인할 수 없습니다. 수신기의 연결 코드를 다시 읽어 주세요.");
        } catch (SocketTimeoutException exception) {
            stop(usb ? "USB 연결이 응답하지 않습니다. PC에서 USB 연결 준비를 다시 실행해 주세요."
                    : "PC가 응답하지 않습니다. 같은 Wi-Fi와 Windows 수신기를 확인해 주세요.");
        } catch (IOException exception) {
            if (touchpad && awaitingReply) {
                stop("PC가 터치패드 연결을 종료했습니다. Windows 수신기가 0.2.2 이상인지 확인해 주세요.");
            } else {
                stop(usb ? "USB로 PC에 연결하지 못했습니다. 케이블과 USB 연결 준비를 확인해 주세요."
                        : "PC에 연결하지 못했습니다. Wi-Fi와 Windows 수신기를 확인해 주세요.");
            }
        } catch (InterruptedException exception) {
            Thread.currentThread().interrupt();
            stop("PC 연결이 종료되었습니다.");
        } finally {
            String reason;
            synchronized (lock) {
                transport = null;
                reason = stopReason;
            }
            listener.onDisconnected(reason);
        }
    }

    private static void configureProtocols(SSLSocket socket) {
        ArrayList<String> protocols = new ArrayList<>();
        for (String protocol : socket.getSupportedProtocols()) {
            if (protocol.equals("TLSv1.2") || protocol.equals("TLSv1.3")) {
                protocols.add(protocol);
            }
        }
        socket.setEnabledProtocols(protocols.toArray(new String[0]));
    }

    private void sendAuthorization(OutputStream output) throws IOException {
        byte[] payload = Arrays.copyOf(touchpad ? TOUCHPAD_MAGIC : PEN_MAGIC, 36);
        System.arraycopy(code.token, 0, payload, 4, 16);
        System.arraycopy(installId, 0, payload, 20, 16);
        output.write(payload);
        output.flush();
    }

    private void startDisconnectWatcher(DataInputStream input) {
        Thread watcher = new Thread(() -> {
            try {
                input.read();
            } catch (IOException ignored) {
                // A closed transport also wakes the writer.
            }
            stop("PC 연결이 종료되었습니다.");
        }, "PenPad disconnect watcher");
        watcher.setDaemon(true);
        watcher.start();
    }

    private void writeEvents(OutputStream output) throws IOException, InterruptedException {
        byte[] wireFrame = new byte[7];
        Frame frame;
        while ((frame = nextFrame()) != null) {
            frame.encodeInto(wireFrame);
            output.write(wireFrame);
            output.flush();
        }
    }

    private Frame nextFrame() throws InterruptedException {
        synchronized (lock) {
            long deadline = System.nanoTime() + HEARTBEAT_NANOS;
            while (!stopped && outgoing.isEmpty()) {
                long remaining = deadline - System.nanoTime();
                if (remaining <= 0) {
                    return HEARTBEAT;
                }
                TimeUnit.NANOSECONDS.timedWait(lock, remaining);
            }
            return stopped ? null : outgoing.removeFirst();
        }
    }

    private void stop(String reason) {
        Socket raw;
        synchronized (lock) {
            if (stopped) {
                return;
            }
            stopped = true;
            stopReason = reason;
            outgoing.clear();
            raw = transport;
            lock.notifyAll();
        }
        if (raw != null) {
            try {
                raw.close();
            } catch (IOException ignored) {
                // The receive thread terminates when the transport closes.
            }
        }
    }

    private static final class Frame {
        final int kind;
        final int x;
        final int y;
        final int pressure;

        Frame(int kind, int x, int y, int pressure) {
            this.kind = kind;
            this.x = x;
            this.y = y;
            this.pressure = pressure;
        }

        boolean isPenMove() {
            return kind == HOVER || kind == DRAG;
        }

        boolean isAdditive() {
            return kind == RELATIVE_MOVE || kind == WHEEL;
        }

        Frame coalesce(Frame next) {
            if (isPenMove()) {
                return next;
            }
            if (!isAdditive()) {
                return null;
            }
            int combinedX = x + next.x;
            int combinedY = y + next.y;
            if (combinedX < Short.MIN_VALUE || combinedX > Short.MAX_VALUE
                    || combinedY < Short.MIN_VALUE || combinedY > Short.MAX_VALUE) {
                return null;
            }
            return new Frame(kind, combinedX, combinedY, 0);
        }

        void encodeInto(byte[] bytes) {
            bytes[0] = (byte) kind;
            putShort(bytes, 1, x);
            putShort(bytes, 3, y);
            putShort(bytes, 5, pressure);
        }

        private static void putShort(byte[] bytes, int offset, int value) {
            bytes[offset] = (byte) (value >>> 8);
            bytes[offset + 1] = (byte) value;
        }
    }

    private static final class PinnedCertificate implements X509TrustManager {
        private final byte[] pin;

        PinnedCertificate(byte[] pin) {
            this.pin = pin.clone();
        }

        @Override
        public void checkServerTrusted(X509Certificate[] chain, String authenticationType)
                throws CertificateException {
            if (chain == null || chain.length == 0) {
                throw new CertificateException("Missing server certificate");
            }
            try {
                byte[] received = MessageDigest.getInstance("SHA-256").digest(chain[0].getEncoded());
                if (!MessageDigest.isEqual(pin, received)) {
                    throw new CertificateException("Server certificate does not match the pairing code");
                }
            } catch (NoSuchAlgorithmException impossible) {
                throw new CertificateException(impossible);
            }
            chain[0].checkValidity();
        }

        @Override
        public void checkClientTrusted(X509Certificate[] chain, String authenticationType)
                throws CertificateException {
            throw new CertificateException("Client certificates are unsupported");
        }

        @Override
        public X509Certificate[] getAcceptedIssuers() {
            return new X509Certificate[0];
        }
    }
}
