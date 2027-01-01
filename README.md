# Switch Lite Linux

A light, touch-and-button handheld setup for Linux on the Nintendo Switch Lite. It sits on top of Switchroot's Kubuntu Noble (24.04) and replaces the desktop with a big-icon home screen.

Made and used on one Switch Lite (Mariko) that can already start homemade software with Hekate. It contains no Nintendo files, keys, games or firmware, and it does not help you run copied games.

## What is in it

**Home screen** (`switch-home`, Python + Qt)
- Big icons for finger and buttons, several pages, six backgrounds, its own Wi-Fi page with a keyboard
- Top bar with processor, graphics, temperature, fan, memory, network speed and battery
- Swipe up in any app for brightness, sound and recent apps; the Home button always comes back here
- Recent apps, to close programs and free their memory

**Speed and battery** (`switch-speed`)
- Ultra saver, normal and fast
- Overclock with a guard that turns it off when the chip reaches 83 °C, the battery reaches 45 °C or 15 %, or the battery has to give too much power
- Fine tuning: clocks, memory limit, cores and a lower graphics voltage. An overclock never survives a restart.

**YouTube app** (`switch-tube`, QML + libmpv)
- Video decoded by the Switch's own chip, 720p at 60 frames
- Subtitles in about 157 languages, search, channels, history, a small player while you browse, ZR/ZL to skip 10 seconds

**Sound** (`switch-loud`)
- A filter that makes the small speakers louder without cutting peaks, plus a separate one for Moonlight

**USB-C** (`switch-usb-role`, `switch-usb-link`)
- A computer charges the Switch and sees it as a network card at the same time; keyboards and hubs are left to take power from the Switch

**SD card** (`switch-sd`)
- The whole card at `/sdcard`, and a real Linux space for games at `/games`

**Also:** an on-screen keyboard that makes room for itself, a light browser, a Moonlight starter for streaming from your own computer, and a Steam setup that uses [Switchdeck](https://github.com/SildurFX/Switchdeck).

## Install

You need a Switch that starts Hekate, and Switchroot's Ubuntu Noble working on it: follow [their guide](https://wiki.switchroot.org/wiki/linux/l4t-ubuntu-noble-installation-guide) and finish the first setup. **Back up your eMMC in Hekate first and keep the copy safe.**

Then, in a terminal on the Switch:

```
git clone https://github.com/danamohammad/switch-lite-linux
cd switch-lite-linux
sudo ./install.sh
```

Restart afterwards. Files it replaces are kept in `/usr/local/share/switch-linux-before/`.

> **Status:** the programs here ran daily on one Switch Lite. `install.sh` was put together afterwards from the steps used on that console and **has not been run from start to finish on a fresh system yet**. Read it first, and please report what breaks.

### Games space on the SD card
Give the card a second partition, format it as ext4 with the label `GAMES`, and it opens at `/games`. With a plain FAT32 card, `sudo switch-sd create <GB>` makes the space inside a folder instead.

### Streaming from your computer
Install [Sunshine](https://github.com/LizardByte/Sunshine) on the computer and Moonlight on the Switch, then write the computer's name into `~/.config/switch-moonlight`:
```
HOST=my-pc.local
APP="Desktop"
```
`tools/fps-only.py` is optional: it patches a copy of Moonlight 6.2.0 so that its statistics show only the frame rate.

### Full desktop
It is still there. `switch-desktop off` hides it, `switch-desktop on` brings it back.

## Good to know
- Overclocking and lower voltages are at your own risk.
- Other Switch models have not been tried. The screen size (1280x720) and some hardware paths are fixed in the code.
- YouTube limits translated subtitles when many are asked for. The app then shows the original words and tries again later.
- HDMI does not work on the Switch Lite; the hardware has no video on USB-C.
- `switch-speed` may be run without a password by administrators, so that the home screen can change modes (`/etc/sudoers.d/switch-speed`).

## Layout
| Folder | What |
|---|---|
| `files/` | every file, at the place it has on the Switch |
| `src/` | the sound filter in C |
| `tools/` | optional helpers |
| `image/` | scripts for building a smaller image |

## Licence
GPL-3.0, see `LICENSE`. Not connected with Nintendo, NVIDIA, Google, Valve or Switchroot.

Thanks to Switchroot and theofficialgman for Linux on the Switch, CTCaer for Hekate, and the people behind yt-dlp, mpv, Openbox, Onboard, Moonlight and Switchdeck.
