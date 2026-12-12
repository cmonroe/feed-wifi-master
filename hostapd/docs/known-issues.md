# Known Issues

This file keeps the items that have no ticket of their own: minor faults,
limits and open questions. When an item gets a Polarion ticket, the ticket
becomes its record and the entry leaves this file.

The entries are in order of severity, most severe first. Put a new entry at
its rank.

## A Concurrent Scan Makes the Reconnect to an Expired BSS Entry Fail

**Severity:** low. One connection attempt fails, and wpa_supplicant ignores
the BSS for 10 s. Seen once in six runs on 2026-10-20, in the tests of
SDG-10080, on an SDG-8732v satellite with SmartOS 26.11.0.101 r36846.

### What happens

- When cfg80211 has no current entry for the BSS, the authentication gets
  ENOENT. `wpa_driver_nl80211_authenticate()` then starts a scan of that
  channel for the SSID, and sends the authentication again when the scan
  ends.
- It returns the result of the scan trigger. If another scan runs on the
  interface, the trigger fails, and SME counts a failed connection and puts
  the BSSID on the ignore list.
- On a satellite, the other scan is mostly the `iw ... scan freq <f> ssid`
  of `mesh-client-besthop.sh`, every 10 s.
- In the test, the satellite then joined another satellite. With only one
  parent, wpa_supplicant clears the ignore list after its next scan, which
  also refreshes the entry.
- cfg80211 has no current entry when the entry expired, or, with patch 922
  of mac80211, when a channel switch moved it. So the case comes at the first
  reconnect after a channel switch of the parent.

### If it is fixed later

When the scan trigger fails because a scan runs, keep the authentication
parameters and start the scan when the other scan ends, instead of an error
to SME. The finding comes from the hostapd source 2026.08.07 of the build;
upstream hostap was not checked.

## The First FT Between Two APs Waits for a Key Pull That Gets No Answer

**Severity:** low. The roam completes, 1 s late over the DS and 0.1 s late
over the air. Found in the tests of SDG-9913 on 2026-10-12, on a mesh of an
SDG-9000 with eight WiFi 6 and WiFi 7 satellites, WPA2 with FT-PSK, with
SmartOS 26.9.0.101 and with 26.11.0.101. Release 26.6.9.1 has the same
setting.

### What happens

- `servicevlans.sh` sets `ft_psk_generate_local='0'` on each AP interface
  when roaming is on. The wifi scripts then give hostapd wildcard key holders
  (`r0kh=ff:ff:ff:ff:ff:ff *`, `r1kh=00:00:00:00:00:00 00:00:00:00:00:00`).
- At the first FT of a station to an AP, that AP has no PMK-R1.
  `wpa_ft_pull_pmk_r1()` asks the AP of the first association (the R0KH) for
  it. With a wildcard R0KH, the sequence number request and the pull go to
  the broadcast address.
- On the R0KH, `wpa_ft_rrb_oui_rx()` sets `no_defer` for a frame with a
  multicast destination. With `no_defer`, `wpa_ft_rrb_rx_pull()` drops a pull
  from a sender whose sequence number it does not know yet. The R0KH answers
  only the sequence number request.
- The target AP learns the address of the R0KH from that answer. It sends
  the pull again only when `rkh_pull_timeout` ends (1000 ms), or when the
  station repeats its request. The second pull has a unicast destination and
  gets its answer.
- Over the DS, the FT response came after 1005 to 1152 ms: 13 of 22 roams
  after a reboot of the mesh with 26.11.0.101, 11 of 22 with 26.9.0.101.
- Over the air, the first FT authentication got no answer. The station
  (wpa_supplicant) sent it again after 108 ms, and the answer came 2 to 12 ms
  later. This happened at 7 of 7 APs at their first contact with an R0KH, and
  at 0 of 7 for a second station 90 s later.
- The 1 s delay came back after a restart of hostapd on all nodes (3 of 16
  roams over the DS). By the code, the R0KH keeps the sender for
  `rkh_pos_timeout` (86400 s by default), so the same must happen after a day
  without a pull between two APs. Not measured.

### What removes it

- With `ft_psk_generate_local=1`, an AP derives the PMK-R1 of an FT-PSK
  station from the passphrase, and no pull exists. A test on the same mesh
  with 26.11.0.101 gave 79 good roams of 79, no key holder frame on the
  bridge of any AP, and FT responses over the DS within 15 ms (53 of 54; one
  took 1.5 s on the way between two APs with a wireless uplink, cause not
  known).
