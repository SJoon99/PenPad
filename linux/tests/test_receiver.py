import hashlib
import queue
import shutil
import socket
import ssl
import struct
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from penpad import PairingStore, Receiver


class RecordedInput:
    def __init__(self):
        self.events = queue.Queue()

    def mouse_move(self, dx, dy):
        self.events.put(("move", dx, dy))

    def mouse_click(self):
        self.events.put(("click",))

    def mouse_button(self, down):
        self.events.put(("button", down))

    def mouse_scroll(self, units):
        self.events.put(("scroll", units))

    def pen(self, kind, x, y, pressure):
        self.events.put(("pen", kind, x, y, pressure))

    def reset(self):
        self.events.put(("reset",))


@unittest.skipUnless(shutil.which("openssl"), "OpenSSL is needed for the TLS fixture")
class ReceiverTest(unittest.TestCase):
    width = 5120
    height = 1440
    device = b"mobile-install-1"
    success = struct.pack(">Bii", 0, width, height)
    rejected = bytes([1]) + bytes(8)

    def setUp(self):
        config = tempfile.TemporaryDirectory()
        self.addCleanup(config.cleanup)
        self.config = Path(config.name)
        self.input = RecordedInput()
        self.receiver, self.thread = self.start_receiver()

    def start_receiver(self):
        store = PairingStore(self.config)
        receiver = Receiver(
            "127.0.0.1", 0, self.width, self.height, store, self.input, allow_usb=True
        )
        thread = threading.Thread(target=receiver.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(self.stop_receiver, receiver, thread)
        return receiver, thread

    def stop_receiver(self, receiver, thread):
        receiver.close()
        thread.join(timeout=3)
        self.assertFalse(thread.is_alive(), "Receiver did not exit after close")

    def open_peer(self, *, tls_version=ssl.TLSVersion.TLSv1_2):
        scheme, host, port, fingerprint, token = self.receiver.pairing_code().split(":")
        self.assertEqual(scheme, "penpad1")
        self.assertEqual((host, int(port)), ("127.0.0.1", self.receiver.port))
        self.assertEqual(len(bytes.fromhex(token)), 16)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.check_hostname = False
        context.verify_mode = ssl.CERT_NONE
        context.minimum_version = context.maximum_version = tls_version
        raw = socket.create_connection((host, int(port)), timeout=3)
        try:
            peer = context.wrap_socket(raw)
        except BaseException:
            raw.close()
            raise
        self.addCleanup(peer.close)
        certificate = peer.getpeercert(binary_form=True)
        self.assertEqual(hashlib.sha256(certificate).hexdigest(), fingerprint)
        return peer, bytes.fromhex(token)

    def authorize(self, protocol, *, token=None, device=device, tls_version=ssl.TLSVersion.TLSv1_2):
        peer, current_token = self.open_peer(tls_version=tls_version)
        peer.sendall(protocol + (current_token if token is None else token) + device)
        reply = bytearray()
        while len(reply) < 9:
            part = peer.recv(9 - len(reply))
            self.assertTrue(part, "TLS stream closed before the authorization reply")
            reply.extend(part)
        return peer, bytes(reply)

    def expect_events(self, *events):
        for event in events:
            try:
                actual = self.input.events.get(timeout=3)
            except queue.Empty:
                self.fail(f"Missing receiver event {event!r}")
            self.assertEqual(actual, event)
        self.assertTrue(self.input.events.empty())

    def test_pen_events_and_partial_frames(self):
        peer, reply = self.authorize(b"SPP1")
        self.assertEqual(reply, self.success)
        hover = struct.pack(">BHHH", 1, 65535, 0, 0)
        pen_events = (
            (2, 32768, 48000, 632),
            (3, 49000, 65535, 1024),
            (4, 49000, 65535, 0),
            (5, 49000, 65535, 0),
        )
        with peer:
            peer.sendall(hover[:3])
            peer.sendall(hover[3:] + bytes(7))
            peer.sendall(b"".join(struct.pack(">BHHH", *event) for event in pen_events))
        self.expect_events(
            ("pen", 1, 65535, 0, 0),
            *(("pen", *event) for event in pen_events),
            ("reset",),
        )

    def test_touchpad_wire_versions(self):
        move = struct.pack(">BhhH", 6, -29, 63, 0)
        click = struct.pack(">BhhH", 7, 0, 0, 0)
        scroll = struct.pack(">BhhH", 8, 0, -17, 0)
        press = struct.pack(">BhhH", 9, 0, 0, 0)
        release = struct.pack(">BhhH", 10, 0, 0, 0)
        cases = (
            (b"SPM1", move + click, (("move", -29, 63), ("click",))),
            (b"SPM2", scroll, (("scroll", -17),)),
            (b"SPM3", press + move + release, (("button", True), ("move", -29, 63), ("button", False))),
        )
        for protocol, frames, expected in cases:
            with self.subTest(protocol=protocol):
                version = ssl.TLSVersion.TLSv1_3 if ssl.HAS_TLSv1_3 else ssl.TLSVersion.TLSv1_2
                peer, reply = self.authorize(protocol, tls_version=version)
                self.assertEqual(reply, self.success)
                with peer:
                    peer.sendall(bytes(7) + frames)
                self.expect_events(*expected, ("reset",))

    def test_rejects_wrong_token_and_preserves_single_device_across_restart(self):
        old_code = self.receiver.pairing_code()
        correct_token = bytes.fromhex(old_code.split(":")[-1])
        wrong_token = bytes([correct_token[0] ^ 1]) + correct_token[1:]
        peer, reply = self.authorize(b"SPM3", token=wrong_token)
        with peer:
            self.assertEqual(reply, self.rejected)

        peer, reply = self.authorize(b"SPM3")
        with peer:
            self.assertEqual(reply, self.success)
        self.expect_events(("reset",))
        self.stop_receiver(self.receiver, self.thread)

        self.receiver, self.thread = self.start_receiver()
        self.assertEqual(
            self.receiver.pairing_code().split(":")[-2:], old_code.split(":")[-2:]
        )
        peer, reply = self.authorize(b"SPP1", device=b"mobile-install-2")
        with peer:
            self.assertEqual(reply, self.rejected)
        peer, reply = self.authorize(b"SPP1")
        with peer:
            self.assertEqual(reply, self.success)
        self.expect_events(("reset",))

    def test_malformed_frame_disconnects_and_releases_input(self):
        cases = (
            (b"SPP1", (2, 123, 456, 1025), None),
            (b"SPM3", (7, 1, 0, 0), (9, 0, 0, 0)),
            (b"SPM1", (8, 0, 120, 0), None),
            (b"SPM2", (9, 0, 0, 0), None),
        )
        for protocol, invalid, initial in cases:
            with self.subTest(protocol=protocol):
                peer, reply = self.authorize(protocol)
                self.assertEqual(reply, self.success)
                with peer:
                    if initial is not None:
                        peer.sendall(struct.pack(">BHHH", *initial))
                    peer.sendall(struct.pack(">BHHH", *invalid))
                    self.assertEqual(peer.recv(1), b"")
                if initial is not None:
                    self.expect_events(("button", True), ("reset",))
                else:
                    self.expect_events(("reset",))

    def test_pairing_reset_rotates_token_and_accepts_a_replacement_device(self):
        _, old_pin, old_token = self.receiver.pairing_code().rsplit(":", 2)
        peer, reply = self.authorize(b"SPM3")
        with peer:
            self.assertEqual(reply, self.success)
        self.expect_events(("reset",))

        PairingStore(self.config).reset()
        _, new_pin, new_token = self.receiver.pairing_code().rsplit(":", 2)
        self.assertEqual(old_pin, new_pin)
        self.assertNotEqual(old_token, new_token)
        peer, reply = self.authorize(b"SPM3", token=bytes.fromhex(old_token))
        with peer:
            self.assertEqual(reply, self.rejected)
        peer, reply = self.authorize(b"SPM3", device=b"mobile-install-2")
        with peer:
            self.assertEqual(reply, self.success)
        self.expect_events(("reset",))
        peer, reply = self.authorize(b"SPM3")
        with peer:
            self.assertEqual(reply, self.rejected)

    def test_bind_rejects_wildcard_public_and_loopback_without_usb(self):
        store = PairingStore(self.config)
        for host in ("0.0.0.0", "8.8.8.8", "127.0.0.1", "::1", "localhost"):
            with self.subTest(host=host):
                with self.assertRaises(ValueError):
                    Receiver(host, 0, self.width, self.height, store, self.input)

    def test_partial_frame_timeout_releases_input(self):
        with patch("penpad.IDLE_SECONDS", 1):
            peer, reply = self.authorize(b"SPM3")
            self.assertEqual(reply, self.success)
            with peer:
                peer.sendall(struct.pack(">BhhH", 9, 0, 0, 0) + bytes(1))
                self.assertEqual(peer.recv(1), b"")
            self.expect_events(("button", True), ("reset",))

    def test_shutdown_with_pressed_button(self):
        peer, reply = self.authorize(b"SPM3")
        self.assertEqual(reply, self.success)
        with peer:
            peer.sendall(struct.pack(">BhhH", 9, 0, 0, 0))
            self.expect_events(("button", True))
            self.stop_receiver(self.receiver, self.thread)
        self.expect_events(("reset",))


if __name__ == "__main__":
    unittest.main()
