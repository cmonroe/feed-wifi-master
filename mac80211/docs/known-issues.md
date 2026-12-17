# Known Issues

This file keeps the items that have no ticket of their own: minor faults,
limits and open questions. When an item gets a Polarion ticket, the ticket
becomes its record and the entry leaves this file.

The entries are in order of severity, most severe first. Put a new entry at
its rank.

## A Late AP Swap Can Abort the Channel Switch of the Station

**Severity:** not known, possibly higher than the other entries. Seen twice
on 2026-10-09 in the work on SDG-9903, SmartOS 26.9.0.101: on an SDG-8733A
in a test that started the AP switch late, and on an SDG-8732v with patch 919
and the hostapd retry in 1 of 8 normal switches.

### What happens

- On a mesh follower, the station and the APs reserve one channel context.
  The station is ready at its switch time and waits until the APs are ready
  too (`ieee80211_vif_use_reserved_switch()`).
- If the AP countdown ends after the switch time of the station, the swap
  comes late. The uplink then already sends its beacons on the new channel,
  without a CSA element.
- `ieee80211_sta_process_chanswitch()` takes such a beacon, while
  `csa_active` is set and `waiting_bcn` is not, as an aborted switch. It
  calls `ieee80211_sta_abort_chanswitch()`, which ends in
  `drv_abort_channel_switch`.
- The APs and the radio are on the new channel, but the station keeps the old
  channel in its state, and wpa_supplicant logs no `CTRL-EVENT-CHANNEL-SWITCH`.
  On the SDG-8733A the state stayed wrong for more than 90 s. On the SDG-8732v
  the next uplink switch, back to that channel, ended it after 50 s.

### Why an AP countdown ends late

- A retune of the radio during the countdown uploads the AP beacons again and
  restarts the countdown (`mt7996_set_channel()`,
  `mt7996_mac_update_beacons()`). The return of a scan and a management frame
  on the target channel (`drv_remain_on_channel`) did this in the traces of
  SDG-9903.
- The late AP on the SDG-8732v had no trace, so its cause is not known.

### What is not known

- What the wrong state does to traffic and to later switches.
  `mesh-client-besthop.sh` scans the frequency that `wpa_cli status`
  reports; if that frequency stays old, it scans a channel without its
  uplink. Not tested.
- How often it happens in the field.

### Not reproduced on 26.11.0.101

On 2026-11-02, the SDG-8732v follower of an SDG-8712v hub, SmartOS 26.11.0.101
r37973 with patches 917 and 919 and the hostapd patch 960, followed 30 CSA
rounds of the hub's 5 GHz backhaul between channels 149 and 161 (80 MHz,
`bcn_count` 5, 50 s apart). After each round, the frequency of
`wpa_cli status` matched the channel of the station and of the APs. A ping
from the satellite to the hub every 0.5 s lost none of 3282 packets. Without a
late swap, the effect of the wrong state could not be measured.

## A Second Channel Switch Can Free a Context That a Link Still Uses

**Severity:** low. Since patch 919
(`patches/subsys/919-smartrg-wifi-mac80211-keep-the-radio-index-of-a-replaced-chanctx.patch`),
no known sequence on a SmartOS model reaches this state. Found in the
analysis of SDG-9903, 2026-10-09, from the source and from the kernel log of
one test. No trace shows the path.

### What happens

- `ieee80211_vif_use_reserved_switch()` in `net/mac80211/chan.c` counts a
  link of the old context as reserved when the link has any reservation. The
  reservation can belong to another replacement context.
- The replacement then looks complete too early. mac80211 can free the old
  context while a link and the driver still use it.
- On an SDG-8732v without patch 919, a second uplink channel switch during an
  open AP channel switch reached this state. The kernel logged WARNs in
  `ieee80211_recalc_chanctx_chantype()` and in
  `ieee80211_link_use_reserved_reassign()` (err -22), then in the driver
  calls, and the station dropped the backhaul.

### Why it stays open