- hostapd uses that option only for FT-PSK. An FT-SAE station still needs
  the pull, and the wifi scripts write no key holders when the option is 1.
  So the option fits only a BSS without SAE. The default of the wifi scripts
  is such a rule (`ft_psk_local_default()` in `ap.uc`); the explicit 0 of
  `servicevlans.sh` overrides it.
- The 0 comes from the uci defaults of intellifi. OWRT-6801 set the option
  to 1 in 2021, and OWRT-7263 set it to 0 in 2023 "to better support WPA3".
  The commit gives no other reason; an FT-SAE station needs the pull, which
  fits that subject. SDG-3585 copied the 0 into
  `servicevlans.sh`. The rule of `ap.uc` now chooses the value by
  authentication type, so the explicit 0 is no longer needed.
- A fix must delete the option, not only remove the command that sets it.
  `servicevlans.sh reload` runs at each boot, and the `'0'` stays in
  `/etc/config/wireless` of each upgraded unit until the script deletes it.
- The hub copies the servicevlans config to its satellites, and
  `servicevlans.sh` on each unit writes the wireless option from it. During a rollout, an AP with 1 stores no PMK-R0, so an AP with
  0 that pulls from it gets no key, and the station falls back to a full
  association. Not checked: whether the cloud or a CDT sets the option.

### What is not known

- What a client does that does not repeat its FT request.
- How often a roam in the field is a first contact of two APs.

## An iPhone Reassociates After Most Channel Switches of Its AP

**Severity:** low. The iPhone is back within 0.3 s. Found in the client test
of SDG-9903 on 2026-10-09, with an iPhone 13 Pro on the iOS release that was
current on that date, on an SDG-8712v with SmartOS 26.9.0.101. The cause is
not known.

### What happens

- The iPhone, with its screen off, was on a 5 GHz AP with `dtim_period=3`.
  The AP followed its mesh uplink to a new channel with a channel switch
  announcement.
- After 28 of 40 switches, the iPhone sent a disassociation 0.6 to 15 s
  after the switch. Then it authenticated and associated again, and the AP
  had it back within 0.09 to 0.30 s.
- The AP received the disassociation on the new channel, so the iPhone
  followed the switch before it left.
- It happened at every count that the test used: count 4 in 8 of 11
  switches, count 3 in 13 of 20, count 2 in 3 of 5, count 1 in 4 of 4.
- A Mac on the same AP, awake, stayed connected in 24 of 25 switches.

### What is not known

- The reason code of the disassociation. hostapd logs it only at debug
  level, in `hostapd_disassoc_sta()`. On SmartOS, `hostapd_cli log_level
  DEBUG` did not send that level to the syslog.
- Whether the iPhone does the same with its screen on, with another DTIM
  period, or on an AP outside a mesh.

### If it matters later

- A capture of the management frames on a monitor interface of another unit
  on the same channel gives the reason code.
- If the reason points to the AP, for example an element that changes with
  the channel, open a ticket.

## A Radio Removal During a Channel Switch Can Restart the Radio That Switches

**Severity:** low. The radio that switches comes back after the restart.
Seen on 2026-12-04 in the tests of SDG-13949, on an SDG-8733v with SmartOS
27.2.0.101, in 1 of 4 runs with a test version of `hostapd.uc`. The switch
completed in 3 runs on 2026-12-05 with patch 956, and in 4 runs on
2026-12-10 on an SDG-8732v with the hostapd source 2026.12.03.

- On a wiphy with several radios, the removal of a radio during the channel
  switch of another radio delays that switch. A switch that takes 1.1 s
  alone took 1.8 s to 2.5 s.
- `iface_csa_check()` restarts the radio when the switch is not complete
  3 s after its start.
- The hold of patch 956 does not include a removal, because the netifd
  handler continues after `config_set` as if the radio is gone: it changes
  the antenna setting, or it reports the new state of the radio to netifd.
- netifd removes a radio at a teardown, at an antenna change, and when a
  config change leaves the radio without an AP. The case needs a channel
  change of another radio in the same commit.
- netifd also removes a radio and sets it up again when a second wireless
  commit arrives during the setup of that radio. In 3 runs on 2026-12-10,
  a second commit 0.3 s after the first one removed the 6 GHz radio during
  the switch of the 5 GHz radio. The 5 GHz switch completed, and the 6 GHz
  radio ran an ACS at its start. The path in netifd was not traced.

### If it is fixed later

Let the netifd handler wait for the end of the removal, then include the
removal in the hold.

## A Held Config Reports Its Result to Nobody

**Severity:** low. The apply fails when hostapd cannot open the phy, gets no
MAC address, or stops on an exception. Found in the review of SDG-13949 on
2026-12-05, from the code; not seen on a unit.

