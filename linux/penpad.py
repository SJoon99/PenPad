"""PenPad Linux receiver for Android and iPadOS."""

import argparse
import fcntl
import hashlib
import hmac
import ipaddress
import json
import logging
import os
from pathlib import Path
import secrets
import shutil
import signal
import socket
import ssl
import struct
import subprocess
import sys
import tempfile
import threading
import time


VERSION = "0.1.0-dev"
DEFAULT_PORT = 47123
IDLE_SECONDS = 5
LOOPBACK = "127.0.0.1"
LOCAL_NETWORKS = tuple(
    ipaddress.IPv4Network(network)
    for network in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16")
)
MODES = (b"SPP1", b"SPM1", b"SPM2", b"SPM3")
RESPONSE = struct.Struct(">BII")
PEN_PACKET = struct.Struct(">BHHH")
MOUSE_PACKET = struct.Struct(">BhhH")


def is_lan_address(host):
    try:
        address = ipaddress.IPv4Address(host)
    except ipaddress.AddressValueError:
        return False
    return any(address in network for network in LOCAL_NETWORKS)


def write_private_file(path, data):
    temporary = tempfile.NamedTemporaryFile(dir=path.parent, delete=False)
    temporary_path = Path(temporary.name)
    try:
        with temporary:
            temporary.write(data)
            temporary.flush()
            os.fsync(temporary.fileno())
        os.replace(temporary_path, path)
    finally:
        temporary_path.unlink(missing_ok=True)


class PairingStore:
    """Retain a pinned TLS identity and the first authorized tablet."""

    def __init__(self, config_dir):
        config_dir = Path(config_dir)
        config_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
        directory = config_dir.stat()
        if directory.st_uid != os.getuid() or directory.st_mode & 0o077:
            raise ValueError(f"본인 소유이며 권한이 700인 설정 폴더가 필요합니다. ({config_dir})")
        self._lock_file = config_dir / "pairing.lock"
        self._state_file = config_dir / "pairing.json"
        self._tls_file = config_dir / "receiver.pem"
        with self._lock() as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if not self._tls_file.exists():
                self._create_certificate()
            if not self._state_file.exists():
                self._save(secrets.token_bytes(16), None)
            self._load()
        end = "-----END CERTIFICATE-----"
        certificate, marker, _ = self._tls_file.read_text(encoding="ascii").partition(end)
        der = ssl.PEM_cert_to_DER_cert(certificate + marker)
        self.fingerprint = hashlib.sha256(der).hexdigest()

    def _lock(self):
        return os.fdopen(os.open(self._lock_file, os.O_CREAT | os.O_RDWR, 0o600), "rb+")

    def _create_certificate(self):
        with tempfile.TemporaryDirectory(dir=self._tls_file.parent) as directory:
            key = Path(directory) / "key.pem"
            cert = Path(directory) / "certificate.pem"
            subprocess.run(
                [
                    "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                    "-sha256", "-days", "1825", "-subj", "/CN=Personal Pen Pad",
                    "-addext", "basicConstraints=critical,CA:FALSE",
                    "-addext", "keyUsage=critical,digitalSignature,keyEncipherment",
                    "-keyout", key, "-out", cert,
                ],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                timeout=15,
            )
            write_private_file(self._tls_file, cert.read_bytes() + key.read_bytes())

    def tls_context(self):
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(self._tls_file)
        return context

    def _load(self):
        try:
            state = json.loads(self._state_file.read_bytes())
            token = bytes.fromhex(state["token"])
            tablet = state["tablet"]
            tablet = None if tablet is None else bytes.fromhex(tablet)
            if len(token) == 16 and (tablet is None or len(tablet) == 16):
                return token, tablet
        except (KeyError, TypeError, ValueError):
            pass
        raise ValueError("저장된 탭 등록 정보의 형식이 올바르지 않습니다.")

    def _save(self, token, tablet):
        state = {"token": token.hex(), "tablet": None if tablet is None else tablet.hex()}
        write_private_file(self._state_file, json.dumps(state).encode("ascii"))

    def code(self, host, port):
        token, _ = self._load()
        return f"penpad1:{host}:{port}:{self.fingerprint}:{token.hex()}"

    def authorize(self, token, tablet):
        with self._lock() as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            saved_token, saved_tablet = self._load()
            if not hmac.compare_digest(token, saved_token):
                return False
            if saved_tablet is not None:
                return hmac.compare_digest(tablet, saved_tablet)
            self._save(token, tablet)
            return True

    def reset(self):
        with self._lock() as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            self._save(secrets.token_bytes(16), None)


