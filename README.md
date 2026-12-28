# Auto Pci Cell with CA

Keeps a Quectel modem on your best 4G cell. You make a list of cells in the order you want them, and it moves down the list when a cell loses signal and back up when a better one returns. Made for the Arcadyan AW1000 with an RG500Q EA modem. It works on NoobWRT and MyWRT through ubus at daemon, on OpenWrt with ModemManager through mmcli, with the 5G Modem app through its own AT helper, with QModem through its own AT tool, and straight on the serial port with sms_tool when none of those are there.

## What it does

Each list holds up to five PCI and EARFCN pairs. On the status page, **Add to main list** saves the form and stages the new cell. Choose **Save & Apply** to activate the changes. Disabled rows still count toward the five main list entries, even while a timed list is active.

The selected cell stays the primary carrier. The network can still add other carriers for aggregation. After a switch the app checks data on the mobile interface with curl or ping. If those checks keep failing for 20 seconds, the app attempts a reconnect and checks for another 30 seconds. The history distinguishes a failed lock from a successful lock with failed or unverified data. If several mobile interfaces are present, the app uses the modem's IPv4 address to identify the right one and skips the reconnect if the choice is ambiguous.

While off, the app skips modem discovery and polling unless a lock still needs to be restored or the status page was viewed in the last minute. With the default settings, a settled lock is checked for signal every 15 seconds. The app verifies the actual 4G lock about every 30 seconds, including when a manual unlock leaves the serving cell unchanged.

Before changing a lock, the app saves the original for restoration when turned off. Each optional attempt also remembers the lock in effect immediately before that attempt. A failed attempt restores that lock, including an open lock used for fallback service. If the app cannot read or save the original, it leaves the modem unchanged.

Each timed list has its own switch. Times use the router clock and can cross midnight. Start and end must differ. The start is included and the end is excluded. If several lists overlap, the first one wins.

The app defers optional moves during detected calls and SMS activity or when it cannot read the call state. A zero-second grace period still protects active calls. If signal is lost for the configured delay, the app tries the remaining eligible cells even when probing is off. This also applies when an existing lock outside the list leaves the modem without service. If all cells fail, the app opens the lock.

It starts at boot and runs without the LuCI page open. It only sends 4G lock commands and never changes 5G locks, bands or network mode.

## Carrier aggregation

On narrow screens, the status badges sit below the heading. The active carrier count and the selected minimum wrap separately when space is tight.

Open **Services → Auto Pci Cell with CA** and look under **Carrier aggregation (LTE)**. The table shows each carrier's role, band, PCI, EARFCN, bandwidth, RSRP and status. A 15 MHz primary and two active secondary carriers of 20 and 10 MHz appear as **3CA active** with **45 MHz** of total active bandwidth.

Only the registered LTE primary and active LTE secondary carriers count toward the total. Inactive and deconfigured carriers stay visible when reported. A dash marks a missing value, including the total if any active bandwidth is unknown. **No active CA** means the modem reported no active LTE secondary carriers. **Unavailable** means the app could not verify the reading.

### Choose a CA target

Under **Settings → General → LTE carrier aggregation target**, choose **Auto**, **2CA**, **3CA** or **4CA**, then **Save & Apply**. Auto uses your usual list order. With automatic locking on, a manual choice is a minimum. For example, 4CA meets a 3CA target. LuCI shows the actual active count and whether the target is currently met.

The app prefers listed primary cells that reached the minimum on this AT port since the router booted. Your list order breaks ties and applies when no cell has met the target. The app learns from the cells it serves during normal operation. Existing neighbour checks, scheduled probes and signal-loss recovery use that preference without rewriting your lists. The choice survives a reboot, and the app learns the cells again after boot.

