set -e
export DEBIAN_FRONTEND=noninteractive
mkdir -p /root/switch-linux/dl && cd /root/switch-linux
apt-get update -qq && apt-get install -y -qq 7zip qemu-user-static binfmt-support zerofree zstd >/tmp/apt.log 2>&1 || { tail -5 /tmp/apt.log; exit 1; }
F=theofficialgman-kubuntu-noble-5.1.2-2026-05-13.7z
curl -fL -C - --retry 20 --retry-delay 5 --retry-all-errors -sS -o dl/$F https://download.switchroot.org/ubuntu-noble/$F
echo "66e6d4990df4d671e64615b7ec6276299fdebc21  dl/$F" | sha1sum -c
rm -rf base && mkdir base && 7z x -y -obase dl/$F >/dev/null
find base -type f -printf '%s %p\n' | sort -k2
echo PREP-DONE
