set -e
cd /root/switch-linux
umount mnt 2>/dev/null || true
cp --sparse=always root.img work.img && truncate -s 14G work.img && e2fsck -fy work.img >/dev/null; resize2fs work.img 2>&1 | tail -1
mount -o loop work.img mnt
for d in proc sys dev dev/pts; do mount --bind /$d mnt/$d; done
[ -e mnt/etc/resolv.conf.orig ] || { mv mnt/etc/resolv.conf mnt/etc/resolv.conf.orig 2>/dev/null || true; }
cp /etc/resolv.conf mnt/etc/resolv.conf
printf '#!/bin/sh\nexit 101\n' > mnt/usr/sbin/policy-rc.d; chmod +x mnt/usr/sbin/policy-rc.d
chroot mnt uname -m; ls mnt/lib/modules; ls -la mnt/opt/switchroot mnt/boot
echo "== switch-bsp files"; chroot mnt dpkg -L switch-bsp | grep -vE '^/(usr/share/doc|\.)' | head -60
echo "== switch-bsp postinst"; cat mnt/var/lib/dpkg/info/switch-bsp.postinst 2>/dev/null | head -80
echo "== nvpmodel"; sed -n 76,185p mnt/etc/nvpmodel/nvpmodel_t210b01.conf; cat mnt/etc/systemd/system/nvzramconfig.service; cat mnt/etc/systemd/nvzramconfig.sh 2>/dev/null
echo "== update"; chroot mnt apt-get update 2>&1 | tail -6; chroot mnt apt-get -s dist-upgrade 2>/dev/null | grep -E "^(Inst|Remv)" | grep -iE "switch|nvidia|l4t|linux-|Remv" ; chroot mnt apt-get -s dist-upgrade 2>/dev/null | grep -E "upgraded,"
echo STAGE2A-DONE
