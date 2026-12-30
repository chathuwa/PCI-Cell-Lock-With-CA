# Auto Pci Cell with CA

Keeps a Quectel modem on your best 4G cell. You make a list of cells in the order you want them, and it moves down the list when a cell loses signal and back up when a better one returns. Made for the Arcadyan AW1000 with an RG500Q EA modem. It works on NoobWRT and MyWRT through ubus at daemon, on OpenWrt with ModemManager through mmcli, with the 5G Modem app through its own AT helper, with QModem through its own AT tool, and straight on the serial port with sms_tool when none of those are there.

## What it does

Each list holds up to five PCI and EARFCN pairs. On the status page, **Add to main list** saves the form and stages the new cell. Choose **Save & Apply** to activate the changes. Disabled rows still count toward the five main list entries, even while a timed list is active.

The selected cell stays the primary carrier. The network can still add other carriers for aggregation. After a switch the app checks the mobile connection. **Recent switches** distinguishes a failed lock from a successful lock where the app could not verify data. The app never reconnects the modem or cycles the network interface. Changing the primary cell can still briefly interrupt internet access.

While off, the app skips modem discovery and polling unless a lock still needs to be restored or the status page was viewed in the last minute. With the default settings, a settled lock is checked for signal every 15 seconds. The app verifies the actual 4G lock about every 30 seconds, including when a manual unlock leaves the serving cell unchanged. When polling pauses, the page clears old radio details. **Last signal reading** shows when the modem last returned a valid measurement.

Before changing a lock, the app saves the original for restoration when turned off. Each optional attempt also remembers the lock in effect immediately before that attempt. A failed attempt restores that lock, including an open lock used for fallback service. If the app cannot read or save the original, it leaves the modem unchanged.

New lock backups include a local modem fingerprint in `/etc/auto-pci-cell-ca/original.modem`. The app hashes the identifier returned by `AT+CGSN` and stores only the hash in a root-only file. If it cannot verify the modem, it leaves the backup and lock in place. When a call delays a CA rollback, the app checks modem identity, port and the current lock again. If the lock changed to a different cell, it pauses. Verify the lock before restarting the service.

Each timed list has its own switch. Times use the router clock and can cross midnight. Start and end must differ. The start is included and the end is excluded. If several lists overlap, the first one wins.

Calls, SMS activity, the configured grace period and an unreadable call state delay switching, including recovery from a weak LTE signal or loss of LTE during a voice call. Signal loss must persist for the configured delay. Only valid measurements count. Once free to switch, the app tries the remaining eligible cells even if probing is off, then opens the lock if all cells fail.

It starts at boot and runs without the LuCI page open. It only sends 4G lock commands and never changes 5G locks, bands or network mode.

## Network

Open **Services → Auto Pci Cell with CA**. The **Network** panel shows the serving operator, its numeric network code (MCC-MNC), and the current technology and bands. For example, `4G+ | B1 + B40 / B7 / B3` means B1 is the primary and B40, B7 and B3 are active secondary carriers. Two different frequencies can share a band, so `B1 + B3 / B1` is a valid three-carrier reading. Only live active carriers appear here. While CA is being checked, the panel shows the serving band alone. The CA table below explains the current reading and the search target.

