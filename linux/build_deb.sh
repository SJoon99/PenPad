#!/bin/sh
set -eu

linux_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
output_dir=${1:-"$linux_dir/../out/linux"}

version=$(python3 "$linux_dir/penpad.py" --version)
version=${version#PenPad Linux }
case "$version" in
    *-dev) version="${version%-dev}~dev" ;;
esac
dpkg --validate-version "$version"

staging=$(mktemp -d)
trap 'rm -rf -- "$staging"' EXIT
mkdir -p "$output_dir" "$staging/DEBIAN"

cat > "$staging/DEBIAN/control" <<CONTROL
Package: penpad-receiver
Version: $version
Architecture: all
Maintainer: PenPad <117909174+SJoon99@users.noreply.github.com>
Depends: python3 (>= 3.10), python3-evdev (>= 1.4), openssl
Suggests: adb, qrencode, wayland-utils, x11-xserver-utils
Section: utils
Priority: optional
Homepage: https://github.com/SJoon99/PenPad
Description: PenPad tablet input receiver for Linux
 Receives stylus and touch events from PenPad over a local connection.
CONTROL

install -Dm644 "$linux_dir/penpad.py" "$staging/usr/lib/penpad/penpad.py"
install -Dm644 "$linux_dir/display.py" "$staging/usr/lib/penpad/display.py"
install -Dm644 "$linux_dir/input_device.py" "$staging/usr/lib/penpad/input_device.py"
install -Dm644 "$linux_dir/70-penpad-uinput.rules" "$staging/usr/lib/udev/rules.d/70-penpad-uinput.rules"
install -Dm644 "$linux_dir/penpad.conf" "$staging/usr/lib/modules-load.d/penpad.conf"
install -Dm644 "$linux_dir/README.ko.md" "$staging/usr/share/doc/penpad-receiver/README.ko.md"

mkdir -p "$staging/usr/bin"
cat > "$staging/usr/bin/penpad-receiver" <<'LAUNCHER'
#!/bin/sh
exec /usr/bin/python3 /usr/lib/penpad/penpad.py "$@"
LAUNCHER
chmod 755 "$staging/usr/bin/penpad-receiver"

dpkg-deb --root-owner-group --build "$staging" "$output_dir/PenPad-Linux.deb"
