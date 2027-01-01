exec 2>&1; cd /root/switch-linux || exit 1; W=/root/switch-linux
[ "$(cat /sys/class/power_supply/AC1/online)" = 1 ] || { echo "no mains"; exit 1; }
for p in /proc/[0-9]*; do [ "$(readlink $p/root)" = $W/mnt ] && { echo "busy: $(tr '\0' ' ' < $p/cmdline | cut -c1-120)"; exit 1; }; done
touch $W/HOLD-END; sync; for i in $(seq 8); do umount -R $W/mnt 2>/dev/null; mountpoint -q $W/mnt || break; sleep 3; done; mountpoint -q $W/mnt && { echo "still open"; exit 1; }
for i in $(seq 20); do losetup -j $W/work.img | grep -q . || break; sleep 1; done
set -e
echo "== check work copy $(date +%T)"; e2fsck -fp $W/work.img || [ $? -le 1 ]
echo "== final copy $(date +%T)"; cp --sparse=always $W/work.img $W/final.img; mkdir -p $W/fin; mount -o loop $W/final.img $W/fin; F=$W/fin
rm -f /root/switch-linux/fin/usr/sbin/policy-rc.d /root/switch-linux/fin/etc/resolv.conf /root/switch-linux/fin/etc/.resized /root/switch-linux/fin/opt/switchroot/image_prep
ln -s ../run/systemd/resolve/stub-resolv.conf $F/etc/resolv.conf; : > $F/etc/machine-id; rm -f /root/switch-linux/fin/var/lib/dbus/machine-id
ls -l $F/var/lib/dbus 2>/dev/null || true
find /root/switch-linux/fin/etc/ssh -name 'ssh_host_*' -delete; find /root/switch-linux/fin/var/lib/tailscale -type f -delete 2>/dev/null || true
find /root/switch-linux/fin/tmp /root/switch-linux/fin/var/tmp /root/switch-linux/fin/run -mindepth 1 -delete; find /root/switch-linux/fin/var/log -type f -exec truncate -s 0 {} +
rm -f /root/switch-linux/fin/root/.wget-hsts /root/switch-linux/fin/root/.bash_history; rmdir $F/opt/nvidia/l4t-packages 2>/dev/null || true
cat $F/etc/fstab     # check it: a driver update can overwrite it
ls $F/opt/nvidia/l4t-packages 2>/dev/null || true; ls $F/usr/lib/ubiquity/plugins | tr '\n' ' '; readlink $F/etc/resolv.conf
mkdir -p $W/out/switchroot/ubuntu-noble $W/out/switchroot/install $W/out/bootloader/ini; cp $F/opt/switchroot/bootstack/* $W/out/switchroot/ubuntu-noble/
umount $F
echo "== shrink $(date +%T)"; e2fsck -fp $W/final.img || [ $? -le 1 ]; resize2fs -M $W/final.img | tail -1; resize2fs -M $W/final.img | tail -1
B=$(dumpe2fs -h $W/final.img 2>/dev/null | awk '/^Block count/{print $3}'); P=$(( (B*4096/4194304 + 30) * 4194304 )); resize2fs $W/final.img $((P/4096)) | tail -1; truncate -s $P $W/final.img; e2fsck -fn $W/final.img | tail -2
tune2fs -l $W/final.img | grep -E "volume name|UUID|state|Block count|Free blocks"; 
echo "== split $(date +%T)"; rm -f /root/switch-linux/out/switchroot/install/l4t.*; split -b 4290772992 -d -a 2 $W/final.img $W/out/switchroot/install/l4t.
printf '[L4T Ubuntu Noble]\nl4t=1\nboot_prefixes=/switchroot/ubuntu-noble/\nid=SWR-NOB\nr2p_action=self\nemmc=1\nicon=switchroot/ubuntu-noble/icon_ubuntu_hue.bmp\nlogopath=switchroot/ubuntu-noble/bootlogo_ubuntu.bmp\n' > $W/out/bootloader/ini/L4T-noble.ini
cat $W/out/switchroot/install/l4t.* | cmp - $W/final.img && echo "parts match"; (cd $W/out && find . -type f -exec sha256sum {} + | sort -k2 | tee $W/out.sha256); ls -lR $W/out | awk '/l4t|uImage|initramfs/{print $5,$9}'; echo "PACK-DONE $(date +%T)"