- `config_set` and `reload` hold the config of a radio while an AP of the
  wiphy is in a channel switch (patch 956). Each answers success when the
  hold starts.
- A timer applies the config after the switch. When that apply fails,
  hostapd logs `The held config of phy <name> failed`, and nothing else
  reads the result.
- Without the hold, a failed apply makes `config_set` return an error. The
  netifd handler then logs `HOSTAPD_START_FAILED`, turns the setup retry
  off and still reports the radio as up. So the hold loses the log line of
  netifd and the retry setting, not a teardown.
- The `reload` notification of `hostapd-auth` goes out after a held apply
  that did not fail.

### If it is fixed later

Give netifd a notification for a config that failed after `config_set`
answered, with the handling of a `config_set` that fails. The setup failure
notification of hostapd for a failed ACS or CAC does not fit: netifd tears
the radio down for it.

## The Config Hold Does Not See Each Channel Switch on the Wiphy

**Severity:** low. The worst case is the restart of a radio, as without
patch 956. Found in the reviews of SDG-13949 on 2026-12-10, from the code;
not seen on a unit.

- `phy_busy()` reads `csa_in_progress()` of each AP interface in
  `hostapd.data.config`. mac80211 refuses a new interface while any running
  interface of the wiphy is in a channel switch
  (`ieee80211_check_concurrent_iface()`), a station interface included.
- A station that follows its AP switches before the AP of its radio follows
  it. A BSS add on the wiphy in that time is not held.
- A channel switch that waits for the colour change of a partner link of an
  AP MLD has `csa_in_progress` 0 until the colour change ends.
  `hostapd_switch_channel()` returns 0 for it, and
  `uc_hostapd_iface_switch_channel()` reports false. So `hostapd.uc` takes
  the switch as refused and restarts the radio, with patch 951 after the
  BSS reload, and a config for another radio is not held in that time.
- An interface from the ubus method `config_add` is not in
  `hostapd.data.config`. No SmartOS package calls `config_add`.

### What is not known

Whether a postponed switch still starts after the restart of its radio.

### If it is fixed later

Report a postponed switch to `hostapd.uc` as a switch that runs, and let
`phy_busy()` ask the kernel for the channel switch state of each interface
of the wiphy.

## The Reload for a Removed AP MLD Does Not Wait for a Channel Switch

**Severity:** low. The worst case is a restart of the radio. Found in the
review of SDG-13949 on 2026-12-07, from the code. In four tests on an
SDG-8733v on 2026-12-08, the reload removed the link BSS of the 5 GHz radio
during the channel switch of that radio, and the switch still ended without
a restart. Three tests on an SDG-8732v on 2026-12-10, with the hostapd
source 2026.12.03, gave that result too.

- When an MLD config update removes an AP MLD, `mld_set_config()` reloads
  each radio with a BSS of that MLD (`mld_reload_interface()` with `now`),
  and then removes the netdev of the MLD.
- That reload runs at once, also while an AP of the wiphy is in a channel
  switch. The hold of patch 956 does not include it, because the BSSes of
  the MLD must be gone before their netdev goes.
- A reload during the channel switch of its own radio ends the part of a
  stopped BSS in the switch. A reload that adds a BSS fails during a
  channel switch on the wiphy, and hostapd then restarts the radio.
- If `config_set` holds a newer config for the radio at that time, the
  reload applies the older config without the BSSes of the MLD. The held
  config applies after the switch.
- The reload for a new AP MLD waits for the switch: `mld_skipped_reload()`,
  the reload for a returned link, and the reload of all radios for the
  first MLD config.

### What is not known

Which BSS lists make the reload for a removed AP MLD stop or add a BSS, and
whether netifd sends such an MLD config during a channel switch. In the
tests of 2026-12-10, the intellifi restart sent the MLD config 5 s after
the channel change, so only a channel switch from a direct `config_set`
met it.

### If it is fixed later

Hold the MLD config update as a whole during a channel switch on the wiphy:
the reloads, the removal of the netdev and the steps after it.

## Some Paths of the Config Hold Have No Test on a Unit

**Severity:** low. Left open in the tests of SDG-13949 on 2026-12-08 and
2026-12-10. A model of the hold functions with a timer of its own ran the
paths that the list marks.

- A setup that waits for a busy phy (`iface_pending_phy_wait()`) while one
  radio of the wiphy scans and another one switches its channel. With patch
  956, `phy_busy()` reports the channel switch in that case. The wait is the
  same for both; only the word in the log line at the limit of the wait
  differs. No test made a setup wait for both at a time.
