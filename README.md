# GameSir Cyclone 2 on Linux

The Cyclone 2 often shows up on Linux as a PlayStation 4 controller. Games then display Cross / Circle prompts, and the middle share button does nothing.

This project restores the USB handshake Linux needs to keep the pad in Xbox mode, and maps the share button to a screenshot.

It is a host-side fix. It does not flash the controller or the dongle.

## What was going wrong

On this controller, Linux asks for a 9-byte USB config descriptor. The Cyclone 2 dongle mishandles that request, logs:

```text
unable to read config index 0 descriptor
```

and falls back from GameSir / Xbox IDs to a DualShock 4 spoof:

| Mode | USB ID | What games see |
| --- | --- | --- |
| Xbox / XInput | `3537:100b` | Xbox prompts |
| Failed handshake | `3537:0575` then `054c:09cc` | PS4 prompts |

Windows asks for 255 bytes, so the same dongle stays in Xbox mode there. The Linux kernel flag `r` (`USB_QUIRK_WINDOWS_CONFIG_REQ_SIZE`) makes Linux use that Windows-style request.

The kernel already uses this quirk for another GameSir pad, the G7 SE. These Cyclone 2 IDs are not in the kernel list yet, so they have to be added on the machine.

## Fixes in this repo

1. **USB handshake quirk**  
   Adds `usbcore.quirks=3537:0575:r,3537:100b:r` so the dongle can stay in Xbox mode.

2. **Xbox driver**  
   Loads the stock `xpad` driver at boot. No extra controller driver is required.

3. **Device access**  
   A udev rule gives the logged-in user access to the GameSir HID interface used by the share button.

4. **Share button screenshot**  
   In Xbox mode, Linux does not expose the middle share button as a normal gamepad button. A small user service reads it from the vendor HID report and takes a screenshot.

## Install

```bash
git clone https://github.com/Sixerg/gamesir-cyclone2-linux.git
cd gamesir-cyclone2-linux
chmod +x install.sh uninstall.sh
./install.sh
```

Then:

1. Reboot.
2. Unplug the 2.4 GHz dongle, wait a second, and plug it back in. Leave the controller on.
3. Check the ID:

```bash
lsusb | grep -E '3537|054c'
```

You want `3537:100b`. If you still see `054c:09cc`, hold **View + Menu** for about 2 seconds until the Home LED is green, then replug the dongle again.

Bluetooth stays in PlayStation-style mode. Use the dongle or a USB cable for Xbox mode.

## Share button

The share button service starts with the desktop.

| Desktop | What the share button does now |
| --- | --- |
| KDE Plasma | Captures the focused monitor with Spectacle |
| Cinnamon | Uses `cinnamon-screenshot` if it is installed |
| GNOME | Uses `gnome-screenshot` if it is installed |
| Xfce | Uses `xfce4-screenshooter` if it is installed |
| MATE | Uses `mate-screenshot` if it is installed |
| LXQt | Uses ScreenGrab if it is installed |

**Focused-monitor capture currently works on KDE Plasma.** Spectacle has a current-monitor mode, which is what this machine uses.

Other desktops can take a screenshot with their default tool when that tool can be launched from a background service. Most of those defaults capture the whole desktop, not just the focused monitor.

GNOME 42 and later ship the screenshot UI inside GNOME Shell and usually do not install `gnome-screenshot`. A background service cannot trigger that built-in GNOME capture without extra permissions, so the share button is not supported on a stock modern GNOME install yet.

If you want focused-monitor screenshots on another desktop, that desktop needs a default tool that can capture the current monitor from the command line.

## Uninstall

```bash
./uninstall.sh
```

Reboot afterwards so the USB quirk is gone from the running kernel.

## Maintenance

This is a small compatibility fix. The USB quirk is a standard kernel parameter, and the share-button service only reads a HID report and launches the desktop screenshot tool. It should keep working unless GameSir changes the dongle handshake or the share-button report layout.

A later kernel can make the quirk permanent by adding `3537:0575` and `3537:100b` to `drivers/usb/core/quirks.c`. After that, the boot-parameter part of this installer would no longer be needed.

## License

MIT
