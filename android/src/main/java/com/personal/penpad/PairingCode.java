package com.personal.penpad;

import java.net.InetAddress;
import java.net.UnknownHostException;

final class PairingCode {
    private static final String PREFIX = "penpad1";

    private final InetAddress wifiAddress;
    final int port;
    final byte[] certificatePin;
    final byte[] token;

    private PairingCode(InetAddress wifiAddress, int port, byte[] certificatePin, byte[] token) {
        this.wifiAddress = wifiAddress;
        this.port = port;
        this.certificatePin = certificatePin;
        this.token = token;
    }

    static PairingCode parse(String text) {
        if (text.length() > 160) {
            throw new IllegalArgumentException("연결 코드가 너무 깁니다.");
        }
        String[] fields = text.trim().split(":", -1);
        if (fields.length != 5 || !PREFIX.equals(fields[0]) || !fields[2].matches("[0-9]{1,5}")) {
            throw new IllegalArgumentException("Windows 수신기에 표시된 연결 코드를 확인해 주세요.");
        }
        int port = Integer.parseInt(fields[2]);
        if (port < 1 || port > 65535) {
            throw new IllegalArgumentException("연결 코드의 포트가 올바르지 않습니다.");
        }
        return new PairingCode(parseAddress(fields[1]), port, parseHex(fields[3], 32),
                parseHex(fields[4], 16));
    }

    InetAddress address(boolean usb) {
        return usb ? parseAddress("127.0.0.1") : wifiAddress;
    }

    private static InetAddress parseAddress(String text) {
        String[] parts = text.split("\\.", -1);
        if (parts.length != 4) {
            throw new IllegalArgumentException("연결 코드의 PC 주소가 올바르지 않습니다.");
        }
        byte[] address = new byte[4];
        for (int index = 0; index < address.length; index++) {
            if (!parts[index].matches("[0-9]{1,3}")) {
                throw new IllegalArgumentException("연결 코드의 PC 주소가 올바르지 않습니다.");
            }
            int octet = Integer.parseInt(parts[index]);
            if (octet > 255) {
                throw new IllegalArgumentException("연결 코드의 PC 주소가 올바르지 않습니다.");
            }
            address[index] = (byte) octet;
        }
        int first = Byte.toUnsignedInt(address[0]);
        int second = Byte.toUnsignedInt(address[1]);
        boolean local = first == 10 || (first == 172 && second >= 16 && second <= 31)
                || (first == 192 && second == 168) || (first == 169 && second == 254)
                || "127.0.0.1".equals(text);
        if (!local) {
            throw new IllegalArgumentException("연결 코드에는 로컬 PC 주소만 사용할 수 있습니다.");
        }
        try {
            return InetAddress.getByAddress(address);
        } catch (UnknownHostException impossible) {
            throw new AssertionError(impossible);
        }
    }

    private static byte[] parseHex(String value, int length) {
        if (value.length() != length * 2 || !value.matches("[a-fA-F0-9]+")) {
            throw new IllegalArgumentException("연결 코드의 인증 정보가 올바르지 않습니다.");
        }
        byte[] bytes = new byte[length];
        for (int index = 0; index < length; index++) {
            int offset = index * 2;
            bytes[index] = (byte) Integer.parseInt(value.substring(offset, offset + 2), 16);
        }
        return bytes;
    }
}