- A stop of hostapd during a hold. The shutdown drops each held config
  (`config_hold_drop()`). A test on an earlier version of patch 956
  restarted wpad during a hold: no config applied late and no core file
  came, but that record is the same when the process ends before the drop.
- The limit of the hold. No test kept a channel switch open for 30 s. In
  the model, the config applied at tick 300.
- A held apply that fails or stops on an exception. In the model, hostapd
  logged the exception and the failure, and its timer stopped.
- The order of the held configs of more than two radios, and a config
  that arrives between the end of a switch and the next timer tick. Model
  only. In 3 tests on a unit, two held configs applied in the order of the
  latest call for each radio.
- A link that expires as the last BSS of a radio during a hold. No SmartOS
  layout has a radio with a link BSS only. Model only.
- A config that returns an expired link while another config of the wiphy
  waits. The internal reload of its own radio then waits behind that config
  and applies the same config a second time. Read from the code in a review
  of 2026-12-10; the second apply changes nothing. If the returned link is
  the only BSS of the radio and expires again before that second apply, the
  reload starts the radio with the BSS list of the older config. That needs
  `mld_link_remove` or the ctrl command `LINK_REMOVE`, which no SmartOS
  package calls.
- `config_remove` during a hold. It removes a radio or a BSS in hostapd and
  leaves the stored config of `config_set` in place, with and without patch
  956. It drops a held config by the name of the radio only, so a removal
  by the name of a BSS keeps the held config, and the apply of that config
  can add the BSS or the radio again. No SmartOS package calls
  `config_remove`.

## A Station MLD Can Keep One Link After a Restart of an AP MLD Link

**Severity:** low. The default settings cannot reach it: only a unit with
`intellifi.global.mlo_backhaul=1` has an AP MLD. The station keeps its
uplink on one link. Seen on 2026-12-08 in the tests of SDG-13949, with an
SDG-8733v as AP MLD and an SDG-X73-Plus as station MLD, SmartOS 27.2.0.101,
and on 2026-12-10 with an SDG-8732v on each side and the hostapd source
2026.12.03.

- A config update that changes an option of the AP MLD BSS removes and adds
  the link BSS of each radio. The station MLD then connects again.
- On 2026-12-08, after 5 of 7 such updates, the station had the 6 GHz link
  only. It still had one link 2 minutes later. On 2026-12-10, the station
  had 2 links after 14 of 14 such updates in two series; the satellite lost
  the mesh at each one and set up its radios again.
- On 2026-12-10, a restart of the 5 GHz radio of the AP for a DFS channel
  left the station with the 6 GHz link only. It kept one link through 3
  more such restarts in 6 minutes. It had 2 links after a later restart of
  that radio for an automatic channel; the test did not record whether the
  station connected anew.
- In a series of 2026-12-08, the station kept one link for 25 minutes,
  through restarts and channel switches of the 5 GHz radio of the AP. It had
  2 links again after its next new connection.
- The AP MLD had its 2 links in each case.

### What is not known

Why the station leaves out the 5 GHz link, and whether a station MLD adds a
link later without a new connection. No test looked at the station log.

## hostapd Refuses Beacon Updates During a Channel Switch

**Severity:** low. The beacons are correct after the switch. Seen on
2026-12-04 and 2026-12-05 in the tests of SDG-13949, on an SDG-8733v with
SmartOS 27.2.0.101, and on 2026-12-10 on an SDG-8732v and an SDG-8713v with
the hostapd source 2026.12.03.

- hostapd refuses a beacon update while a channel switch runs and logs
  `Cannot set beacons during CSA period` at level err.
- The hold of patch 956 delays a BSS change on another radio of the wiphy
  to the end of the switch, so that change gives no such line.
- With patch 951, one config update that changes the BSS list and the
  channel of a radio reloads the BSS list and then starts the switch. The
  beacon updates of the BSS change then come during the switch of the same
  radio. On 2026-12-05: up to 8 lines for an added or a replaced BSS, 0 to
  2 lines for a removed BSS.
- syslog-ng folds repeats of the line into one line with a count. The
  counts of 2026-12-10 include the folded repeats; the record of 2026-12-05
  does not say.
- On 2026-12-10, a replaced BSS with a channel switch gave 15 to 21 lines
  on an SDG-8732v with an AP MLD, and 3 to 5 lines on an SDG-8713v without
  one. On the SDG-8732v, a channel switch with no BSS change on its radio
  gave 10 to 13 lines, with and without patches 951 and 956.
