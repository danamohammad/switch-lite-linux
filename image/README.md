# Building a smaller image (optional)

These are the scripts behind the slim version: the stock image goes from about 7 GB to about 3.3 GB.
They run as root on an Ubuntu 24.04 computer or in WSL, and keep everything in `/root/switch-linux`.
They are working scripts, not a polished tool: read each one before you run it.

1. `prep.sh` downloads and unpacks Switchroot's Kubuntu Noble image and checks it. Join its `l4t.*` parts into `root.img`:
   `cat $(ls /root/switch-linux/base/switchroot/install/l4t.* | sort) > /root/switch-linux/root.img`
2. `open.sh` makes a working copy, `work.img`, and opens it at `mnt`.
3. Copy this repository into `mnt/root/`, then run `chroot /root/switch-linux/mnt /root/switch-lite-linux/install.sh --image`.
4. Put `slim.sh`, `remove.txt` and `protect.txt` in `/root/switch-linux/stage/slim/` and run `slim.sh`. It stops before removing anything listed in `protect.txt`.
5. `trim.sh` removes firmware and languages the Switch does not use.
6. `pack.sh` cleans the copy (log files, machine number, SSH host keys), shrinks it, and writes the SD card files to `out/`.

`trim.sh` and `pack.sh` look at `/sys/class/power_supply/AC1/online` and stop on battery. Change or remove that line on a desktop computer.

If you move to NVIDIA driver 32.7.4 (`nvidia-bsp-32-7`) inside the image:
- create `/opt/nvidia/l4t-packages/.nv-l4t-disable-boot-fw-update-in-preinstall` first;
- put `/etc/fstab` back afterwards, because the driver overwrites it;
- remove NVIDIA's `nvresizefs` and `nvqspi-update` setup pages. They resize partitions and write boot firmware, which is wrong for a Switch.
