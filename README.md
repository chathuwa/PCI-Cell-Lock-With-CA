# Auto Pci Cell with CA

Monitor the current LTE cell, signal and carrier aggregation on a Quectel modem. **Manual switching is the default in v0.9.3.** You can watch for 4CA without changing the current PCI lock, then choose **Start search** when you are ready to try other primary cells.

Designed for the Arcadyan AW1000 with a Quectel RG500Q-EA. The app supports the ubus AT daemon on NoobWRT and MyWRT, ModemManager through `mmcli`, the 5G Modem and QModem AT helpers, and direct serial access through `sms_tool`.

## Monitor the current cell and 4CA

1. [Install the package](#install) and open **Services → Auto Pci Cell with CA**.
2. Under **Settings → General**, select **Turn on**, set **Switching mode** to **Manual search only** and set **LTE carrier aggregation target** to **4CA**. Choose **Save & Apply**.
3. Check **Network** and **Carrier aggregation (LTE)**. You can close LuCI and leave monitoring running.

No cell list or existing lock is required for monitoring. In manual mode (`switch_mode=manual`), the app follows the serving cell even if the modem is unlocked or the cell is outside your list. A low carrier count, weak signal, loss of service or a network handover will not make the app set, repair or clear a PCI lock. A previously requested trial can still finish restoring the lock it replaced.

**Changing the primary cell can interrupt WAN access and PassWall connections several times during a search.** Only [start a search](#start-a-search) when a brief outage is acceptable. The app leaves network interface settings, PassWall settings, 5G locks, band preferences and network mode unchanged.

**Turning the app off or removing it can change the lock.** If the app has a saved original lock, it follows the configured action to restore, keep or clear the lock. To keep monitoring without automatic changes, leave the app on in manual mode.

## Cells and saved locks

Each list holds up to five PCI and EARFCN pairs. **Add to main list** saves the form and stages the new cell. Choose **Save & Apply** to activate changes. Disabled rows still count toward the limit, even while a timed list is active.

Before changing a lock, the app saves the original for the configured off action. Each trial also records the lock in effect immediately before that attempt. If it cannot read or save the original, it leaves the modem unchanged.

New lock backups include a local modem fingerprint in `/etc/auto-pci-cell-ca/original.modem`. The app hashes the identifier returned by `AT+CGSN` and stores only the hash in a root-only file. If it cannot verify the modem, it leaves the backup and lock in place. When a call delays a CA rollback, the app checks modem identity, port and the current lock again. If the lock changed to a different cell, it pauses. Verify the lock before restarting the service.

Each timed list has its own switch. Times use the router clock and can cross midnight. Start and end must differ. The start is included and the end is excluded. If several lists overlap, the first one wins.

While **Turn on** is unchecked, the app skips modem polling unless a lock action is pending or the status page was viewed in the last minute. When polling pauses, the page clears old radio details. **Last signal reading** shows when the modem last returned a valid measurement.

## Network

Open **Services → Auto Pci Cell with CA**. The **Network** panel shows the serving operator, its numeric network code (MCC-MNC), and the current technology and bands. For example, `4G+ | B1 + B40 / B7 / B3` means B1 is the primary and B40, B7 and B3 are active secondary carriers. Two different frequencies can share a band, so `B1 + B3 / B1` is a valid three-carrier reading. Only live active carriers appear here. While CA is being checked, the panel shows the serving band alone. The CA table below explains the current reading and the search target.

**Signal level** uses RSRP. Four bars mean excellent (−80 dBm or stronger), three mean good (−90 to below −80), two mean fair (−100 to below −90) and one means weak (below −100). These [approximate strength ranges](https://wiki.teltonika-networks.com/view/Mobile_Signal_Strength_Recommendations) do not predict speed or change the lock threshold. RSRQ measures signal quality, SINR compares the signal to interference and noise, and LTE RSSI measures total received power. A dash means a measurement is missing or invalid.

On 5G NSA the LTE anchor and the 5G signal have separate readings. On 5G SA the panel shows NR measurements alone. The app follows the [Quectel RG50xQ manual, sections 5.19 and 5.20](https://www.quectel.com/content/uploads/2024/05/Quectel_RG50xQRM5xxQ_Series_AT_Commands_Manual_V1.2.pdf#page=103) and converts the LTE `AT+QENG` SINR index to dB using `2 × index − 20`. NR SINR already uses dB.

While the status page is being monitored, the app reads the registered operator with `AT+QSPN`. If needed it tries `AT+COPS?` on the next update. Names are cached in memory for five minutes per AT port and network code. If a usable name is missing, the numeric code stays visible. Neither query changes network selection or modem settings.

### Check the mobile connection

Choose **Test internet** in the Network panel to queue a check on the mobile interface. The button appears with write access and an active mobile connection, including while **Turn on** is unchecked. It is hidden during switching and lock conflicts. This test never starts a cell search or changes the lock, network interfaces or PassWall settings.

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

**Retrying** means the app could not verify the current reading. Regular checks allow a three-second AT timeout and retry once after a second. Cell trials repeat checks within their observation window. If the modem is busy, the reply is incomplete or the primary changes, the page explains what happened. A **Last confirmed** count shows when a recent reading was verified on the same primary. The app keeps this summary in memory for up to 45 seconds. Only fresh readings can confirm a target or qualify a cell for a trial.

Incomplete serving-cell reports and invalid LTE signal values such as `-32768` do not count as loss of service. Serial helpers need to return complete radio replies, including the final `OK`. Older helpers that suppress this marker in raw mode can leave the app waiting for a valid reading.

If **Retrying** persists, use **Test the port** and check the modem's `AT+QCAINFO` response. When [QModem uses its shared AT daemon](https://github.com/FUjr/QModem/blob/main/docs/rpcd-at-daemon-userguide.md) for the selected port, the app uses that queue too. The app leaves QModem settings unchanged.

### Start a search

1. Keep **Manual search only** selected. Add at least one alternative PCI and EARFCN pair to the active list and put the entries in order of preference.
2. Choose a minimum of **2CA**, **3CA** or **4CA**. A 4CA connection meets a 3CA target. **Auto** has no minimum. The target and the switching mode are separate settings.
3. Under **Timing**, set the interval and any permitted hours. Choose **Save & Apply**. Manual searches do not require **Try better cells**.
4. When a live LTE reading is below the selected minimum, choose **Start search** under **Carrier aggregation (LTE)** and confirm one pass. For example, you can start a search at **3CA active** with a **4CA** target. If the reading is missing, wait for a fresh one.

The app skips the starting primary and tries each eligible listed alternative at most once. It prefers entries that previously reached the target, then follows the list order. A candidate needs two qualifying observations with sufficient signal. An active secondary can supply missing neighbour signal data for the same PCI and EARFCN. The same cell counts only once per scan. By default the scans are 30 seconds apart and successive trials start at least five minutes apart. Scheduled hours, calls, SMS activity, the grace period and an unreadable call state can delay a trial.

The app keeps a new primary lock only when the modem reaches the minimum and the mobile data check succeeds. Otherwise it restores the previous lock before trying another entry. If the modem was unlocked, the app restores that unlocked state and the network chooses the serving cell. This may be a different cell from the one you started on. Check **Recent switches** for each result.

Under **Timing**, **CA observation time** sets how long to watch for the target and working data after connecting to a trial cell (5–120 seconds). Leaving it blank uses the trial connection timeout, which defaults to 12 seconds. A longer observation window can extend the interruption.

The pass ends when the target is reached or there are no more eligible alternatives. A cell appearing later or a drop in carrier count does not start another pass. Use **Start search** again when ready. Reloading the service or interrupting the pass cancels the remaining attempts. The app still finishes a pending rollback once it can safely restore the previous lock.

The daemon reads [`AT+QCAINFO`](https://www.quectel.com/content/uploads/2024/05/Quectel_RG50xQRM5xxQ_Series_AT_Commands_Manual_V1.2.pdf#page=110) during regular LTE checks. With monitoring enabled and a numeric CA target, these checks continue with the page closed, including on an unlocked modem in manual mode.

### Reading the Cells table

**Available** means the modem can hear that cell. A cell that first appears after a manual pass can show **Available** and **Not checked yet** together. It can be tested on your next pass. The CA column reports what the app has observed with that cell as the primary on the same AT port since boot. Seeing a cell as a secondary alone does not establish which CA combinations it can use as a primary.

With a 4CA target, **Best 3CA** means the best confirmed reading so far was three carriers. **4CA seen** records a previous match, even if the live count has since dropped. **Single carrier only** means no active secondary was observed during the checks. Untested alternatives are marked **Not checked yet**. The latest trial result can also explain a failed lock, missing CA reading or unsuccessful data check. Trial counts enter the history only when the data check passes.

[The mobile network controls secondary carrier activation](https://forums.quectel.com/t/how-can-i-force-my-network-to-carrier-aggregation-mode/9800). The app cannot guarantee an exact count or keep CA permanently active. Four listed cells do not guarantee four simultaneous LTE carriers.

## Install

**Version 0.9.3 upgrades the separate CA app from v0.9.2.** The package is `auto-pci-cell-ca`. It has its own LuCI page, service, settings, history and saved lock. Installation leaves `auto-pci-cell` and its settings in place.

**Fresh installs** start with **Turn on** unchecked, **Manual search only**, a **4CA** target, **Try better cells** unchecked and an empty list.

**Upgrading from v0.9.2** keeps your existing settings and cell lists. Older configurations lack `switch_mode`, so the app uses **Manual search only** even when the old `probe` value is `1`. This default survives reboots. If the app was on, it resumes monitoring. To restore automatic switching, explicitly select [Automatic cell management](#automatic-cell-management).

If upgrading an older backup that lacks a modem identity, connect the original modem first. If the app shows **Saved lock needs confirmation**, verify the original modem and AT port before running `/usr/sbin/auto-pci-ca bind-backup` on the router. This associates the backup without changing the lock.

On APK-based NoobWRT or OpenWrt, download [auto-pci-cell-ca-0.9.3-r1.apk](https://github.com/chathuwa/PCI-Cell-Lock-With-CA/releases/download/v0.9.3/auto-pci-cell-ca-0.9.3-r1.apk) and [SHA256SUMS](https://github.com/chathuwa/PCI-Cell-Lock-With-CA/releases/download/v0.9.3/SHA256SUMS). Copy both files to `/tmp`, verify the checksum and install the unsigned package.

    cd /tmp
    sha256sum -c SHA256SUMS && apk add --allow-untrusted /tmp/auto-pci-cell-ca-0.9.3-r1.apk

On MyWRT, [build the IPK](#build) and install it with opkg.

    opkg install /tmp/auto-pci-cell-ca_0.9.3-1_all.ipk

Log out of LuCI and back in. Open **Services → Auto Pci Cell with CA**, refresh the page and check for **LuCI v0.9.3** in the footer. Follow [Monitor the current cell and 4CA](#monitor-the-current-cell-and-4ca) to get started.

### Switching between apps

Both apps can stay installed. Run only one at a time. Turn off the current app in LuCI, choose **Save & Apply** and wait for it to finish releasing the lock before enabling the other app. The CA app pauses modem polling and lock changes while the original app is enabled or has a pending release. It resumes automatically when the original app finishes.

**If you installed CA v0.6.0 or v0.6.1**, those builds used the original package name. Installing v0.9.3 leaves that older build in place, so you may see two entries called **Auto Pci Cell with CA**. The older page ends in `/auto-pci-cell` and the new one ends in `/auto-pci-cell-ca`. Settings are separate and are not copied automatically.

To restore the original app in that case, back up `/etc/config/auto-pci-cell`, disable locking on the older page and wait until `/etc/auto-pci-cell/original` is gone. Then replace the older package with your original Auto Pci Cell build, such as [v0.5.0](dist/auto-pci-cell-0.5.0-r1.apk). Check the cell list before enabling it. If you already have the original app, leave it installed.

### Firmware lock and removal

MyWRT has its own PCI Lock. While it is on, this app pauses lock changes. To give this app control, turn off the firmware lock.

    uci set pcilock.cfg.enabled=0
    uci commit pcilock
    /etc/init.d/pcilock disable

To remove the CA app, turn it off while the modem is reachable and idle. Allow the selected restore, keep or clear action to finish. Then use `opkg remove auto-pci-cell-ca` or `apk del auto-pci-cell-ca`. If removal reports a failed release, keep both `/etc/auto-pci-cell-ca/original` and `/etc/auto-pci-cell-ca/original.modem`. If the package was removed, reinstall it so it can finish the release. Retry removal once the modem is available.

## Automatic cell management

Select **Settings → General → Switching mode → Automatic cell management** (`switch_mode=auto`) only if you want the app to manage the 4G lock without waiting for a button press. Review your active list and **Timing** settings before choosing **Save & Apply**. Automatic changes may interrupt the WAN and PassWall.

The app can apply or repair a listed lock, move to a higher-priority neighbour after two observations, and recover from persistent signal loss. It can prefer listed primaries that previously reached a numeric CA target. With the **Auto** CA target it follows list order. If all eligible cells fail during loss recovery, it opens the lock.

**Try better cells** is a separate option under **Timing**. It defaults to off when `probe` is unset. Enabling it permits automatic trials at the configured interval and during permitted hours. With a numeric CA target, a previously untested cell that becomes available later can trigger a trial in automatic mode. Disabling this option still allows recovery from signal loss and returns to higher-priority neighbours. Choose **Manual search only** to prevent those automatic moves too.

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