- hostapd sets the beacon of each BSS again at the end of the switch. On
  2026-12-05, a passive scan after the switch showed the same beacon for a
  BSS added with a switch and for a BSS added without one. No scan checked
  the remaining BSSes after a BSS removal, and no scan ran on 2026-12-10.

### What is not known

Which beacon update gives the lines of a channel switch with no BSS change.
The unit had an AP MLD with a link on the radio that switched.

## Some Paths of a Channel Change With a BSS Reload Have No Test

**Severity:** low. Each path ends in code that another test ran. Left open
in the tests of SDG-13949 on 2026-12-08 and 2026-12-10.

- A channel switch that the kernel refuses after the BSS reload of patch
  951. `iface_reload_config()` then returns false, and the radio restarts
  with the new config. No test reached that return. A change to an
  automatic channel and a DFS target restart the radio before the BSS
  reload.
- A target whose primary channel has no radar and whose width includes
  radar channels, for example channel 36 at 160 MHz.
  `iface_channel_is_dfs()` reads the primary frequency only, also for a
  channel change alone. So the BSS list reloads before the switch, and the
  switch can then need a CAC.
- A changed AP MLD link BSS that is the first or the only BSS of its radio.
  No SmartOS layout has it: the link BSS of the backhaul comes after the
  primary BSS of each radio. A review of 2026-12-10 read that an update of
  such a BSS in place keeps its old link ID when the new config asks for
  another one. That read was not checked on a unit.
- A reload of a link BSS with a channel switch while the removal of another
  link of the same AP MLD runs. The tests ran the reload with a channel
  switch (3 of 3 on each date) and a config after the removal of a link
  during a channel switch (3 of 3), but not both at a time.
- A satellite on a Wi-Fi uplink whose parent reloads its BSS list and then
  switches the channel, without a fault of another origin. In 7 of 9 tests
  on 2026-12-10, on an SDG-8612 below an SDG-8713v, the AP of the satellite
  followed by CSA and reloaded its own BSS list after the switch, with no
  restart. In 2 tests the station of the satellite left its parent during
  the switch (reason 4, local), the mesh went down, and the satellite set up
  its radios again. That disconnect also comes at a channel switch with no
  BSS reload and without patches 951 and 956: in 5 of 50 switches in the
  tests of the hostapd source 2026.12.03 on 2026-12-09. Its cause is not
  known, and the tests are too few to show whether the BSS reload changes
  its rate.

## hostapd Logs a Station VLAN Error at Some Joins

**Severity:** low. No effect on the station is known. Seen in the tests of
SDG-9913 on 2026-10-11 and 2026-10-12, on each build of the tests: release
26.6.9.1 (10 lines in 156 joins on a mesh of an SDG-8733v), 26.9.0.101, and
26.11.0.101 with and without the commits of SDG-9913.

### What happens

- hostapd logs at error level `nl80211: NL80211_ATTR_STA_VLAN (addr=<station>
  ifname=<AP interface> vlan_id=0) failed: -2 (No such file or directory)`,
  and at debug level "could not bind the STA entry to vlan_id=0".
- The line comes from `ap_sta_bind_vlan()`. hostapd binds the station to its
  interface at a moment when the kernel has no entry for that station.
- In the one case that was read, the line came when the FT request of a
  station arrived over the DS, 0.3 s before its Reassociation Request. The
  station joined normally.

### What is not known

- Which other paths give the line. On 2026-10-20 the line also came at the
  removal of a station, in the same millisecond as "deauthenticated due to
  local deauth request". That was a satellite backhaul station on an
  SDG-8712v controller with 26.11.0.101.
- Whether a station with a VLAN other than 0 can lose its VLAN this way.

### If it matters later

Read the callers of `ap_sta_bind_vlan()` that run before the kernel has the
station entry.

## FT and FILS Authentication Replies Go to the MLD Address of the Client

**Severity:** low. The default settings cannot reach it. The only AP MLD is
the MLO Multi-AP AP `i56g_map` (`w56gM`) of the mesh backhaul, and its
clients are satellites. A model with `PDB_MESH_MLO_BACKHAUL=1` creates it, but
it stays off until an operator sets `intellifi.global.mlo_backhaul=1`; the
default is 0. Found from the code during the investigation of SDG-10128 on
2026-10-20. Not tested.

### What happens

- Patches 192 and 193 address the Authentication replies of open system and
  SAE to the link address that sent the request. A client of an AP MLD can
  pick a new link address for each attempt, and the driver maps the MLD
  address back to a link only while it knows the current link address.
