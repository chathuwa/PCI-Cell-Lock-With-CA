# PCI Cell Lock

Keeps a Quectel modem on your best 4G cell. You make a list of cells in the order you want them, and it moves down the list when a cell loses signal and back up when a better one returns. Made for the Arcadyan AW1000 with an RG500Q EA modem. It works on NoobWRT and MyWRT through ubus at daemon, on OpenWrt with ModemManager through mmcli, with the 5G Modem app through its own AT helper, with QModem through its own AT tool, and straight on the serial port with sms_tool when none of those are there.

## What it does

Each list holds up to five PCI and EARFCN pairs. On the status page, **Add to main list** saves the form and stages the new cell. Choose **Save & Apply** to activate the changes. Disabled rows still count toward the five main list entries, even while a timed list is active.

The selected cell stays the primary carrier. The network can still add other carriers for aggregation. After a switch the app checks data on the mobile interface with curl or ping. If those checks keep failing for 20 seconds, the app attempts a reconnect and checks for another 30 seconds. The history distinguishes a failed lock from a successful lock with failed or unverified data. If several mobile interfaces are present, the app uses the modem's IPv4 address to identify the right one and skips the reconnect if the choice is ambiguous.

While off, the app skips modem discovery and polling unless a lock still needs to be restored or the status page was viewed in the last minute. With the default settings, a settled lock is checked for signal every 15 seconds. The app verifies the actual 4G lock about every 30 seconds, including when a manual unlock leaves the serving cell unchanged.

Before changing a lock, the app saves the original for restoration when turned off. Each optional attempt also remembers the lock in effect immediately before that attempt. A failed attempt restores that lock, including an open lock used for fallback service. If the app cannot read or save the original, it leaves the modem unchanged.

Each timed list has its own switch. Times use the router clock and can cross midnight. Start and end must differ. The start is included and the end is excluded. If several lists overlap, the first one wins.

The app defers optional moves during detected calls and SMS activity or when it cannot read the call state. A zero-second grace period still protects active calls. If signal is lost for the configured delay, the app tries the remaining eligible cells even when probing is off. This also applies when an existing lock outside the list leaves the modem without service. If all cells fail, the app opens the lock.

It starts at boot and runs without the LuCI page open. It only sends 4G lock commands and never changes 5G locks, bands or network mode.

## Install

Fresh installations start turned off with an empty list. Copy the package to `/tmp` on the router, install it, then log out of LuCI and back in. In **Services → Auto Pci Cell**, add your cells, order them by preference, turn the service on and choose **Save & Apply**. On upgrades, check any existing rows before enabling the service. Older configurations may include sample cells.

On NoobWRT or OpenWrt with ModemManager, install the APK.

    apk add --allow-untrusted /tmp/auto-pci-cell-0.5.0-r1.apk

On MyWRT, install the IPK.

    opkg install /tmp/auto-pci-cell_0.5.0-1_all.ipk

MyWRT has its own PCI Lock. While it is on, this app pauses lock changes and reconnects. To give this app control, turn off the firmware lock.

    uci set pcilock.cfg.enabled=0; uci commit pcilock; /etc/init.d/pcilock disable

To remove the app, turn it off while the modem is reachable and idle. Allow the selected restore, keep or clear action to finish. Then use `opkg remove auto-pci-cell` or `apk del auto-pci-cell`. If removal reports a failed release, keep `/etc/auto-pci-cell/original`. If the package was removed, reinstall it so it can finish the release. Retry removal once the modem is available.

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

## Build

Use the OpenWrt 25.12 SDK in the owrt-sdk-cache Docker volume.

    docker run --rm -v owrt-sdk-cache:/cache -v "$PWD:/src" owrt-sdk-env sh /src/build.sh

The build places the current APK and IPK in `dist` and leaves unrelated packages there intact.

## License

GPL 2.0
