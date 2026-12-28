# NomaDesk TriView Mac Driver Fix

Easy Mac driver installer and setup fix for the NomaDesk TriView portable dual-screen monitor (RacerUSB / UsbDisplay), provided by [Own The Algo](https://ownthealgo.com) ([GitHub](https://github.com/OwnTheAlgo)).

This guide covers the macOS Gatekeeper block and the Screen Recording permission UsbDisplay needs. It is an independent community guide, not affiliated with NomaDesk or Racer Tech.

**Start here:** [https://ownthealgo.github.io/nomadesk-triview-driver-fix/](https://ownthealgo.github.io/nomadesk-triview-driver-fix/)

![QR code that opens the TriView setup page](assets/qr-triview-setup.png)

Scan the QR code, or open the link above. If you scanned it on a phone, open the same page on your Mac. The driver installs on the laptop.

## What you need

- A NomaDesk TriView: two 15.6-inch 1920×1080 side screens and one USB cable
- A Mac with an Apple chip (M1 or later), or a Windows 10+ laptop
- Port **V** is video and data. Port **P** is power only. A charger in P is optional and makes the screens brighter

## Mac: one command

A copy-and-paste command is the reliable path for most people. A helper downloaded as a file is often blocked by macOS until Apple has notarized it. This command downloads the official NomaDesk driver, checks it, installs it with your Mac password, and walks you through Screen Recording.

1. Unfold both side screens and plug the cable into port **V**.
2. Open Terminal: press Command+Space, type `Terminal`, press Return.
3. Paste this command and press Return:

```bash
triview_installer="$(mktemp -t triview-install)" && curl -fsSL https://ownthealgo.github.io/nomadesk-triview-driver-fix/install.sh -o "$triview_installer" && bash "$triview_installer"
```

4. Enter your Mac password when asked. The characters stay hidden. That is normal.
5. When System Settings opens to **Screen & System Audio Recording**, allow **UsbDisplay**.
   - On recent macOS the driver does not ask for this permission itself, and UsbDisplay is often missing from the list.
   - Click the **+** button under the top list.
   - Choose **Applications → RacerUSB → UsbDisplay**, then turn it on.
   - UsbDisplay is a background/menu bar app. Double-clicking it shows no window.
6. After you confirm, the helper restarts the driver and opens Displays settings so you can arrange left, center, and right.

If GitHub Pages is not live yet, use the repository copy of the same script:

```bash
triview_installer="$(mktemp -t triview-install)" && curl -fsSL https://raw.githubusercontent.com/OwnTheAlgo/nomadesk-triview-driver-fix/main/install.sh -o "$triview_installer" && bash "$triview_installer"
```

### What the Mac helper does

- Downloads the official Mac driver from NomaDesk. This repository does not include or redistribute the vendor driver.
- Reads the current driver URL and SHA-256 from `script#nd-setup-config` on [the NomaDesk TriView setup page](https://www.thenomadesk.com/pages/triview-setup) when that page is reachable.
- Falls back to the known 2.0.1 driver if the live page cannot be read:
  - URL: `https://cdn.shopify.com/s/files/1/0762/1853/2096/files/TriView-Driver-Mac-2.0.1.pkg`
  - SHA-256: `b9d3faa469a32283fe2219a097b9687c23d1a26469cbe083e48e156b67b78a9f`
- Refuses to install unless the checksum matches **and** the package is signed by Racer Tech Co., LTD (Team ID `4U399Q8N9C`). A future official version is accepted only with a NomaDesk URL, a SHA-256 from that config, and the same Racer Tech signature.
- Installs with `/usr/sbin/installer -pkg … -target /` after the normal macOS administrator prompt. The official package is signed but not notarized, so a double-click is blocked by Gatekeeper. This helper does not disable Gatekeeper or SIP.
- Checks the package with `pkgutil --check-signature`: the command must succeed, the status must say it is signed by a developer certificate issued by Apple, the leaf certificate must be exactly `Developer ID Installer: Racer Tech Co.,LTD (4U399Q8N9C)`, and the chain must end at Apple Root CA.
- Starts the launch agent `com.racer.usbdisplay` (`/Library/LaunchAgents/com.racer.usbdisplay.plist`) in your GUI session.
- Opens Screen Recording settings and waits for you to allow UsbDisplay (`/Applications/RacerUSB/UsbDisplay.app`, bundle id `com.racertech.Neptunus`).
- Restarts the driver with `launchctl kickstart -k gui/$(id -u)/com.racer.usbdisplay`.
- Checks whether the screens came online, then opens Displays settings.
- Skips the download if the driver is already installed, cleans up temp files, and prints plain-language errors that point to [thenomadesk.com/driver](https://www.thenomadesk.com/driver).

You do not need Full Disk Access. The driver also checks Accessibility (labeled “System & App Protection Override” on macOS 27), but the screens worked with Screen Recording alone. This guide does not ask for extra permissions.

## Windows

This helper is for Mac. On Windows, use the official driver:

- [TriView Windows driver 2024.9.13](https://cdn.shopify.com/s/files/1/0762/1853/2096/files/TriView-Driver-Windows-2024.9.13.exe)
- [Official NomaDesk driver page](https://www.thenomadesk.com/driver)

Plug the cable into port **V**, run the installer, restart, then press Windows+P and choose Extend.

## Troubleshooting

**The side screens stay black.** Check port V. Allow UsbDisplay in Screen & System Audio Recording. If it is missing, click + and add Applications → RacerUSB → UsbDisplay. Then run the setup command again.

Without Screen Recording permission, the driver creates virtual displays, logs “No Rx stream”, and the USB display devices (`RACERTECH USB DISP`, `0x34c7:0x2114`) disconnect about 30 seconds later. Restarting the driver brings them back.

**Only one side screen works.** Unplug, wait five seconds, and reconnect to port V. Try a charger in port P.

**USB devices this hardware uses.** Corechips USB2.0 HUB `0x3431:0x6243`, RACER USB PMIC `0x34c7:0x9806`, and two RACERTECH USB DISP `0x34c7:0x2114`.

**The checksum or signature check failed.** Nothing was installed. Download the driver from [https://www.thenomadesk.com/driver](https://www.thenomadesk.com/driver) or email [support@thenomadesk.com](mailto:support@thenomadesk.com).

**Work laptop.** If you do not have an administrator password, ask IT to install the official driver.

## Uninstall

Open `/Applications/RacerUSB/UninstallGeneralUSBDisplay.app` and follow the prompts. Then unplug the TriView.

## For developers

```bash
shellcheck -x install.sh tests/test_install.sh
bash tests/test_install.sh
zbarimg --quiet --raw assets/qr-triview-setup.png
```

The tests cover config parsing, checksum and signature checks, future official versions, fallback to the pinned driver, and the non-macOS error path.

## GitHub Pages

The landing page is a static site at the repository root. After this change is on `main`:

1. Open **Settings → Pages**.
2. Set **Source** to **Deploy from a branch**.
3. Choose branch **main** and folder **/ (root)**.
4. Save. The site should appear at [https://ownthealgo.github.io/nomadesk-triview-driver-fix/](https://ownthealgo.github.io/nomadesk-triview-driver-fix/).

A GitHub Actions workflow is also included if you prefer **Source: GitHub Actions**.

## More from Own The Algo

- [MoonShotKIMIK3](https://github.com/OwnTheAlgo/MoonShotKIMIK3) — Open Frontier Intelligence
- [buzz](https://github.com/OwnTheAlgo/buzz) — A hive mind communication platform
- [AP2](https://github.com/OwnTheAlgo/AP2) — Building a Secure and Interoperable Future for AI-Driven Payments
- [otah-cal-diy](https://github.com/OwnTheAlgo/otah-cal-diy) — Scheduling infrastructure for absolutely everyone
- [ota-tutorial-media](https://github.com/OwnTheAlgo/ota-tutorial-media) — Public images linked from Tutorial.Coach drafts
- [crsbot](https://github.com/OwnTheAlgo/crsbot) — Open-source Grok Bot alternative
- [OTA-Agent-Play](https://github.com/OwnTheAlgo/OTA-Agent-Play) — Playwright web testing and automation

NomaDesk support: [support@thenomadesk.com](mailto:support@thenomadesk.com)