- The FT and FILS replies do not have this fix:
  - `handle_auth_ft_finish()` sends to the `dst` that the FT code passes,
    and `wpa_ft_process_auth()` and `ft_finish_pull()` pass `sm->addr`.
    `handle_auth()` creates the WPA state machine with `sta->addr`, which
    is the MLD address of such a client.
  - `handle_auth_fils_finish()` sends to `sta->addr`.
- So an FT or FILS reply to a client that changed its link address goes to
  an address that no station answers.

### What would close it

Use `sta->auth_link_addr` for the reply of an MLD client in both functions,
as patch 193 does for SAE.

## A usteer Ban Does Not Stop a Client of an AP MLD

**Severity:** low. The default settings cannot reach it, for the same reason
as the entry above. Found from the code during the investigation of
SDG-10128 on 2026-10-20. Not tested.

### What happens

- hostapd names a client of an AP MLD by its MLD address in the ubus
  notifications (`hostapd_ubus_sta_addr()`). usteer kicks that address
  with `del_client` and a `ban_time`, and `hostapd_bss_ban_client()` stores
  the ban under it.
- `hostapd_ubus_handle_event()` looks up the ban by the source address of
  the received frame. For an Authentication request of a client that is not
  associated, that is the link address (the header of patch 192 states this).
- When the link address of the client differs from its MLD address, the
  lookup misses. The client can authenticate and associate again at once,
  and the ban has no effect.

### What is not known

- How many clients use their MLD address as a link address. For such a
  client the ban works.

### What would close it

In `hostapd_ubus_handle_event()`, also look up the MLD address that
`hostapd_process_ml_auth()` reads from the Authentication frame.

## A Station That Changes Its MAC Address Gets No Holdoff

**Severity:** low. Each attempt of such a station writes one line to the
log. No such station is known. Found from the code in the work on SDG-10128
on 2026-10-25.

### What happens

- Patch 982 counts the repeats of a rejected answer for each MAC address,
  for 10 s, and writes them as one line.
- A station that uses a new random MAC address for each attempt gets a new
  entry each time, so each attempt writes one line.
- The count is kept for 64 stations per BSS. With more addresses, each new
  address replaces the oldest entry, which writes its pending count.

### What would close it

- A limit for each BSS on the lines of rejected answers per second, in
  addition to the count for each MAC address.

## wpa_supplicant Logs a 4addr Failure at Each Reconfiguration of an MLO Station

**Severity:** low. The station works. Seen on 2026-10-29 and 2026-10-30 on an
SDG-8734v satellite with SmartOS 26.11.0.101, smartrg-master of 2026-10-29.
The cause is not investigated.

### What happens

- At each "Set MLD interface w56g-Client radio <n> config", wpa_supplicant
  logs `nl80211: Failed to enable/disable 4addr`.
- `iw dev w56g-Client info` shows `4addr: on`, and the controller creates
  the WDS interface of the satellite as usual. Data flows.

### What is not known

- The error code, and whether the call goes to a link or to the MLD netdev.
- Whether the call fails because the netdev is up, or a member of a bridge,
  at that time.

### If it matters later

- A debug log of wpa_supplicant around `nl80211_set_4addr_mode()` gives the
  error code and the netdev.

## Some Removals by the AP Report No Reason Code

**Severity:** low. The `disassoc` notification still names the AP as the
side that ended the association (`local` true). Only `reason` is missing.
Found in the review of SDG-10058 on 2026-10-19, from the code.

### What happens

- Patch 993 adds `reason` to `disassoc`. A removal stores the cause on the
  station before the authorized flag clears, and the notification gives it.
- These removals free the station with `ap_free_sta()` and store no cause.
  Their `disassoc` has `local` true and no `reason`, although hostapd sends
  a reason code to the station:
  - `ieee80211_tkip_countermeasures_start()`, reason 14.
  - `del_client` on ubus with the broadcast address, through
    `hostapd_free_stas()`: the reason of the request.
  - The stop of a BSS: `hostapd_bss_deinit_no_free()` frees the stations
    first, then sends the broadcast deauthentication with reason 3.
    `broadcast_deauth` is 1 by default.
- Patch 994 logs its disconnect line where the cause is stored, so these
  removals give no syslog line either.
- `deauthenticate` and `disassociate` of the control interface with
  `tx=0` send no frame, so no `reason` is correct there.

### What would close it

- Store the cause before `ap_free_sta()` in
  `ieee80211_tkip_countermeasures_start()`.
- Give `hostapd_free_stas()` a reason parameter, and pass it from each
  caller. The callers are upstream code, so each one adds a hunk that a
  later update of hostapd can conflict with.