Two upstream patches by Zhiling Zou, posted to linux-wireless on 2026-08-03,
fix the count and the free. Both carry `Fixes: 5bcae31d9cb1 ("mac80211:
implement multi-vif in-place reservations")` and `Cc: stable`:

- "wifi: mac80211: count only matching reservations in reserved switch"
- "wifi: mac80211: keep paired old chanctx alive"

On 2026-10-09 the list archive showed no review and no note that either one
was applied, and backports 7.2 has neither. A local copy of an unreviewed
patch can differ from the version that lands, and patch 919 removes the only
known way to reach the state on SmartOS.

### If it is fixed later

At the next mac80211 update, check whether the backports version carries both
patches. If upstream applies them before that update, add them to
`patches/subsys/`. When both are in, remove this entry.

## A Retry of the First Management Frame Is Dropped as a Duplicate

**Severity:** low. The station sends its request again after about 0.1 s,
and the roam completes. Seen once in the tests of SDG-9913 on 2026-10-12, on
an SDG-8733A with SmartOS 26.11.0.101. The cause comes from the source and
from that one capture.

### What happens

- `__sta_info_alloc()` sets `last_seq_ctrl[]` to 0xffff for the 16 TIDs. The
  array has one more entry, for management frames and for data frames without
  QoS (`seqno_idx = IEEE80211_NUM_TIDS` in `ieee80211_parse_qos()`). That
  entry stays 0.
- `ieee80211_rx_h_check_dup()` drops a frame with the retry bit whose
  sequence control field equals the stored value.
- So on a new station entry, a retry with sequence number 0 counts as a
  duplicate when the AP did not receive the first transmission. The radio
  acknowledges the frame, and mac80211 drops it.
- hostapd makes a new station entry at each authentication and at each FT
  request over the DS. In the captures, wpa_supplicant on mt76 started its
  management frames to a new AP with sequence number 0.
- The case was an FT over the DS with PMF. The capture had the Reassociation
  Request three times, with sequence number 0, two of them with the retry
  bit, and an ACK. hostapd logged nothing. After 110 ms the station sent the
  request with sequence number 1, and the answer came in 4 ms.

### What is not known

- The duplicate counter of that station entry (`rx_stats.num_duplicates`). It
  was not read.
- Whether other clients start with sequence number 0.

### If it is fixed later

The loop in `__sta_info_alloc()` must cover all entries of the array. The
upstream kernel had the same lines on 2026-10-12, so the fix belongs
upstream first.

## A Hidden Beacon Entry Keeps a Reference for Each Nontransmitted Entry

**Severity:** low, a memory leak in a rare case. Found in the code of
backports 7.2 on 2026-10-19, in the review of patch 923. Not seen on a unit.

### What happens

- cfg80211 puts the entry with the SSID of a hidden BSS into the group of
  the beacon entry without the SSID (`hidden_beacon_bss`). `bss_ref_get()`
  and `bss_ref_put()` count each reference of a member on the beacon entry
  too.
- When cfg80211 makes a nontransmitted entry of a multi-BSSID set,
  `__cfg80211_bss_update()` calls `bss_ref_get()` on the transmitter. If the
  transmitter is a member of a hidden group, this call also counts on the
  beacon entry.
- `bss_ref_put()` of the nontransmitted entry gives its reference back to
  the transmitter only. So the beacon entry keeps one reference for each
  nontransmitted entry that cfg80211 made, and it is not freed when it
  expires.
- `cfg80211_combine_bsses()` adds the full refcount of a member, the
  references of its nontransmitted entries included, with the same result.
- The case needs a multi-BSSID AP whose transmitted BSS has a hidden SSID,
  and a station that knows that SSID.

### If it is fixed later

The release of a nontransmitted entry must also release the count on the
hidden beacon entry of its transmitter. The upstream kernel has the same
code, so the fix belongs upstream first. Patch 923 moves only the share that
the beacon entry mirrors, so it does not depend on this fix.

