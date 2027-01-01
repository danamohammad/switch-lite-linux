exec 2>&1; W=/root/switch-linux; M=$W/mnt; cd $W
[ "$(cat /sys/class/power_supply/AC1/online)" = 1 ] || { echo "no mains"; exit 1; }
for i in $(seq 30); do mountpoint -q $M/dev/pts && break; sleep 1; done; mountpoint -q $M/dev/pts || { echo "not open"; exit 1; }
R="chroot $M env DEBIAN_FRONTEND=noninteractive LC_ALL=C"; df -h $M | tail -1
echo "== two packages $(date +%T)"; L=$($R apt-get -s purge mesa-vulkan-drivers libllvm18 | awk '/^(Remv|Purg)/{print $2}' | sort | tr '\n' ' '); echo "would remove: $L"
[ "$L" = "libllvm18 mesa-vulkan-drivers " ] || { echo "STOPPED: more than planned"; exit 1; }
$R apt-get -y -q -o Dpkg::Use-Pty=0 purge mesa-vulkan-drivers libllvm18 | tail -3
echo "== desktop card files"; cat > $M/etc/dpkg/dpkg.cfg.d/switch-slim2 <<'C'
path-exclude=/usr/share/wallpapers/Next/contents/images*/*
path-include=/usr/share/wallpapers/Next/contents/images*/1280x800.png
path-exclude=/opt/chromium.org/chromium/locales/*
path-include=/opt/chromium.org/chromium/locales/en-*
C
find /root/switch-linux/mnt/usr/lib/firmware/nvidia -mindepth 1 -maxdepth 1 ! -name gk20a ! -name gm20b ! -name gm200 ! -name gp10b ! -name 'tegra*' -exec rm -rf {} +
ls $M/usr/lib/firmware/nvidia | tr '\n' ' '; echo; for k in gk20a gm20b tegra210; do find $M/usr/lib/firmware/nvidia/$k -xtype l; done
echo "== wallpapers, languages"; find /root/switch-linux/mnt/usr/share/wallpapers/Next/contents/images /root/switch-linux/mnt/usr/share/wallpapers/Next/contents/images_dark -type f ! -name 1280x800.png -delete
find /root/switch-linux/mnt/opt/chromium.org/chromium/locales -type f ! -name 'en-*' -delete; ls $M/opt/chromium.org/chromium/locales | tr '\n' ' '; echo
echo "== old store driver $(date +%T)"; $R flatpak uninstall --system -y --noninteractive --force-remove org.freedesktop.Platform.GL.nvidia-tegra-32-3-1 2>&1 | tail -3; $R flatpak list --system --all --columns=application,version 2>&1 | tail -5
echo "== check $(date +%T)"; $R dpkg --audit | head -3; $R apt-get check 2>&1 | tail -1
for b in falkon openbox startplasma-x11 plasmashell kwin_x11 sddm dolphin okular kate onboard mpv flatpak glxinfo vulkaninfo konsole; do m=$($R ldd /usr/bin/$b 2>/dev/null | grep "not found" | tr '\n' ' '); printf '%s:%s ' $b "${m:-ok}"; done; $R ldd /opt/chromium.org/chromium/chrome | grep -c "not found"
ls $M/usr/sbin/oem-config-firstboot $M/usr/lib/ubiquity/plugins/nv*; $R apt-get clean; find /root/switch-linux/mnt/var/cache/apt -name '*.bin' -delete; sync; df -h $M | tail -1; echo "TRIM-DONE $(date +%T)"