## An AP-Initiated Disconnect Leaves the Link Station of an AP MLD

**Severity:** low. The station rejoins, and a later authentication removes the
entry. Seen on 2026-10-30 on an SDG-8733v with an SDG-8734v MLO station, with
SmartOS 26.11.0.101 r37973. Only the disconnect by the AP is affected.

### What happens

- `ap_sta_ml_disconnect()` looks for the link stations in
  `interfaces->iface[i]->bss[0]`. The AP MLD `w56gM` is a later BSS of its
  radios, so `hostapd_is_ml_partner()` never matches, and only the association
  link is handled.
- The link station keeps `WLAN_STA_ASSOC` until the next authentication.
- A second `del_client` in that time acts on the stale entry.
- If the MLD authenticates again at once, `ap_sta_re_add()` runs on that entry
  and patch 994 logs `disconnect origin=sta frame=auth`, about 0.2 s after the
  correct line of the disconnect.
- A disconnect by the station is not affected: `for_each_mld_link()` finds
  every link.

### What would close it

- Walk the links in `ap_sta_ml_disconnect()` with `for_each_mld_link()`.

## An Expired MLD Link Can Leave a Link Reload Armed

**Severity:** low. The shipped settings cannot reach it. Found in the review
of SDG-13949 on 2026-12-04, from the code, and read again on 2026-12-10 in
the hostapd source 2026.12.03.

- `mld_link_bss_remove()` removes the radio when the expired link is the
  last BSS of its config. It deletes `hostapd.data.config[phy]`, but it does
  not cancel a link reload of the radio (`iface_link_reload_cancel()`).
- The timer of that link reload then runs `iface_link_reload_restart()`,
  which starts the removed radio again with the stored config.
- The branch also calls `iface_config_remove()` with the new config. A
  removal during a link reload must use `reload.old_config`, as
  `iface_set_config_apply()` does, so a netdev that only the old config has
  stays.
- To reach the case, a link reload must wait, a later config with one BSS
  must replace its config, and a link must expire that the link reload did
  not announce. Only the ctrl command `LINK_REMOVE` and the ubus method
  `mld_link_remove` remove such a link, and no SmartOS package calls them.
- The code comes from OpenWrt, in the `hostapd.uc` of the hostapd source.

### If it is fixed later

Cancel the link reload in that branch, and remove with `reload.old_config`
when a link reload is present.

## Some Authentications Give No Disconnect Line

**Severity:** low. The notification still reports the end of the association.
Found in the review of SDG-10058 on 2026-10-30, from the code.

- `handle_auth()` skips `ap_sta_re_add()` for an authorized MFP station, so a
  new authentication of such a station logs no `frame=auth` line. Its later
  `disassoc` has no `reason` and no `local`.
- An MLD without MFP that authenticates again on a link that is not its
  association link: patch 994 logs nothing, because the line belongs to the
  association link. The `disassoc` still has `local` false.
- A new Association Request of a still associated MLD also reaches
  `ap_sta_re_add()`, so the line reads `frame=auth`.

## The Main CAC and the Background CAC Share One CAC Time

**Severity:** low, the status of a CAC only. Found in the code of hostapd
2026.08.07 on 2026-11-17, in the review of patch mtk-1006 for SDG-9653. Not
seen on a unit.

### What happens

- `hostapd_dfs_start_cac()` handles the CAC start event of the operating
  channel and of the background chain. Both write `iface->dfs_cac_ms` and
  `iface->dfs_cac_start`.
- The STATUS command and the ubus status take the CAC time and the time left
  of the operating CAC from these two fields.
- mac80211 patch 914 stops only a background chain that overlaps the new
  CAC, so a chain on another block keeps its CAC while the operating CAC
  runs.
- If the chain starts a CAC in that time, the status of the operating CAC
  shows the time of the chain, counted from the start of the chain. Example:
  the operating CAC on 116 takes 600 s, the chain starts on 52, and the
  status then shows 60 s.

### If it is fixed later

Keep the CAC time and the start time of the chain in
`iface->radar_background`, and report the operating CAC from its own fields
only.

## Detect Mode 2 Does Not Hold the Background Chain of an AP on a Non-DFS Channel

**Severity:** low, a test mode only. Seen on 2026-11-19 on an SDG-8716v with
SmartOS 27.2.0.101 (26.11.0.101-36-g5a17aca0), in the tests of SDG-13568.
Confirmed on the same unit on 2026-11-20.

### What happens

- With zero-wait DFS, the AP starts on a non-DFS channel, for example 36,
  while the background chain runs the CAC of the DFS channel.