The comment in `cfg80211_regroup_hidden_bss()` of patch 923 is inexact. It
says that the beacon entry does not mirror the references that the
nontransmitted entries of the member hold on it. The beacon entry does mirror
one count for each nontransmitted entry: the count of the `bss_ref_get()` at
its creation. The regroup leaves that count on the old beacon entry; this is
the leak above. The regroup computes the share correctly. When the fix comes,
correct the comment too.

## A Radar of the Background Chain Can Race a Station Write of the DFS State

**Severity:** minor. Found from code analysis on 2026-12-15 in the review of
the SDG-13447 patches; not seen on a unit.

### What happens

- A radar on the background chain comes without the wiphy mutex.
  `cfg80211_background_radar_record()` writes `NL80211_DFS_UNAVAILABLE`
  through `cfg80211_set_dfs_state()` under `background_cac_lock` only.
- The station paths write the DFS state under the wiphy mutex, and they do
  not take `background_cac_lock`. `cfg80211_set_dfs_sta_available()` of
  patch 912 reads the state, writes `NL80211_DFS_AVAILABLE`, and then writes
  `dfs_sta_available`, in separate steps.
- If the radar write comes between these steps, the station write can put
  `NL80211_DFS_AVAILABLE` over the radar, or leave `dfs_sta_available` set on
  a channel that the radar made unavailable. A station mark at the
  association or at an abort that comes after the radar also puts
  `NL80211_DFS_AVAILABLE` over it, because these marks end a non-occupancy
  period. The mark at the start of a switch skips an unavailable channel,
  but it reads the state and writes it in separate steps too, so a radar
  between its read and its write is also overwritten.
- The downgrade writers read and write in separate steps as well:
  `cfg80211_sta_mark_usable()` and the usable branch of
  `cfg80211_sta_update_dfs_state()`. A radar between the read and the write
  is overwritten with `NL80211_DFS_USABLE`, so the channel loses its
  non-occupancy period.
- A second writer also runs without the wiphy mutex.
  `cfg80211_dfs_channels_update_work()` in `net/wireless/mlme.c` holds only
  RTNL when it ends a non-occupancy period or a pre-CAC expiry, and it
  writes `dfs_state` and `dfs_sta_available`. Its wiphy guard covers only
  the check in `cfg80211_any_wiphy_oper_chan()`, not the write. So such a
  write can also come between the steps of
  `cfg80211_set_dfs_sta_available()`.
- The race on `dfs_state` itself is older than `dfs_sta_available`: each
  station write of `dfs_state` under the wiphy mutex has it. Patch 912 adds
  the second field to the same race.
- A `dfs_sta_available` that stays set on a channel that is not available is
  harmless. The station downgrade and `cfg80211_set_dfs_sta_available()`
  read the field only on an available channel, and each write of
  `NL80211_DFS_AVAILABLE` writes the field again.
- The case needs a radar on the background chain, or the end of a
  non-occupancy period or of a pre-CAC expiry, on a channel that a station
  link confirms at the same moment. The downgrade case needs such a radar
  on a channel that a station leaves, or whose switch it gives up, at the
  same moment.
- The window of each case is a few instructions between a read and a
  write, so the entry stays minor although the downgrade case can end a
  non-occupancy period.

### If it is fixed later

Each station read and write of `dfs_state` and `dfs_sta_available` on a
channel that the background chain can mark must hold `background_cac_lock`
for the read and the write together, or the radar report must move under
the wiphy mutex. `background_cac_lock` and
`cfg80211_background_radar_record()` come from patch 925, and the station
writers come from patch 912, so both options change local patches.

## A Failed Retarget Leaves an Unconfirmed Target Covered for a Moment

**Severity:** minor. Found from code analysis on 2026-12-17 in the review of
the SDG-13447 patches; not seen on a unit.

### What happens

- In an MLO switch, `ieee80211_sta_csa_wait_other_link()` can retarget a
  link that already moved to the target and waits for the first beacon
  there. `ieee80211_sta_csa_retarget()` then aborts the switch and starts
  a new one under the same wiphy lock. Of the mt76 drivers built for
  cascade, only mt7996 has `abort_channel_switch`, so only mt7996 gets
  there.