def read_exactly(client, size, deadline):
    data = bytearray()
    while len(data) < size:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError
        client.settimeout(remaining)
        part = client.recv(size - len(data))
        if not part:
            raise EOFError
        data.extend(part)
    return data


class Receiver:
    def __init__(self, bind, port, width, height, pairing, input_devices, *, allow_usb=False):
        if not (is_lan_address(bind) or (allow_usb and bind == LOOPBACK)):
            raise ValueError("PC의 사설 IPv4 주소 또는 --usb가 필요합니다.")
        if not 0 <= port <= 65535 or not (0 < width <= 65535 and 0 < height <= 65535):
            raise ValueError("포트 또는 화면 크기 범위를 확인해 주세요.")
        self.host = bind
        self.width = width
        self.height = height
        self._pairing = pairing
        self._input = input_devices
        self._tls = pairing.tls_context()
        self._closed = threading.Event()
        self._connection_lock = threading.Lock()
        self._client = None
        self._listener = socket.create_server((bind, port), backlog=4)
        self._listener.settimeout(0.25)
        self.port = self._listener.getsockname()[1]

    def pairing_code(self, host=None):
        return self._pairing.code(self.host if host is None else host, self.port)

    def close(self):
        self._closed.set()
        self._listener.close()
        with self._connection_lock:
            if self._client is not None:
                try:
                    self._client.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass

    def serve_forever(self):
        while not self._closed.is_set():
            try:
                raw, _ = self._listener.accept()
            except TimeoutError:
                continue
            except OSError:
                if self._closed.is_set():
                    return
                raise
            with raw:
                self._serve_client(raw)

    def _serve_client(self, raw):
        try:
            raw.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            raw.settimeout(IDLE_SECONDS)
            with self._connection_lock:
                if self._closed.is_set():
                    return
                client = self._tls.wrap_socket(raw, server_side=True, do_handshake_on_connect=False)
                self._client = client
            with client:
                self._run_session(client)
        except (EOFError, TimeoutError, ConnectionError, ssl.SSLError):
            pass
        finally:
            with self._connection_lock:
                self._client = None

    def _run_session(self, client):
        deadline = time.monotonic() + IDLE_SECONDS
        client.do_handshake()
        hello = read_exactly(client, 36, deadline)
        mode = bytes(hello[:4])
        if mode not in MODES:
            return
        if not self._pairing.authorize(hello[4:20], hello[20:36]):
            client.sendall(RESPONSE.pack(1, 0, 0))
            return
        try:
            client.sendall(RESPONSE.pack(0, self.width, self.height))
            logging.info("탭 연결됨 · %s", "펜 태블릿" if mode == b"SPP1" else "터치패드")
            while not self._closed.is_set():
                data = read_exactly(client, 7, time.monotonic() + IDLE_SECONDS)
                if not self._apply_packet(mode, data):
                    return
        finally:
            self._input.reset()
            logging.info("탭 연결 대기 중")

    def _apply_packet(self, mode, data):
        if mode == b"SPP1":
            kind, x, y, pressure = PEN_PACKET.unpack(data)
            if kind == 0:
                return True
            if kind > 5 or pressure > 1024:
                return False
            self._input.pen(kind, x, y, pressure)
            return True

        kind, x, y, reserved = MOUSE_PACKET.unpack(data)
        if reserved:
            return False
        if kind == 6:
            self._input.mouse_move(x, y)
        elif kind == 8 and mode in (b"SPM2", b"SPM3") and x == 0 and y:
            self._input.mouse_scroll(y)
        elif x or y:
            return False
        elif kind == 7:
            self._input.mouse_click()
        elif kind in (9, 10) and mode == b"SPM3":
            self._input.mouse_button(kind == 9)
        elif kind != 0:
            return False
        return True