- The `DFS_DETECT_MODE` command (patch mtk-0010) writes the mode to the
  `dfs_detect_mode` file of cfg80211 (mac80211 patch 911) only when
  `hostapd_is_dfs_required()` is positive. That function checks the channel
  of the AP, not the channel of the chain.
- On channel 36 the command logs "runs no DFS, the detect mode stays in
  hostapd" and replies `OK`. `dfs_status` still shows `detect mode 0`.
- At a radar on the chain, hostapd holds the chain:
  `dfs_detect_mode_skip()` is true, and `hostapd_dfs_radar_detected()`
  returns. The kernel, in mode 0, marks the channel unavailable and aborts
  the background CAC.
- So the chain stops, and no CAC runs. The hostapd channel table shows the
  channel available, and the kernel shows it in the non-occupancy period.
  The test counts one detection only. On the unit, the chain was still
  stopped 2.5 hours later, after the non-occupancy period ended.
- A restart of the radio with `dfs_skip_nop` starts the chain again.
- `hostapd_setup_interface_complete()` and
  `hostapd_dfs_detect_mode_clear()` use the same condition, so a configured
  `dfs_detect_mode` has the same gap at the start of the interface.

### Workaround for a test

Put the AP on a DFS channel before the command. A write of the mode to the
`dfs_detect_mode` file of the phy, after the command, can also work; it is
not tested.

### If it is fixed later

Write the kernel mode also when the interface uses a background chain
(`dfs_use_radar_background()`), in the command, at the start of the
interface, and in the clear at its stop.

## The Refcount Limit of an AP MLD Gives a Reference That It Does Not Count

**Severity:** none in the shipped code, because no path can reach the limit.
Found on 2026-12-10, from the code of the hostapd source 2026.12.03, in the
review of the AP MLD refusal fix of SDG-13949.

### What happens

- At the limit `HOSTAPD_MLD_MAX_REF_COUNT` (255), `hostapd_mld_ref_inc()`
  logs "Ref count overflow" and returns without an increment.
- `hostapd_bss_setup_multi_link()` sets `hapd->mld` before the call, so the
  BSS uses the AP MLD without a reference.
- The later `hostapd_mld_ref_dec()` of that BSS removes a reference of
  another BSS. The count can then get to 0 while a BSS still uses the AP
  MLD, and `hostapd_cleanup_unused_mlds()` frees it.
- The limit is not reachable: each increment follows a link ID allocation
  in `hostapd_bss_alloc_link_id()`. An AP MLD has 15 link IDs
  (`MAX_NUM_MLD_LINKS`), and each decrement frees the link ID of its BSS.

### If it is fixed later

Let `hostapd_mld_ref_inc()` return an error, and let
`hostapd_bss_setup_multi_link()` refuse the BSS and free its link ID. The
upstream hostap source was not checked.

## A skip_cac Switch That Waits for a Colour Change Marks Its Target Early

**Severity:** low. hostapd and the kernel can hold a different DFS state for
the target channel. Found on 2026-12-11, from the code of the hostapd source
2026.12.03, in the review of patch mtk-0019. Not seen on a unit.

### What happens

- The `chan_switch` control command with `skip_cac` (patch mtk-0019) asks
  the kernel to switch to a DFS channel without a CAC.
  `hostapd_ctrl_iface_chan_switch()` marks the target available in the
  hostapd channel list after the switch loop, with
  `hostapd_dfs_sta_update_state()`, when at least one BSS returns success.
- `hostapd_switch_channel()` (patch 955 of OpenWrt) does not send the switch
  to the kernel while a colour change of the radio or of a partner link of an
  AP MLD runs. It keeps the settings in `cs_postponed_settings` and returns
  0.
- So a `skip_cac` switch that waits for a colour change returns `OK`, and
  hostapd marks the target available before the kernel gets the request.
- `hostapd_postponed_cs_start()` sends the switch when the colour change
  ends. If that switch fails, or if the BSS no longer beacons, hostapd only
  logs a line. The target stays available in the hostapd channel list, and
  the kernel keeps its own state of the channel.
- In the hostapd list, the target then needs no CAC: a later `chan_switch`
  to it without `skip_cac` does not take the restart path for a CAC.

### If it is fixed later

Mark the target available only for a BSS whose switch reached the kernel:
skip the update in `hostapd_ctrl_iface_chan_switch()` when a BSS has
`cs_postponed` set, and do the update in `hostapd_postponed_cs_start()` after
`hostapd_switch_channel()` succeeds for a `skip_cac` switch.