- The abort calls `cfg80211_sta_csa_release()`. It returns the target to
  usable, sends hostapd a usable event for each 20 MHz channel that the
  station made available, and clears `csa_chandef`. The abort does not
  mark the channel, because no beacon confirmed the target.
- `ieee80211_sta_csa_start()` of the new switch sets `csa_chandef` again,
  so the link normally stops covering the target before the lock drops.
- If that start fails, `ieee80211_sta_csa_links_gone()` queues the removal
  of the link, without delay. Until the removal runs, the link is on the
  target with a channel context and without `csa_chandef`. So
  `cfg80211_dfs_sta_covered()` reports the target as covered, although
  the AP of the station did not confirm it.
- An AP that starts on the target in that time gets no CAC:
  `nl80211_start_ap()` calls `cfg80211_set_dfs_concurrent()`, which marks
  the covered target available before the check of the beaconing. The
  radar detection skip of patch 912 in `_ieee80211_link_use_channel()`
  also applies, so the AP runs without radar detection.

### Why it is minor

The case needs an mt7996 station MLD whose retarget fails, and an AP start
on the target before the queued removal of the link runs.

### If it is fixed later

A link that waits for the first beacon after an abort must not count as
covering its channel. For example, the abort can keep `csa_chandef` set,
so that `cfg80211_dfs_sta_present()` skips the link until the removal or
the first beacon.

## The Satellite APs Stop at a Channel Switch to a DFS Target

**Severity:** minor, a limit. Found from code analysis on 2026-12-15 in the
work on SDG-13447. Measured on 2026-12-16 and 2026-12-17 on mt7915 and
mt7996 satellites; the abort path is not measured.

### What happens

- On a mesh satellite, the station link follows a channel switch of its
  uplink. If the AP channel on the target spans a DFS channel, hostapd patch
  `968-smartrg-hostapd-retry-the-follow-CSA-and-stop-the-APs-for-a-DFS-target.patch`
  stops the APs of the radio at the start of the switch
  (`freq_info_spans_dfs()` in the `apsta_state` handler of `hostapd.uc`).
  The APs do not switch with the station, on any driver.
- Patch 912 marks the target available at the start of the switch, because
  the uplink announced it. The uplink can still run a CAC of the target
  after the countdown, and it beacons there only after that CAC.
- If the uplink beacons on the target at once, the station ends its switch
  at the first beacon. wpa_supplicant reports the end, and `apsta_state`
  starts the APs on the target without a CAC. The APs are off for the
  countdown and the time to that beacon: 1.0 s on an SDG-8632 (mt7915)
  satellite with the image of 2026-12-17, and 1.0 s on an SDG-8733v
  (mt7996) satellite with an image of 2026-12-16, one run each. Both
  images report build 27.2.0.101 and have the same hostapd; the cfg80211
  of 2026-12-16 lacks the abort guard and the log fix of patch 912.
- If the uplink runs a CAC on the target, it sends no beacon. So the station
  does not end the switch, and hostapd starts no AP. The station loses its
  link instead: wpa_supplicant reports a disconnect with reason 4. Until the
  uplink beacons again, each new authentication fails with "AP is in CSA
  process" or times out. The station leave returns the target to usable
  (`cfg80211_sta_csa_release()` and the downgrade of patch 912).
- A station leave in the countdown also returns the target to usable. An
  SDG-8632 (mt7915) station lost its link in the countdown of a switch to
  an available target, in 3 of 3 runs on 2026-12-17, and nl80211 reported
  the downgrade of each 20 MHz channel of the target within 2 ms of
  the disconnect. SDG-14282 records the cause of that link loss.
- The mesh client of intellifi then goes from UP to REVERSION
  (`enter_reversion()` in `mesh-client-machine.sh`), and
  `mesh-client-topology.sh MESH` stops all APs of the satellite, on each
  band. After the uplink CAC, the station joins the uplink again. MESH_UP
  calls `enter_up()`, and `mesh-client-topology.sh UP` restarts the radios
  with `/sbin/wifi`. hostapd then starts the APs on the target without a
  CAC, because patch 912 marks the target available at the association.
  From the code, `cfg80211_set_dfs_concurrent()` in `nl80211_start_ap()`
  and the radar detection skip of patch 912 in
  `_ieee80211_link_use_channel()` start the APs without radar detection.
