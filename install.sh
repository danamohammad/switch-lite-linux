#!/bin/bash
# Turns Kubuntu Noble (24.04) for the Nintendo Switch into the light, touch-and-button handheld setup of this repository.
#   sudo ./install.sh            on the console itself
#   sudo ./install.sh --image    inside a chroot of the unpacked image (see image/README.md)
#   ./install.sh --files DIR     only copies the files into DIR, to look at them
# Files it replaces are kept in /usr/local/share/switch-linux-before/
set -eu
here=$(cd "$(dirname "$0")" && pwd); mode=${1:-}
copy() {   # copy DIR
  (cd "$here/files" && find . -type f) | while read -r f; do
    f=${f#./}; t="$1/$f"; m=644
    [ -x "$here/files/$f" ] && m=755
    case "$f" in etc/sudoers.d/*) m=440;; esac
    if [ -n "${KEEP:-}" ] && [ -e "$t" ] && [ ! -e "$KEEP/$f" ] && ! cmp -s "$here/files/$f" "$t"; then mkdir -p "$KEEP/$(dirname "$f")"; cp -a "$t" "$KEEP/$f"; fi
    mkdir -p "$(dirname "$t")"; cp "$here/files/$f" "$t"; chmod $m "$t"
  done
  ln -sfn /opt/switch-tube/app.py "$1/usr/local/bin/switch-tube"
}
if [ "$mode" = --files ]; then KEEP=; copy "${2:?give a folder}"; echo "copied into $2"; exit 0; fi
case "$mode" in ""|--image) ;; *) echo "use: install.sh [--image | --files DIR]"; exit 64;; esac
[ "$(id -u)" = 0 ] || { echo "run it with sudo"; exit 1; }
[ "$(uname -m)" = aarch64 ] && grep -q noble /etc/os-release && [ -d /opt/switchroot ] || { echo "this is not Switchroot's Ubuntu Noble for the Switch"; exit 1; }

echo "== programs"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q openbox onboard falkon konsole steam-devices box64-tegrax1 python3-pyqt5 python3-pyqt5.qtquick \
  qml-module-qtquick2 qml-module-qtquick-window2 libmpv2 python3-mpv pipewire pulseaudio-utils alsa-utils x11-utils x11-xserver-utils gcc libc6-dev wget

echo "== files"
KEEP=/usr/local/share/switch-linux-before; mkdir -p "$KEEP"
# the programs that were here before; the home screen gives everything added later its own icon
mkdir -p /usr/local/share; [ -e /usr/local/share/switch-apps.base ] || { ls /usr/share/applications; echo switch-home.desktop; echo switch-youtube.desktop; } > /usr/local/share/switch-apps.base
copy ""
visudo -c >/dev/null
mkdir -p /sdcard /games

echo "== sound filter"
mkdir -p /usr/local/lib; gcc -O2 -fPIC -shared -o /usr/local/lib/switch-loud.so "$here/src/switch-loud.c" -lm

echo "== YouTube part (yt-dlp)"
wget -qO /opt/switch-tube/yt-dlp.new https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp && mv /opt/switch-tube/yt-dlp.new /opt/switch-tube/yt-dlp

echo "== services"
systemctl enable switch-sd switch-speed switch-usb-role switch-usb-link switch-fan
systemctl --global enable switch-loud
# start in the light session instead of the full desktop
[ -e /etc/sddm.conf ] && { cp -n /etc/sddm.conf "$KEEP/sddm.conf"; sed -i 's/^Session=plasma.*/Session=switch-light.desktop/' /etc/sddm.conf; }
touch /etc/switch-light/desktop-on      # the full desktop stays one tap away; "switch-desktop off" hides it

if [ "$mode" != --image ]; then systemctl daemon-reload; udevadm control --reload; echo "Done. Restart the console."; fi