The daemon reads [`AT+QCAINFO`](https://www.quectel.com/content/uploads/2024/05/Quectel_RG50xQRM5xxQ_Series_AT_Commands_Manual_V1.2.pdf#page=110) during regular LTE checks while the page is open and for up to a minute afterward. With a manual target and a managed lock, those checks continue while the page is closed. **Seen since boot** records a past result, even if fewer carriers are active now.

[The mobile network controls secondary carrier activation](https://forums.quectel.com/t/how-can-i-force-my-network-to-carrier-aggregation-mode/9800). The app cannot force an exact count or keep CA permanently active. A temporary drop in CA alone never triggers a reconnect or a search through untested cells.

## Install

**Version 0.7.0 installs alongside Auto Pci Cell.** The new package is `auto-pci-cell-ca`. It has its own LuCI page, service, settings, history and saved lock. Installation leaves `auto-pci-cell` and its settings in place. The CA app starts with automatic locking off and an empty list.

On APK-based NoobWRT or OpenWrt, download [auto-pci-cell-ca-0.7.0-r1.apk](https://github.com/chathuwa/PCI-Cell-Lock-With-CA/releases/download/v0.7.0/auto-pci-cell-ca-0.7.0-r1.apk) and [SHA256SUMS](https://github.com/chathuwa/PCI-Cell-Lock-With-CA/releases/download/v0.7.0/SHA256SUMS). Copy both files to `/tmp`, verify the checksum and install the unsigned package.

    cd /tmp
    sha256sum -c SHA256SUMS && apk add --allow-untrusted /tmp/auto-pci-cell-ca-0.7.0-r1.apk

On MyWRT, [build the IPK](#build) and install it with opkg.

    opkg install /tmp/auto-pci-cell-ca_0.7.0-1_all.ipk

Log out of LuCI and back in. Open **Services → Auto Pci Cell with CA**, add your cells and order them by preference.

### Switching between apps

Keep both apps installed, but enable automatic locking in only one at a time. Turn off the current app in LuCI, choose **Save & Apply** and wait for it to finish releasing the lock before enabling the other app. The CA app pauses modem polling, lock changes and reconnects while the original app is enabled or has a pending release. It resumes automatically when the original app finishes.

**If you installed CA v0.6.0 or v0.6.1**, those builds used the original package name. Installing v0.7.0 leaves that older build in place, so you may see two entries called **Auto Pci Cell with CA**. The older page ends in `/auto-pci-cell` and the new one ends in `/auto-pci-cell-ca`. Settings are separate and are not copied automatically.

To restore the original app in that case, back up `/etc/config/auto-pci-cell`, disable locking on the older page and wait until `/etc/auto-pci-cell/original` is gone. Then replace the older package with your original Auto Pci Cell build, such as [v0.5.0](dist/auto-pci-cell-0.5.0-r1.apk). Check the cell list before enabling it. If you already have the original app, leave it installed.

### Firmware lock and removal

MyWRT has its own PCI Lock. While it is on, this app pauses lock changes and reconnects. To give this app control, turn off the firmware lock.

    uci set pcilock.cfg.enabled=0; uci commit pcilock; /etc/init.d/pcilock disable

To remove the CA app, turn it off while the modem is reachable and idle. Allow the selected restore, keep or clear action to finish. Then use `opkg remove auto-pci-cell-ca` or `apk del auto-pci-cell-ca`. If removal reports a failed release, keep `/etc/auto-pci-cell-ca/original`. If the package was removed, reinstall it so it can finish the release. Retry removal once the modem is available.

## Trying better cells

The app reads the modem's neighbour list, and if a better cell shows there twice it moves to it. It can also try a better cell at the interval you set, 5 minutes by default. A failed try drops the internet until the modem is back on the current cell, so these tries can be turned off or limited to set times. Moving away from a lost cell and moving back through the neighbour list still work at any time.

## Limits

An incoming SMS cannot be seen until it has arrived. SIP calls are seen only when they go through the SIM or the phone daemon. Network handovers can still interrupt a call. The data badge shows the last check. A failed or unverified check is retried about every two minutes. Cell selection uses radio signal, so an internet outage alone does not trigger a move to another cell.

## Test

Run these offline checks from the project root with a POSIX shell, GNU utilities and Node.js 18 or newer. The tests simulate the modem, network, LuCI and SDK compiler. The package check builds and inspects a temporary IPK.

    sh tests/daemon.sh
    sh tests/data.sh
    sh tests/package.sh
    node tests/ui.cjs

After building the APK, run `sh tests/coinstall.sh` in a disposable Linux environment with apk-tools 3 and permission to create an APK database. It installs the actual packages in both orders under temporary roots, checks file hashes and removes one package at a time. It uses offline dependency stand-ins and skips OpenWrt service hooks.

## Build

Use the OpenWrt 25.12 SDK in the owrt-sdk-cache Docker volume.

    docker run --rm -v owrt-sdk-cache:/cache -v "$PWD:/src" owrt-sdk-env sh /src/build.sh

The build places the current APK and IPK in `dist` and leaves unrelated packages there intact.

## License

Based on [PCI Cell Lock](https://github.com/Perz3us/PCI-Cell-Lock).

GPL 2.0
