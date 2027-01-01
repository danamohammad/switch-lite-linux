#!/bin/bash
# Slims the Linux image. Run inside WSL with the image mounted, on mains only.
# Stops before changing anything if an important package would be removed.
set -eu; M=/root/switch-linux/mnt; L=/root/switch-linux/stage/slim
mountpoint -q $M
R="chroot $M env DEBIAN_FRONTEND=noninteractive LC_ALL=C"
P=$(while read -r p; do $R dpkg-query -W -f '${db:Status-Status}' "$p" 2>/dev/null | grep -qx installed && echo "$p"; done < $L/remove.txt || true)
check() { # stops if the simulated removal touches a protected package
  grep -E '^(Purg|Remv) ' "$1" | awk '{print $2}' | sort -u > /tmp/gone
  if grep -Fxf $L/protect.txt /tmp/gone; then echo "STOP: needed packages would go"; exit 1; fi
}
$R apt-get -s purge $P > /tmp/s1; check /tmp/s1; echo "removing $(wc -l < /tmp/gone)"
$R apt-mark manual $($R dpkg-query -W -f '${Package}\n' | grep -Fxf $L/protect.txt) >/dev/null
$R apt-get -y -q purge $P
$R apt-get -s autoremove --purge > /tmp/s2; check /tmp/s2; echo "no longer needed $(wc -l < /tmp/gone)"
$R apt-get -y -q autoremove --purge
# Drivers for other computers: keep Wi-Fi/Bluetooth, USB network and NVIDIA files.
if $R dpkg-query -W linux-firmware >/dev/null 2>&1; then
  $R dpkg -L linux-firmware | grep -E '^(/usr)?/lib/firmware/' | grep -vE '/firmware/(brcm|cypress|nvidia|rtl_nic|rtl_bt|rtlwifi)(/|$)' |
    while read -r f; do [ -d "$M$f" ] && [ ! -L "$M$f" ] || rm -f "$M$f"; done
  find $M/usr/lib/firmware -xtype l -delete; find $M/usr/lib/firmware -type d -empty -delete
  $R apt-mark hold linux-firmware
fi
# Manuals, and languages other than English. Add a path-include line (and a ! -path below) for each language you want to keep.
cat > $M/etc/dpkg/dpkg.cfg.d/switch-slim <<'C'
path-exclude=/usr/share/doc/*
path-include=/usr/share/doc/*/copyright
path-exclude=/usr/share/man/*
path-exclude=/usr/share/info/*
path-exclude=/usr/share/locale/*/LC_MESSAGES/*
path-include=/usr/share/locale/en*/LC_MESSAGES/*
C
find $M/usr/share/doc -type f ! -name copyright -delete; find $M/usr/share/doc -xtype l -delete
find $M/usr/share/man $M/usr/share/info -mindepth 1 -type f -delete
find $M/usr/share/locale -path '*/LC_MESSAGES/*' -type f ! -path '*/en*/*' -delete
$R apt-get clean; rm -rf $M/var/lib/apt/lists/*; $R dpkg --audit
ls $M/usr/lib/firmware/brcm | grep -c 4356; df -h $M | tail -1