- An SDG-8632 (mt7915) and an SDG-8733v (mt7996) satellite of an SDG-8733v
  controller, build 27.2.0.101 of 2026-12-16, took this path in 3 of 3
  runs each. The uplink ran a CAC of 60 s on 5260 MHz. From the start of
  the switch on the satellite, hostapd stopped the APs at +1 ms, and the
  link of the first 5 GHz AP went down at +20 ms. The station lost its
  link at +3 s to +11 s, and intellifi stopped the APs of the other bands
  at +10 s to +17 s. The station joined again at +63 s to +67 s, and the
  5 GHz AP started at +79 s to +89 s. No satellite AP sent on the target
  during the uplink CAC.
- So the satellite loses its mesh link for about 60 s, and the last of
  its APs is back at +97 s to +104 s.
- If mac80211 aborts the switch of the station, for example when the
  uplink withdraws its CSA, no event reaches hostapd. The APs then stay
  stopped until the audit of intellifi (`mesh-client-auditaps.sh`) finds
  them down twice and restarts wifi. The audit runs every 30 s, and its
  first run after the mesh comes up waits 90 s. Only mt7996 aborts:
  mt7915 has no `abort_channel_switch`, so its switch runs on and ends in
  a disconnect.
- From the start of the switch until the station ends or loses its link,
  the target is available on the satellite. An AP start from another path
  in that time, for example a wifi reload, starts on the target without a
  CAC.

### Why it stays open

At the start of the switch, the satellite cannot tell whether the uplink
runs a CAC on the target. So the hold also costs the countdown when the
uplink beacons at once. A mark at the first beacon instead of the hold
changes the DFS state that the drivers read in the switch: mt7915 and
mt7996 then program the target with the DFS switch reason, and mt7996
ends the CAC of a local AP in the driver while mac80211 still runs it.

### If it is changed later

A shorter stop needs the uplink to tell the satellite that it beacons on
the target at once, or a driver that reads the DFS state again after the
first beacon. Either one must keep the APs silent during a CAC of the
uplink.

## The Satellite APs Wait for the End of a Non-Occupancy Period After a Switch

**Severity:** minor, a limit. Found from code analysis on 2026-12-17 in the
work on SDG-13447; not seen on a unit.

- The trigger is a local radar on the satellite, on a channel that its
  uplink then announces as the target of a channel switch, less than the
  non-occupancy period (30 min) before that switch.
- Patch 912 marks the target available at the start of the switch, but it
  skips a channel in its non-occupancy period
  (`cfg80211_sta_mark_available()`), because the announcement is no proof
  that the radar there ended. No later mark comes: the station ends the
  switch at the first beacon (`ieee80211_chswitch_post_beacon()`), and that
  path marks nothing. So the channel stays unavailable while the station
  operates there.
- At the end of the switch, `apsta_state` starts the APs on the target.
  `uc_hostapd_iface_start()` finds the CAC required and the channel not
  available, so it disables the interface and enables it again.
  `hostapd_handle_dfs()` then finds an unavailable channel, and on a radio
  with `channel_follow` it parks the APs without a channel of their own.
  The APs start at the end of the non-occupancy period, or at a new
  channel from the station.
- The mark at the association ends a non-occupancy period, because the AP
  still operates on the channel. If a wifi restart, for example from the
  audit of intellifi, makes the station associate again, that mark frees
  the channel. This recovery is not checked on a unit.
- Options:
  - Mark the target at the first beacon on it and let that mark end a
    non-occupancy period. The first beacon is the same proof as an
    association. mt7996 ends the CAC of a local AP in the driver when the
    state becomes available, so the mark must come after the APs stopped;
    the hold of patch 968 gives that order.
  - Accept the limit, because it needs a local radar on the target in the
    30 min before the switch.