**Signal level** uses RSRP. Four bars mean excellent (−80 dBm or stronger), three mean good (−90 to below −80), two mean fair (−100 to below −90) and one means weak (below −100). These [approximate strength ranges](https://wiki.teltonika-networks.com/view/Mobile_Signal_Strength_Recommendations) do not predict speed or change the lock threshold. RSRQ measures signal quality, SINR compares the signal to interference and noise, and LTE RSSI measures total received power. A dash means a measurement is missing or invalid.

On 5G NSA the LTE anchor and the 5G signal have separate readings. On 5G SA the panel shows NR measurements alone. The app follows the [Quectel RG50xQ manual, sections 5.19 and 5.20](https://www.quectel.com/content/uploads/2024/05/Quectel_RG50xQRM5xxQ_Series_AT_Commands_Manual_V1.2.pdf#page=103) and converts the LTE `AT+QENG` SINR index to dB using `2 × index − 20`. NR SINR already uses dB.

While the status page is being monitored, the app reads the registered operator with `AT+QSPN`. If needed it tries `AT+COPS?` on the next update. Names are cached in memory for five minutes per AT port and network code. If a usable name is missing, the numeric code stays visible. Neither query changes network selection or modem settings.

### Check the mobile connection

Choose **Test internet** in the Network panel to queue a check on the mobile interface. The button appears with write access and an active mobile connection, including when automatic locking is off. It is hidden during switching and lock conflicts. The test leaves the cell lock, network interfaces and PassWall settings unchanged.

| Last check | Meaning |
|---|---|
| **Mobile data reachable** (green) | The mobile link reached a test endpoint. Check PassWall separately to verify access through a proxy node. |
| **Verification failed** (amber) | The app could not confirm connectivity. Check the message for an unidentified interface, a missing or unmatched modem address, missing test tools or unanswered probes. |
| **Disconnected** (red) | The router reports that the previously identified mobile interface is down (`ifstatus` returns `up=false`). |

For web checks, we recommend installing `curl` with TLS support. A web check succeeds only when the HTTPS endpoint at gstatic or the HTTP endpoint at Cloudflare returns **204 No Content**. A login page or redirect does not count. If `curl` is missing or the web checks fail, the app tries `ping` when available. A successful ping can turn the badge green even when websites or proxy nodes are unreachable.

After a failed check, the app normally retries about every 10 seconds while the status page is open and about every 120 seconds in the background while monitoring is active. **Last success** stays visible across failures until the daemon restarts or the modem changes. **Last attempt** shows when the app checked again.

### If PassWall nodes time out

The mobile test checks reachability through the modem. It cannot confirm that a particular PassWall node works or explain a timeout on its own.

1. Run **Test internet** and note the result, the last successful check and the time of any recent cell switch.
2. Wait for any cell trial and restoration of the previous lock to finish. Under **System → Startup**, choose **Stop** for `auto-pci-cell-ca`. This temporarily pauses monitoring and switching while leaving the current modem lock and saved settings in place.
3. Check the affected nodes in **Services → PassWall** and review its logs. If necessary, restart PassWall and repeat the node tests. A restart can briefly interrupt proxy connections.
4. Choose **Start** for `auto-pci-cell-ca` under **System → Startup** when ready to resume monitoring. Compare the results before and after. These steps require no changes to node, routing or cell settings.

## Carrier aggregation

On narrow screens, the status badges sit below the heading. The active carrier count and the selected minimum wrap separately when space is tight.

Open **Services → Auto Pci Cell with CA** and look under **Carrier aggregation (LTE)**. The table shows each carrier's role, band, PCI, EARFCN, bandwidth, RSRP and status. A 15 MHz primary and two active secondary carriers of 20 and 10 MHz appear as **3CA active** with **45 MHz** of total active bandwidth.

Only the registered LTE primary and active LTE secondary carriers count toward the total. Inactive and deconfigured carriers stay visible when reported. A dash marks a missing value, including the total if any active bandwidth is unknown. **No active CA** means the modem reported no active LTE secondary carriers.

**Retrying** means the app could not verify the current reading. Regular checks allow a three-second AT timeout and retry once after a second. Cell trials already repeat checks within their observation window. If the modem is busy, the reply is incomplete or the primary changes, the page explains what happened. A **Last confirmed** count shows when a recent reading was verified on the same primary. The app keeps this summary in memory for up to 45 seconds. Only fresh readings can confirm a target or trigger a new trial.

Incomplete serving-cell reports and invalid LTE signal values such as `-32768` do not count as loss of service. Serial helpers need to return complete radio replies, including the final `OK`. Older helpers that suppress this marker in raw mode can leave the app waiting for a valid reading.

If **Retrying** persists, use **Test the port** and check the modem's `AT+QCAINFO` response. When [QModem uses its shared AT daemon](https://github.com/FUjr/QModem/blob/main/docs/rpcd-at-daemon-userguide.md) for the selected port, the app uses that queue too. The app leaves QModem settings unchanged.

### Choose a CA target

1. In **Services → Auto Pci Cell with CA**, add the PCI and EARFCN pairs you want to allow and enable automatic locking.
2. Under **Settings → General → LTE carrier aggregation target**, choose **2CA**, **3CA** or **4CA**. This is a minimum. For example, a 4CA connection meets a 3CA target. Select **Auto** for ordinary priority-based locking.
3. Under **Timing**, enable **Try better cells**, set the interval and any permitted hours, then select **Save & Apply**. **Each trial briefly interrupts internet access.** With this option off, the app still monitors CA and can prefer previously successful cells during normal switching.

### How the search works

If your first-choice cell shows **3CA active** and you choose **4CA**, the app can now test lower-priority entries even when no cell has reached 4CA before. It checks the active list against two observations of nearby cells or active secondary carriers with sufficient signal. By default, observations are 30 seconds apart and successive trials start at least 5 minutes apart. The search respects the scheduled hours, calls, SMS protection and the other app's lock.

Each eligible alternative is tried **once per pass**. The app starts with cells that previously met the target, then follows your list order. It waits for a usable lock and checks for active LTE carriers on that primary while testing the mobile data connection. The trial must reach the minimum and pass the data check. Otherwise the app restores the previous lock before trying another entry. **Recent switches** shows the outcome.

Under **Timing**, **CA observation time** sets how long to watch for the target and working data after connecting to a trial cell (5–120 seconds). Leaving it blank uses the trial connection timeout, which defaults to 12 seconds. A longer observation window can extend the interruption.

**4 of 5 cells checked** counts the starting primary and completed attempts. When there are no more candidates, the app keeps watching for untested entries. It can try a newly available cell after two qualifying observations, even if that cell appeared later. This can briefly interrupt data. A neighbour reading with missing signal strength can be filled in by an active secondary carrier on the same PCI and EARFCN. The same cell counts only once per scan.

The search stops when it reaches the target or finishes every entry. A later drop in carrier count does not restart it. **Search again** starts a fresh pass. Normally a service restart, configuration change or change of active timed list can also start a pass. The [upgrade pause](#install) takes precedence.

The daemon reads [`AT+QCAINFO`](https://www.quectel.com/content/uploads/2024/05/Quectel_RG50xQRM5xxQ_Series_AT_Commands_Manual_V1.2.pdf#page=110) during regular LTE checks while the page is open and for up to a minute afterward. With a manual target and a managed lock, those checks continue while the page is closed. While waiting for a reading, LuCI keeps the selected minimum visible and pauses the live comparison.

### Reading the Cells table

**Available** means the modem can hear that cell. The CA column reports what the app has observed with that cell as the primary on the same AT port since boot. Seeing a cell as a secondary alone does not establish which CA combinations it can use as a primary.

With a 4CA target, **Best 3CA** means the best confirmed reading so far was three carriers. **4CA seen** records a previous match, even if the live count has since dropped. **Single carrier only** means no active secondary was observed during the checks. Untested alternatives are marked **Not checked yet**. The latest trial result can also explain a failed lock, missing CA reading or unsuccessful data check. Trial counts enter the history only when the data check passes.

[The mobile network controls secondary carrier activation](https://forums.quectel.com/t/how-can-i-force-my-network-to-carrier-aggregation-mode/9800). The app cannot guarantee an exact count or keep CA permanently active. Four listed cells do not guarantee four simultaneous LTE carriers.

## Install

**Version 0.9.2 upgrades the separate CA app from v0.9.1.** The package is `auto-pci-cell-ca`. It has its own LuCI page, service, settings, history and saved lock. Installation leaves `auto-pci-cell` and its settings in place. Fresh installs start with automatic locking off and an empty list.

**Upgrading with a manual CA target** keeps your settings and pauses new CA trials. Monitoring and recovery from signal loss continue. If the live carrier count falls below the target, choose **Search again** when a brief interruption is acceptable. Rebooting the router also clears the upgrade pause. Restarting the service alone leaves the pause in place.

Ordinary PCI priority changes on a healthy LTE connection wait one configured probe interval after an upgrade (five minutes by default). This covers an unlocked modem or an unlisted primary. Normal priority changes can briefly interrupt data when they resume.

**Upgrading a saved lock.** Older releases stored no modem identity. Upgrade with the original modem connected. With automatic locking enabled, the app can associate an older backup with a modem currently locked to a listed cell. Otherwise the app shows **Saved lock needs confirmation**. Only after checking that the original modem and AT port are selected, run `/usr/sbin/auto-pci-ca bind-backup` on the router. This associates the backup without changing the lock.

On APK-based NoobWRT or OpenWrt, download [auto-pci-cell-ca-0.9.2-r1.apk](https://github.com/chathuwa/PCI-Cell-Lock-With-CA/releases/download/v0.9.2/auto-pci-cell-ca-0.9.2-r1.apk) and [SHA256SUMS](https://github.com/chathuwa/PCI-Cell-Lock-With-CA/releases/download/v0.9.2/SHA256SUMS). Copy both files to `/tmp`, verify the checksum and install the unsigned package.

    cd /tmp
    sha256sum -c SHA256SUMS && apk add --allow-untrusted /tmp/auto-pci-cell-ca-0.9.2-r1.apk

On MyWRT, [build the IPK](#build) and install it with opkg.

    opkg install /tmp/auto-pci-cell-ca_0.9.2-1_all.ipk

Log out of LuCI and back in. Open **Services → Auto Pci Cell with CA**, refresh the page and check for **LuCI v0.9.2** in the footer. On a fresh install, add your cells and order them by preference.

### Switching between apps

Keep both apps installed, but enable automatic locking in only one at a time. Turn off the current app in LuCI, choose **Save & Apply** and wait for it to finish releasing the lock before enabling the other app. The CA app pauses modem polling and lock changes while the original app is enabled or has a pending release. It resumes automatically when the original app finishes.

**If you installed CA v0.6.0 or v0.6.1**, those builds used the original package name. Installing v0.9.2 leaves that older build in place, so you may see two entries called **Auto Pci Cell with CA**. The older page ends in `/auto-pci-cell` and the new one ends in `/auto-pci-cell-ca`. Settings are separate and are not copied automatically.

To restore the original app in that case, back up `/etc/config/auto-pci-cell`, disable locking on the older page and wait until `/etc/auto-pci-cell/original` is gone. Then replace the older package with your original Auto Pci Cell build, such as [v0.5.0](dist/auto-pci-cell-0.5.0-r1.apk). Check the cell list before enabling it. If you already have the original app, leave it installed.

### Firmware lock and removal

MyWRT has its own PCI Lock. While it is on, this app pauses lock changes. To give this app control, turn off the firmware lock.

    uci set pcilock.cfg.enabled=0
    uci commit pcilock
    /etc/init.d/pcilock disable

To remove the CA app, turn it off while the modem is reachable and idle. Allow the selected restore, keep or clear action to finish. Then use `opkg remove auto-pci-cell-ca` or `apk del auto-pci-cell-ca`. If removal reports a failed release, keep both `/etc/auto-pci-cell-ca/original` and `/etc/auto-pci-cell-ca/original.modem`. If the package was removed, reinstall it so it can finish the release. Retry removal once the modem is available.

## Trying better cells

In **Auto**, the app reads the modem's neighbour list, and if a better cell shows there twice it moves to it. It can also try a better cell at the interval you set, 5 minutes by default. A failed try drops the internet until the modem is back on the current cell, so these tries can be turned off or limited to set times. Moving away from a lost cell and moving back through the neighbour list still work at any time.

## Limits

An incoming SMS cannot be seen until it has arrived. SIP calls are seen only when they go through the SIM or the phone daemon. Network handovers can still interrupt a call. Cell selection uses radio signal, so an internet outage alone does not trigger a move to another cell.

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