def display_size(value):
    try:
        width, height = (int(part) for part in value.lower().split("x"))
        if 0 < width <= 65535 and 0 < height <= 65535:
            return width, height
    except ValueError:
        pass
    raise argparse.ArgumentTypeError("화면 크기를 1920x1080 형식으로 입력해 주세요.")


def lan_address(value):
    if is_lan_address(value):
        return value
    raise argparse.ArgumentTypeError("PC의 사설 IPv4 주소를 입력해 주세요.")


def show_pairing_code(code):
    print(f"연결 코드 · {code}", flush=True)
    if sys.stdout.isatty() and shutil.which("qrencode"):
        try:
            subprocess.run(
                ["qrencode", "-t", "ANSIUTF8"], input=code, text=True, check=True, timeout=2
            )
        except (OSError, subprocess.SubprocessError):
            logging.info("QR을 표시할 수 없습니다. 연결 코드를 붙여넣어 주세요.")


def main(argv=None):
    parser = argparse.ArgumentParser(description="PenPad Linux 수신기")
    transport = parser.add_mutually_exclusive_group(required=True)
    transport.add_argument("--bind", type=lan_address, metavar="IPv4", help="Wi-Fi로 연결할 이 PC의 사설 주소")
    transport.add_argument("--usb", action="store_true", help="Android USB ADB 연결만 허용")
    parser.add_argument("--display", type=display_size, metavar="WIDTHxHEIGHT", help="입력 대상 화면 크기")
    parser.add_argument("--reset-pairing", action="store_true", help="등록 탭 해제 후 새 연결 코드 발급")
    parser.add_argument("--version", action="version", version=f"PenPad Linux {VERSION}")
    args = parser.parse_args(argv)

    from display import detect_display

    size = args.display or detect_display()
    if not size:
        parser.error("화면 크기를 확인할 수 없습니다. --display 1920x1080처럼 지정해 주세요.")

    try:
        from input_device import InputDevices
    except ModuleNotFoundError as error:
        if error.name != "evdev":
            raise
        parser.exit(1, "오류: python3-evdev 패키지를 설치해 주세요.\n")

    config_home = os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config"
    logging.basicConfig(format="%(message)s", level=logging.INFO)
    try:
        devices = InputDevices(*size)
        try:
            pairing = PairingStore(Path(config_home) / "penpad")
            receiver = Receiver(
                args.bind or LOOPBACK, DEFAULT_PORT, *size, pairing, devices, allow_usb=args.usb
            )
            try:
                if args.reset_pairing:
                    pairing.reset()
                print(f"PenPad Linux {VERSION} · {size[0]} × {size[1]}", flush=True)
                show_pairing_code(receiver.pairing_code())
                logging.info("탭 연결 대기 중")
                receiver.serve_forever()
            finally:
                receiver.close()
        finally:
            devices.close()
    except KeyboardInterrupt:
        return 0
    except PermissionError as error:
        parser.exit(1, f"권한 오류: {error}. Linux 설치 안내의 접근 권한을 확인해 주세요.\n")
    except subprocess.CalledProcessError:
        parser.exit(1, "오류: OpenSSL 연결 인증서를 만들 수 없습니다.\n")
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"오류: {error}\n")
    return 0


if __name__ == "__main__":
    def interrupt_on_term(signum, frame):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, interrupt_on_term)
    raise SystemExit(main())
