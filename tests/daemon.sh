#!/bin/sh
# Run from the project root. Exercise the daemon with a simulated modem and clock.
dir=$(mktemp -d) || exit 1
trap 'rm -f "$dir/defs" "$dir/phone" "$dir/status" "$dir/history" "$dir/original" "$dir/original.modem" "$dir/peer" "$dir/wanted" "$dir/restart_search" "$dir/test_internet" "$dir/pause_search" "$dir/ca_trial" "$dir"/peak-*; rmdir "$dir"' EXIT
sed '/^case "\$1" in$/,$d' files/auto-pci-cell > "$dir/defs" || exit 1
APC_RUN="$dir" APC_DATA="$dir" APC_FXS_STATE="$dir/phone" APC_RJ11_STATE="$dir/none"
APC_PEER_ORIG="$dir/peer"
. "$dir/defs"
PEER_INIT="$dir/defs"

now() { NOW=$clock; }
sleep() { clock=$((clock + $1)); }
sync() { :; }
log() { :; }
ps() { :; }
pidof() { [ "$1" = fxsd ]; }
uci() {
	case "$3" in
	pcilock.cfg.enabled) echo "$paused" ;;
	auto-pci-cell.main.enabled) echo "${peer:-0}" ;;
	*) return 1 ;;
	esac
}
data_up() { return "$data_rc"; }
at() {
	AT_OUT=
	case "$1" in
	'AT+QNWLOCK="common/4g"')
		if [ "$bad_reads" -gt 0 ]; then bad_reads=$((bad_reads - 1)); return 1; fi
		AT_OUT="+QNWLOCK:common/4g,$lock" ;;
	'AT+QNWLOCK="common/4g",'*)
		if [ "${1#*,}" = 0 ] && [ "$refuse_clear" = 1 ]; then return 1; fi
		lock=${1#*,}
		writes=$((writes + 1))
		AT_OUT=OK ;;
	'AT+QENG="servingcell"')
		if [ -n "$serving_reply" ]; then
			AT_OUT=$serving_reply
			at_tidy "$1"; return
		fi
		case "$lock" in
		0) serving=55,525 ;;
		"$reachable"|"$second"|"$third") serving=${lock##*,},${lock#*,}; serving=${serving%,*} ;;
		*) AT_OUT='+QENG:servingcell,SEARCH
OK'; return 0 ;;
		esac
		AT_OUT="+QENG:servingcell,NOCONN,LTE,FDD,1,2,A,$serving,1,2,3,4,-80,-9,-60,10
OK" ;;
	'AT+QENG="neighbourcell"') AT_OUT=$scan ;;
	'AT+QCAINFO')
		case "$lock" in
		"$second") AT_OUT=$second_reply ;;
		"$third") AT_OUT=$third_reply ;;
		*) AT_OUT=$ca_reply ;;
		esac
		at_tidy "$1"; return ;;
	'AT+CLCC') AT_OUT=$clcc ;;
	'AT+CPMS?') AT_OUT='+CPMS:ME,0,20' ;;
	'AT+CGSN') AT_OUT="${modem_id:-123456789012345}
OK" ;;
	*) return 1 ;;
	esac
	return 0
}

clock=1000 lock=1,400,175 bad_reads=0 writes=0 reachable= clcc=OK scan=OK data_rc=0 paused=0
PORT=fake ENABLED=1 SWITCH_MODE=auto GRACE=5 SMS_HOLD=20 LOST_SECS=10 MIN_RSRP=-125 RETRY=60
NEIGH_EVERY=30 PROBE=1 PROBE_EVERY=300 PROBE_WAIT=12 VERIFY=20 INTERVAL=5
add_cell 175 400

expect() {
	[ "$1" = "$2" ] && return 0
	printf '  expected <%s>, got <%s>\n' "$2" "$1" >&2
	exit 1
}

backup_failure() {
	lock=1,525,55
	startup_target
	bad_reads=3 S_ST=none
	try_up 1 probe
	expect "$writes" 0
	expect "$STATE" lock_unknown
	[ ! -f "$ORIG" ]
}

fallback() {
	startup_target
	read_serving; tick_on
	clock=$((clock + 10)); read_serving; tick_on
	expect "$lock" 0
	clock=$((clock + 300)); read_serving; tick_on
	expect "$writes" 3
	expect "$lock" 0
	expect "$STATE" recovery
	expect "$(cat "$ORIG")" '1,400,175'
	read_serving
	expect "$S_ST/$S_PCI/$S_EAR" lte/55/525
}

retry_rollback() {
	lock=0 refuse_clear=1
	startup_target
	read_serving
	tick_on
	expect "$STATE" lock_unknown
	expect "$lock" '1,400,175'
	refuse_clear=0
	read_serving; tick_on
	expect "$lock/$STATE" 0/recovery
}

existing_backup() {
	echo '2,123,4,456,7' > "$ORIG"
	lock=1,525,55
	if take_over || turn_off; then return 1; fi
	expect "$STATE/$lock/$writes" 'backup_unbound/1,525,55/0'
	[ ! -f "$OWNER" ] || return 1
	add_cell 55 525
	take_over || return 1
	[ -s "$OWNER" ] || return 1
	N=1
	startup_target
	S_ST=lte S_PCI=55 S_EAR=525
	try_up 1 probe
	expect "$lock" '1,525,55'
	expect "$STATE" unlisted_lock
	turn_off
	expect "$lock" '2,123,4,456,7'
}

empty_list() {
	N=0
	echo "$clock" > "$WANTED"
	scan='+QENG:neighbourcellintra,LTE,400,175,-10,-75
OK'
	tick_on
	expect "$STATE/$writes" no_cells/0
	expect "$NEIGH_LIST" '400:175:-75'
}

empty_reply() {
	at() { AT_OUT=$reply; at_tidy; }
	reply=
	is_free; expect "$?/$PROTECT" 1/unknown
	reply=BUSY
	is_free; expect "$?/$PROTECT" 1/unknown
}

pause_during_switch() {
	paused=1
	set_lock 0
	expect "$writes" 0
	expect "$lock" '1,400,175'
}

cancel_stale_move() {
	lock=1,525,55 PROBE=0 clcc='+CLCC:1,0,0,0,0'
	reachable=$lock
	add_cell 55 525
	startup_target
	read_serving
	scan='+QENG:neighbourcellintra,LTE,400,175,-10,-75
OK'
	tick_on; clock=$((clock + 30)); tick_on
	expect "$PENDING" 1
	scan=OK clcc=OK
	clock=$((clock + 30)); tick_on
	expect "$PENDING/$writes" 0/0
}

delayed_data() {
	reachable=$lock
	startup_target
	data_rc=2
	go_cell 1 cell_returned
	expect "$DATA_STATE" unknown
	data_rc=0
	clock=$((clock + 119))
	refresh_data
	expect "$DATA_STATE" unknown
	clock=$((clock + 1))
	tick_on
	refresh_data
	expect "$DATA_STATE" up
	data_rc=1
	verify_data
	echo "$clock" > "$WANTED"
	data_rc=0
	clock=$((clock + 9))
	refresh_data
	expect "$DATA_STATE" failed
	clock=$((clock + 1))
	refresh_data
	expect "$DATA_STATE" up
}

manual_check() {
	reachable=$lock
	read_serving
	STATE=off ENABLED=0
	date() { echo "$clock"; }
	echo "$clock" > "$WANTED"
	echo "$clock" > "$RUN/test_internet"
	data_up() { [ -f "$RUN/test_internet" ] || exit 1; return "$data_rc"; }
	manual_data_test || return 1
	expect "$(grep '^data_success_time=' "$STATUS")" data_success_time=1000
	expect "$(grep '^data=' "$STATUS")" data=up
	if manual_data_test; then return 1; fi
	clock=1010 data_rc=1
	echo "$clock" > "$RUN/test_internet"
	manual_data_test || return 1
	expect "$(grep '^data=' "$STATUS")" data=failed
	expect "$(grep '^data_success_time=' "$STATUS")" data_success_time=1000
	expect "$(grep '^data_test_time=' "$STATUS")" data_test_time=1010
	expect "$writes/$lock" '0/1,400,175'
	pause_for_peer
	expect "$DATA_STATE/$DATA_DETAIL/$DATA_SUCCESS_TIME/$DATA_TEST_TIME" '///'
}

test_guards() {
	STATE=locked S_ST=lte
	data_up() { exit 1; }
	for t in bad 910 1001; do
		echo "$t" > "$RUN/test_internet"
		if manual_data_test || [ -f "$RUN/test_internet" ]; then return 1; fi
	done
	echo "$clock" > "$RUN/test_internet"
	paused=1
	if manual_data_test; then return 1; fi
	paused=0 peer=1
	if manual_data_test; then return 1; fi
	peer=0
	: > "$TRIAL"
	if manual_data_test; then return 1; fi
	rm -f "$TRIAL"
	CA_SEARCH=restoring
	if manual_data_test; then return 1; fi
	expect "$writes" 0
}

upgrade_priority() {
	search_setup
	lock=0 STARTED=0
	echo "$clock" > "$RUN/pause_search"
	search_tick 0; search_tick 30; search_tick 235
	expect "$lock/$writes" 0/0
	search_tick 35
	expect "$lock/$writes" '1,1725,240/1'
	# A genuinely lost primary still triggers ordinary recovery.
	clock=$((clock + 1))
	echo "$clock" > "$RUN/pause_search"
	second=missing
	search_tick 0; search_tick 10
	expect "$lock/$writes" '1,525,252/2'
}

upgrade_pause() {
	search_setup
	: > "$RUN/pause_search"
	search_tick 0; search_tick 30; search_tick 300
	expect "$CA_SEARCH/$writes/$CA_COUNT" paused/0/3
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=paused
	expect "$(grep '^cell_2=' "$STATUS")" 'cell_2=240,1725,available,0,0,'
	: > "$RUN/restart_search"
	search_tick 0; search_tick 30
	expect "$CA_SEARCH/$writes/$TARGET" met/1/2
	[ ! -f "$RUN/pause_search" ]
}

foreign_lock() {
	lock=1,525,55 S_ST=none PROBE=0 reachable=1,400,175
	startup_target
	tick_on
	expect "$STATE" unlisted_lock
	clock=$((clock + 11)); tick_on
	expect "$lock" '1,400,175'
	expect "$(cat "$ORIG")" '1,525,55'
	turn_off
	expect "$lock" '1,525,55'
	[ ! -f "$ORIG" ]
}

manual_unlock() {
	reachable=$lock
	startup_target; read_serving
	lock=0
	clock=$((clock + 60)); tick_on
	expect "$lock" '1,400,175'
	expect "$STATE" locked
}

no_backup_release() {
	find_port() { return 1; }
	release
}

modem_owner() {
	# The logical port can still be qmodem after a physical modem change.
	PORT=qmodem
	modem_id=ERROR
	if take_over || [ -f "$ORIG" ]; then return 1; fi
	modem_id=123456789012345
	take_over || return 1
	[ -s "$ORIG.modem" ] || return 1
	if grep -q "$modem_id" "$ORIG.modem" "$ORIG"; then return 1; fi
	modem_id=543210987654321 lock=1,900,190
	for OFF_ACTION in restore clear keep; do
		if take_over || turn_off; then return 1; fi
		expect "$lock/$writes" '1,900,190/0'
		expect "$(cat "$ORIG")" '1,400,175'
	done
	modem_id=ERROR
	if take_over || turn_off; then return 1; fi
	modem_id=123456789012345 OFF_ACTION=restore
	turn_off || return 1
	expect "$lock/$writes" '1,400,175/1'
	[ ! -f "$ORIG" ] && [ ! -f "$ORIG.modem" ]
}

invalid_backup() {
	echo invalid > "$ORIG"
	if turn_off; then return 1; fi
	expect "$writes" 0
	[ -f "$ORIG" ]
}

call_states() {
	clcc=ERROR
	is_free; expect "$?/$PROTECT" 1/unknown
	clcc='+CLCC:1,0,0,0,0'
	is_free; expect "$?/$PROTECT" 1/call
	clock=1010 clcc=OK
	is_free; expect "$?" 1
	clock=1015
	is_free; expect "$?" 0
}

phone_grace() {
	echo 'sipcall=1' > "$FXS_STATE"
	GRACE=0
	is_free; expect "$?/$PROTECT" 1/sip
	GRACE=5 clock=1050
	echo state=idle > "$FXS_STATE"
	is_free; expect "$?" 1
	clock=1055
	is_free; expect "$?" 0
}

switch_history() {
	reachable=$lock
	data_rc=1
	go_cell 1 cell_returned
	expect "$TARGET" 1
	write_status
	expect "$(cut -d'|' -f6 "$HISTORY")" data_failed
	expect "$(grep '^data=' "$STATUS")" data=failed
	data_rc=2
	all_lost
	expect "$(tail -n1 "$HISTORY" | cut -d'|' -f6)" data_unknown
	expect "$lock" 0
}

weak_call() {
	# Falling back to a circuit-switched call can also remove the LTE row.
	(
		search_setup
		clcc='+CLCC:1,0,0,0,0'
		serving_reply="+QENG:servingcell,CONNECT,WCDMA,413,01,FFFF,11${NL}OK"
		read_serving && tick_on
		clock=$((clock + 11))
		read_serving && tick_on
		expect "$writes/$PROTECT/$lock" '0/call/1,525,252'
	) || return 1
	search_setup
	echo 'state=offhook' > "$FXS_STATE"
	clcc='+CLCC:1,0,0,0,0'
	read_serving
	S_RSRP=-126
	tick_on; clock=$((clock + 15)); tick_on
	expect "$writes/$STATE/$PROTECT" 0/weak_signal/phone
	echo 'state=idle' > "$FXS_STATE"
	tick_on; clock=$((clock + 6)); tick_on
	expect "$writes/$PROTECT" 0/call
	clcc=OK
	tick_on
	expect "$writes" 0
	clock=$((clock + 6)); tick_on
	expect "$writes/$TARGET" 1/2
}

idle_snapshot() {
	load_config() { ENABLED=0; }
	reachable=$lock ca_reply=OK
	scan='+QENG:neighbourcellintra,LTE,525,55,-10,-78
OK'
	echo "$clock" > "$WANTED"
	date() { echo "$clock"; }
	sleep() {
		if [ "$clock" = 1000 ]; then
			expect "$(grep '^signal_time=' "$STATUS")" signal_time=1000
			expect "$(grep '^serving=' "$STATUS")" serving=lte
			clock=5000
			return
		fi
		expect "$(grep '^signal_time=' "$STATUS")" signal_time=1000
		expect "$(grep '^serving=' "$STATUS")" serving=idle
		expect "$(grep -E '^(rsrp|operator|pci|earfcn|nearby|band|data)=.' "$STATUS")" ''
		exit 0
	}
	main
}

observation_window() {
	search_setup
	PROBE_WAIT=30 CA_OBSERVE=6
	second_reply=OK
	search_tick 0; search_tick 30
	expect "$CA_TRIED/$lock" '1/1,525,252'
	expect "$(cut -d'|' -f5 "$HISTORY")" 6
	expect "$(grep '^ca_checked=' "$STATUS")" ca_checked=2
}

disabled() {
	load_config() { ENABLED=0; PORT=; }
	find_port() { exit 1; }
	sleep() { expect "$STATE" off; exit 0; }
	main
}

firmware_pause() {
	load_config() { paused=1; }
	read_serving() { S_ST=lte; }
	check_data() { exit 1; }
	sleep() { expect "$STATE" other_lock; exit 0; }
	main
}

peer_pause() {
	# Viewing either CA mode must not discover or poll a port in use.
	echo "$clock" > "$WANTED"
	load_config() { ENABLED=$mode; PORT=; }
	find_port() { exit 1; }
	at() { exit 1; }
	sleep() {
		expect "$(grep '^state=' "$STATUS")" state=peer_lock
		expect "$(grep '^ca_state=' "$STATUS")" ca_state=waiting
		expect "$STARTED/$TARGET/$PENDING/$ROLLBACK" 0/0/0/
		exit 0
	}
	STARTED=1 TARGET=1 PENDING=1 ROLLBACK=0
	peer=1
	for mode in 0 1; do
		( main ) || return 1
	done
	peer=0
	echo '1,525,55' > "$APC_PEER_ORIG"
	( main ) || return 1
	expect "$(cat "$APC_PEER_ORIG")" '1,525,55'
}

peer_handoff() {
	peer=1
	if take_over || set_lock 0 || [ -f "$ORIG" ]; then return 1; fi
	echo 0 > "$ORIG"
	load_config() { OFF_ACTION=restore; }
	find_port() { exit 1; }
	if release 2>/dev/null; then return 1; fi
	# The original app may still be restoring after its switch is off.
	peer=0
	echo '1,525,55' > "$APC_PEER_ORIG"
	if turn_off || write_lock 0; then return 1; fi
	expect "$writes/$(cat "$ORIG")/$(cat "$APC_PEER_ORIG")" '0/0/1,525,55'
	rm -f "$APC_PEER_ORIG"
	find_port() { PORT=fake; }
	if release 2>/dev/null; then return 1; fi
	expect "$STATE/$writes" backup_unbound/0
	bind_backup || return 1
	if bind_backup; then return 1; fi
	turn_off || return 1
	expect "$writes/$lock" 1/0
	[ ! -f "$ORIG" ]
}

peer_removed() {
	peer=1 PEER_INIT="$dir/missing"
	if peer_lock_on; then return 1; fi
	echo 0 > "$APC_PEER_ORIG"
	peer_lock_on
}

single_failure() {
	startup_target
	S_ST=lte S_PCI=55 S_EAR=525 S_RSRP=-70
	tick_on; clock=$((clock + 10)); tick_on
	expect "$FAILS_1" 1
	expect "$((HOLD_1 - clock))" 60
}

schedules() {
	date() { echo "$time"; }
	time=12:00 PROBE_SCHED=1 PROBE_FROM=03:00 PROBE_TO=03:00
	probe_time; expect "$?" 1
	PROBE_TO=
	probe_time; expect "$?" 1
	PROBE_FROM=22:30 PROBE_TO=05:30
	probe_time; expect "$?" 1
	time=22:30
	probe_time; expect "$?" 0
	time=05:30
	probe_time; expect "$?" 1
}

neighbour_expiry() {
	scan='+QENG:neighbourcellintra,LTE,400,175,-10,-75
OK'
	read_neighbours; read_neighbours
	expect "$SEEN_1" 2
	scan=OK
	read_neighbours
	expect "$SEEN_1/$NEIGH_LIST" '0/'
}

canonical_cells() {
	add_cell 001 00400
	add_cell 1 400
	expect "$N" 2
	cell_lock 2
	expect "$R" '1,400,1'
}

network_transports() {
	# Exercise actual at() cleanup rather than the simulated AT function.
	. "$dir/defs"
	PEER_INIT="$dir/defs"
	S_MCC=413 S_MNC=01
	mmcli() { printf "response: '%s'\n" "$reply"; }
	qm_at() { printf '%s\r\nOK\r\n' "$reply"; }
	tty_at() { printf '%s\r\nOK\r\n' "$reply"; }
	ubus() {
		[ "$via_ubus" = 1 ] || return 1
		[ "$1" != list ] || return 0
		printf '  "response": "%s\\r\\nOK\\r\\n"\n' "$(printf '%s' "$reply" | sed 's/"/\\"/g')"
	}
	for via_ubus in 0 1; do
		for PORT in mm qmodem /dev/test; do
			OP_QUERY=AT+QSPN
			reply='+QSPN: "Example Mobile","EX","SIM Name",0,"41301"'
			expect "$(read_operator)" 'Example Mobile'
			reply='+QSPN: "00410042","0041","SIM",1,"41301"'
			expect "$(read_operator)" ''
			OP_QUERY='AT+COPS?'
			reply='+COPS: 0,0,"Mobile Partner",7'
			expect "$(read_operator)" 'Mobile Partner'
			reply='+COPS: 0,0,"<bad>",7'
			expect "$(read_operator)" ''
		done
	done
}

network_radio() {
	# A partial CONNECT response or bad LTE measurements must not feed
	# the signal-loss timer, even when they persist beyond LOST_SECS.
	(
		startup_target
		prefix='+QENG:servingcell,CONNECT,LTE,FDD,413,01,ABC1,175,400,1,3,5,DA44'
		for serving_reply in '+QENG:servingcell,CONNECT' \
			"+QENG:servingcell,NOCONN${NL}OK" \
			"+QENG:servingcell,CONNECT${NL}+QENG:LTE,FDD,413,01,ABC1,175,400,1,3${NL}OK" \
			"$prefix,-32768,-11,-59,16${NL}OK" \
			"$prefix,-,-11,-59,16${NL}OK" \
			"$prefix,-90,-11,-59,16" \
			"$prefix,-90,-11,-59,16${NL}ERROR"; do
			for delay in 0 15; do
				clock=$((clock + delay))
				if read_serving; then tick_on; fi
			done
			expect "$S_ST/$S_PCI/$S_RSRP/$writes/$lock" 'err///0/1,400,175'
		done
		serving_reply="$prefix,-130,-11,-59,16${NL}OK"
		read_serving || exit 1
		tick_on
		expect "$STATE" weak_signal
	) || return 1
	at() { AT_OUT="$reply${NL}OK"; at_tidy "$1"; }
	reply='+QENG: "servingcell","NOCONN","LTE","FDD",413,01,5F1EA15,252,525,1,5,5,DE10,-90,-11,-59,16'
	read_serving || return 1
	expect "$S_ST/$S_MCC/$S_MNC/$S_PCI/$S_EAR/$S_BAND" lte/413/01/252/525/1
	expect "$S_RSRP/$S_RSRQ/$S_RSSI/$S_SINR" -90/-11/-59/16
	anchor='+QENG: "servingcell","CONNECT"
+QENG: "LTE","FDD",310,007,5F1EA15,12,1650,3,5,5,DE10,-99,-12,-67,11,9,230,-'
	reply="$anchor
+QENG:NR5G-NSA,310,007,747,-71,13,-11,627264,78,12,1"
	read_serving || return 1
	expect "$S_ST/$S_MCC/$S_MNC/$S_PCI/$S_EAR/$S_BAND" lte/310/007/12/1650/3
	write_status
	expect "$(grep '^nr_' "$STATUS")" 'nr_band=78
nr_rsrp=-71
nr_rsrq=-11
nr_sinr=13'
	reply="$anchor
+QENG:NR5G-NSA,0,000,65535,-32768,-32768,-32768,0,0"
	read_serving || return 1
	write_status
	expect "$(grep '^nr_' "$STATUS")" ''
	reply='+QENG:servingcell,NOCONN,NR5G-SA,TDD,460,01,9013B004,299,690E0F,633984,78,12,-107,-13,2,1,-'
	read_serving || return 1
	expect "$S_ST/$S_MCC/$S_MNC/$S_PCI/$S_EAR" other/460/01//
	write_status
	expect "$(grep '^nr_' "$STATUS")" 'nr_band=78
nr_rsrp=-107
nr_rsrq=-13
nr_sinr=2'
	reply='+QENG:servingcell,SEARCH'
	read_serving || return 1
	write_status
	expect "$(grep -E '^(nr_|mcc=.|mnc=.|operator=.)' "$STATUS")" ''
}

network_operator() {
	at() {
		case "$1" in
		AT+QCAINFO) AT_OUT=OK; return ;;
		AT+QSPN) AT_OUT=$qspn ;;
		'AT+COPS?') AT_OUT=$cops ;;
		*) return 1 ;;
		esac
		echo "$1" >> "$HISTORY"
		at_tidy "$1"
	}
	STATE=locked S_ST=lte S_MCC=413 S_MNC=01 DATA_STATE=up
	qspn='+QSPN: "Example Mobile","EX","SIM name",0,"41301"'
	write_monitored_status
	expect "$(grep -E '^m(cc|nc)=' "$STATUS")" 'mcc=413
mnc=01'
	echo "$clock" > "$WANTED"
	PROTECT=call; write_monitored_status
	PROTECT=none ROLLBACK=1; write_monitored_status
	expect "$(cat "$HISTORY" 2>/dev/null)" ''
	ROLLBACK=; write_monitored_status
	write_monitored_status
	expect "$(cat "$HISTORY")" AT+QSPN
	expect "$(grep '^operator=' "$STATUS")" 'operator=Example Mobile'
	clock=$((clock + 301))
	echo "$clock" > "$WANTED"
	qspn='+QSPN: "","New Name","SIM name",0,"41301"'
	write_monitored_status
	expect "$(grep '^operator=' "$STATUS")" 'operator=New Name'
	# After roaming never display the old operator or the SIM provider.
	S_MNC=02 cops='+COPS: 0,0,"Visited Network",7'
	write_monitored_status
	expect "$(grep '^operator=.' "$STATUS")" ''
	write_monitored_status
	expect "$(grep '^operator=' "$STATUS")" 'operator=Visited Network'
	PORT=another qspn=ERROR cops='+COPS: 0,2,"41302",7'
	write_monitored_status
	write_monitored_status
	write_monitored_status
	expect "$(grep '^operator=.' "$STATUS")" ''
	expect "$(cat "$HISTORY")" 'AT+QSPN
AT+QSPN
AT+QSPN
AT+COPS?
AT+QSPN
AT+COPS?'
	expect "$writes/$AT_FAILS/$DATA_STATE" '0/0/up'
}

ca_active() {
	echo "$clock" > "$WANTED"
	reachable=$lock
	startup_target; read_serving; tick_on
	ca_reply='AT+QCAINFO
+QCAINFO: "PCC",400,75,"LTE BAND 1",1,175,-85,-9,-55,18
+QCAINFO: "SCC",1650,100,"LTE BAND 3",2,115,-91,-11,-62,14,0,-,-
+QCAINFO: "SCC",3650,50,"LTE BAND 8",2,175,-95,-12,-66,13
+QCAINFO: "SCC",427230,2,"NR5G BAND 1",698
+QCAINFO: "SCC",6300,25,"LTE BAND 20",1,41,-32768,-,-,-
OK'
	write_monitored_status
	expect "$(grep '^ca_' "$STATUS")" 'ca_state=active
ca_count=3
ca_bandwidth=45'
	expect "$(grep '^carrier_' "$STATUS")" 'carrier_1=PCC,1,175,400,15,-85,active
carrier_2=SCC,3,115,1650,20,-91,active
carrier_3=SCC,8,175,3650,10,-95,active
carrier_4=SCC,20,41,6300,5,,inactive'
	expect "$STATE/$TARGET/$writes/$lock" 'locked/1/0/1,400,175'
	STATE=switching
	write_status
	expect "$(grep '^carrier_' "$STATUS")" ''
}

ca_idle() {
	S_ST=lte S_PCI=175 S_EAR=400
	echo "$clock" > "$WANTED"
	ca_reply='+QCAINFO:PCC,400,6,LTEBAND1,1,175,-83
+QCAINFO:SCC,1300,15,LTEBAND3,1,55,-88
+QCAINFO:SCC,3600,100,LTEBAND8,0,5,-95
OK'
	write_monitored_status
	expect "$(grep '^ca_' "$STATUS")" 'ca_state=inactive
ca_count=1
ca_bandwidth=1.4'
	expect "$(grep '^carrier_2' "$STATUS")" 'carrier_2=SCC,3,55,1300,3,-88,inactive'
	expect "$(grep '^carrier_3' "$STATUS")" 'carrier_3=SCC,8,5,3600,20,-95,deconfigured'
	ca_reply=OK
	write_monitored_status
	expect "$(grep '^ca_' "$STATUS")" 'ca_state=inactive'
	expect "$(grep '^carrier_' "$STATUS")" ''
}

ca_errors() {
	# Raw QModem replies must have a terminator, while mmcli consumes OK.
	(
		. "$dir/defs"
		PEER_INIT="$dir/none" PORT=qmodem S_PCI=175 S_EAR=400
		qm_at() { [ "$3" = 1 ] && printf '%s\n' "$mock_response"; }
		mmcli() { printf "response: '%s'\n" "$mock_response"; }
		mock_response='+QCAINFO:PCC,400,75,LTEBAND1,1,175,-83,-10,-64,12'
		expect "$(read_ca)" invalid
		saved=$mock_response
		mock_response="$saved${NL}OK"
		expect "$(read_ca | grep '^ca_count=')" ca_count=1
		mock_response="$saved${NL}+QCAINFO:SCC,1300,100,LTEBAND3,2,5,-8${NL}OK"
		expect "$(read_ca)" invalid
		mock_response="$saved${NL}OK${NL}+QCAINFO:SCC,1300,100,LTEBAND3,2,5,-83"
		expect "$(read_ca)" invalid
		PORT=/dev/test
		ubus() { return 1; }
		timeout() { shift; "$@"; }
		sms_tool() { [ "$1" = -D ] && printf '%s\r\nOK\r\n' "$saved"; }
		expect "$(read_ca | grep '^ca_count=')" ca_count=1
		PORT=mm
		mock_response=$saved
		expect "$(read_ca | grep '^ca_count=')" ca_count=1
		mock_response='+QCAINFO:PCC,400,75,LTEBAND1,1,175'
		expect "$(read_ca)" invalid
	) || return 1
	# The last PCI is chopped. Even with OK, a trial cannot keep that lock.
	(
		search_setup
		second_reply="${second_reply%175,-95*}1${NL}OK"
		search_tick 0
		search_tick 30
		expect "$TARGET/$lock/$writes/$CA_RESULT_2" '1/1,525,252/2/ca_unknown'
		ca_peak 2
		expect "$R" 0
	) || return 1
	S_ST=lte S_PCI=175 S_EAR=400 STATE=locked
	echo "$clock" > "$WANTED"
	ca_reply='+QCAINFO:PCC,400,75,LTEBAND1,1,175,-83
+QCAINFO:SCC,1300,999,LTEBAND3,2,55,-
OK'
	write_monitored_status
	expect "$(grep '^ca_' "$STATUS")" 'ca_state=active
ca_count=2'
	expect "$(grep '^carrier_2' "$STATUS")" 'carrier_2=SCC,3,55,1300,,,active'
	for ca_reply in '' ERROR '+CME ERROR: 4' 'BUSY' '+QCAINFO:garbage' \
		'+QCAINFO:PCC,633984,12,NR5GBAND78,299' \
		'+QCAINFO:SCC,1300,100,LTEBAND3,2,55,-90' \
		'+QCAINFO:PCC,400,75,LTEBAND1,0,175,-83' \
		'+QCAINFO:PCC,400,75,LTEBAND1,1,176,-83'; do
		write_monitored_status
		expect "$(grep '^ca_state=' "$STATUS")" 'ca_state=unavailable'
		expect "$(grep -E '^ca_(count|bandwidth)=' "$STATUS")" ''
		expect "$(grep '^carrier_' "$STATUS")" ''
		expect "$STATE/$AT_FAILS/$writes" locked/0/0
	done
}

ca_transient() {
	S_ST=lte S_PCI=252 S_EAR=525 STATE=locked CA_TARGET=4
	at() {
		if [ ! -s "$HISTORY" ]; then
			echo "$1 $2" >> "$HISTORY"
			return 1
		fi
		echo "$1 $2" >> "$HISTORY"
		AT_OUT='+QCAINFO:PCC,525,75,LTEBAND1,1,252,-89
+QCAINFO:SCC,1725,100,LTEBAND3,2,240,-83
+QCAINFO:SCC,400,50,LTEBAND1,2,252,-87
OK'
	}
	write_monitored_status
	expect "$(grep '^ca_count=' "$STATUS")" ca_count=3
	expect "$(grep '^ca_bandwidth=' "$STATUS")" ca_bandwidth=45
	expect "$(cat "$HISTORY")" 'AT+QCAINFO 3
AT+QCAINFO 3'
	expect "$(grep '^ca_error=' "$STATUS")" ''
	expect "$STATE/$AT_FAILS/$writes" locked/0/0
}

ca_noisy() {
	S_ST=lte S_PCI=252 S_EAR=525 STATE=locked CA_TARGET=4
	ca_reply='+CEREG: 1
+QCAINFO:	"PCC",525,75,"LTE BAND 1",1,252,-89
+QIND: "smsfull","SM"
+QCAINFO: "SCC",1725,100,"LTE BAND 3",2,240,-83
+QCAINFO: "SCC",1725,100,"LTE BAND 3",2,240,-83
+QCAINFO: "SCC",400,50,"LTE BAND 1",2,252,-87
+QCAINFO: "SCC",3650,50,"LTE BAND 8",1,-,-
OK'
	write_monitored_status
	expect "$(grep '^ca_count=' "$STATUS")" ca_count=3
	expect "$(grep '^ca_bandwidth=' "$STATUS")" ca_bandwidth=45
	expect "$(grep '^carrier_4=' "$STATUS")" 'carrier_4=SCC,8,,3650,10,,inactive'
	for ca_reply in '+CEREG: 1' '+QCAINFO:PCC,525,75,LTEBAND1,1,252,-89
+QCAINFO:SCC,1725,100,LTEBAND3,2,240,-83
+QCAINFO:SCC,1725,100,LTEBAND3,1,240,-83
OK' '+QCAINFO:PCC,525,75,LTEBAND1,1,252,-89
+QCAINFO:SCC,1725,100,LTEBAND3,2,-,-
OK'; do
		write_monitored_status
		expect "$(grep '^ca_error=' "$STATUS")" ca_error=invalid
		expect "$CA_COUNT" ''
	done
}

ca_last_confirmed() {
	S_ST=lte S_PCI=175 S_EAR=400 STATE=locked CA_TARGET=4
	date() { echo "$clock"; }
	ca_reply='+QCAINFO:PCC,400,75,LTEBAND1,1,175,-83
+QCAINFO:SCC,1300,100,LTEBAND3,2,55,-88
OK'
	write_monitored_status
	ca_reply=BUSY
	write_monitored_status
	expect "$(grep '^ca_error=' "$STATUS")" ca_error=modem
	expect "$(grep '^ca_last_count=' "$STATUS")" ca_last_count=2
	expect "$(grep '^ca_last_time=' "$STATUS")" ca_last_time=1000
	expect "$(grep -E '^carrier_|^ca_(count|bandwidth)=' "$STATUS")/$CA_COUNT" /
	clock=1060 ca_reply=
	write_monitored_status
	expect "$(grep '^ca_error=' "$STATUS")" ca_error=timeout
	expect "$(grep '^ca_last_' "$STATUS")" ''
	ca_reply=OK; write_monitored_status
	ca_reply='+QCAINFO:PCC,400,75,LTEBAND1,1,176,-83'
	write_monitored_status
	expect "$(grep '^ca_error=' "$STATUS")" ca_error=changed
	expect "$(grep '^ca_last_' "$STATUS")" ''
	ca_reply=OK; write_monitored_status
	PORT=different ca_reply=ERROR
	write_monitored_status
	expect "$(grep '^ca_last_' "$STATUS")" ''
	expect "$writes" 0
}

ca_no_stale_search() {
	search_setup
	search_tick 0
	ca_reply=ERROR
	search_tick 30
	expect "$TARGET/$writes/$CA_COUNT" 1/0/
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=unavailable
	expect "$(grep '^ca_last_count=' "$STATUS")" ca_last_count=3
}

ca_main_loop() {
	echo "$clock" > "$WANTED"
	load_config() { ENABLED=$mode; }
	reachable=$lock
	scan='+QENG:neighbourcellintra,LTE,400,175,-10,-75
OK'
	ca_reply='+QCAINFO:PCC,400,75,LTEBAND1,1,175,-83
+QCAINFO:SCC,1300,100,LTEBAND3,2,55,-89
+QCAINFO:SCC,3600,50,LTEBAND8,2,41,-90
+QCAINFO:SCC,6300,25,LTEBAND20,2,0,-95
OK'
	sleep() {
		expect "$(grep '^ca_' "$STATUS")" 'ca_state=active
ca_count=4
ca_bandwidth=50'
		expect "$writes/$lock" '0/1,400,175'
		exit 0
	}
	for mode in 0 1; do
		( main ) || return 1
	done
}

ca_watched_only() {
	at() { echo "$1" >> "$HISTORY"; AT_OUT=OK; }
	S_ST=lte
	write_monitored_status
	echo "$((clock - 60))" > "$WANTED"
	write_monitored_status
	echo "$clock" > "$WANTED"
	S_ST=other; write_monitored_status
	S_ST=none; write_monitored_status
	expect "$(grep '^ca_' "$STATUS")" 'ca_state=waiting'
	S_ST=lte; write_monitored_status
	expect "$(cat "$HISTORY")" AT+QCAINFO
	expect "$(grep '^ca_' "$STATUS")" 'ca_state=inactive'
}

ca_settings() {
	uci() {
		case "$3" in
		auto-pci-cell-ca.main.ca_target) echo "$choice" ;;
		auto-pci-cell-ca.main.probe_timeout) echo 17 ;;
		auto-pci-cell-ca.main.ca_observe) echo "$window" ;;
		*) return 1 ;;
		esac
	}
	for choice in 0 2 3 4; do
		load_config
		expect "$CA_TARGET" "$choice"
	done
	for choice in '' 1 5 02 invalid; do
		load_config
		expect "$CA_TARGET" 0
	done
	for window in '' 4 121 bad; do
		load_config
		expect "$CA_OBSERVE" 17
	done
	window=23
	load_config
	expect "$CA_OBSERVE/$PROBE_WAIT" 23/17
}

ca_target_preference() {
	add_cell 55 525
	CA_TARGET=3 PROBE=0
	lock=1,525,55 reachable=1,525,55
	scan='+QENG:neighbourcellintra,LTE,400,175,-10,-75
OK'
	ca_reply='+QCAINFO:PCC,525,75,LTEBAND1,1,55,-83
+QCAINFO:SCC,1300,100,LTEBAND3,2,115,-89
+QCAINFO:SCC,3600,50,LTEBAND8,2,41,-90
OK'
	startup_target; read_serving; tick_on; write_monitored_status
	expect "$(grep '^ca_target=' "$STATUS")" ca_target=3
	expect "$(grep '^cell_2=' "$STATUS")" 'cell_2=55,525,active,1,3,'
	for ca_reply in OK ERROR; do
		clock=$((clock + 130))
		read_serving; tick_on; write_monitored_status
		expect "$TARGET/$writes" 2/0
	done
	# A different port or a higher target must not reuse this match.
	PORT=other
	ca_met 2; expect "$?" 1
	PORT=fake CA_TARGET=4
	ca_met 2; expect "$?" 1
	CA_TARGET=2
	ca_met 2; expect "$?" 0
	# An observed match can outrank the first cell, subject to call protection.
	lock=1,400,175 reachable=1,400,175
	startup_target; read_serving
	SEEN_2=2 clcc='+CLCC:1,0,0,0,0'
	look_up
	expect "$PENDING/$writes" 2/0
	clcc=OK GRACE=0 reachable=1,525,55
	look_up
	expect "$lock/$TARGET" '1,525,55/2'
	expect "$(cut -d'|' -f4 "$HISTORY")" ca_preferred
	# Auto restores the original order, with no need to edit the list.
	CA_TARGET=0 SEEN_1=2 reachable=1,400,175
	look_up
	expect "$lock/$TARGET" '1,400,175/1'
}

ca_probe_and_loss() {
	add_cell 55 525
	add_cell 66 650
	ca_peak 3 3
	CA_TARGET=3 reachable=$lock
	startup_target; read_serving
	LAST_NEIGH=$clock PROBE_SCHED=1 PROBE_FROM=00:00 PROBE_TO=00:00
	look_up
	expect "$writes" 0
	PROBE_SCHED=0
	look_up
	expect "$lock/$TARGET" '1,400,175/1'
	expect "$(cut -d'|' -f4 "$HISTORY")" probe
	expect "$FAILS_3" 1
	reachable=1,525,55
	on_loss
	expect "$lock/$TARGET" '1,525,55/2'
	clock=$((clock + RETRY))
	reachable=1,650,66
	on_loss
	expect "$lock/$TARGET" '1,650,66/3'
	expect "$writes" 4
}

search_setup() {
	N=0
	add_cell 252 525
	add_cell 240 1725
	add_cell 252 400
	add_cell 40 1725
	add_cell 41 1725
	CA_TARGET=4 lock=1,525,252 reachable=1,525,252 second=1,1725,240 third=1,400,252
	scan='+QENG:neighbourcellintra,LTE,1725,240,-10,-85
+QENG:neighbourcellintra,LTE,400,252,-10,-90
+QENG:neighbourcellintra,LTE,1725,40,-10,-135
+QENG:neighbourcellintra,LTE,525,46,-10,-78
OK'
	ca_reply='+QCAINFO:PCC,525,75,LTEBAND1,1,252,-89
+QCAINFO:SCC,1725,100,LTEBAND3,2,240,-83
+QCAINFO:SCC,400,50,LTEBAND1,2,252,-87
OK'
	second_reply='+QCAINFO:PCC,1725,100,LTEBAND3,1,240,-85
+QCAINFO:SCC,400,50,LTEBAND1,2,252,-89
+QCAINFO:SCC,525,75,LTEBAND1,2,252,-89
+QCAINFO:SCC,3650,50,LTEBAND8,2,175,-95
OK'
	third_reply=OK
	startup_target
}

search_tick() {
	clock=$((clock + $1))
	read_serving
	tick_on
	write_monitored_status
}

monitor_settings() {
	uci() {
		case "$3" in
		auto-pci-cell-ca.main.enabled) echo 1 ;;
		auto-pci-cell-ca.main.ca_target) echo 4 ;;
		auto-pci-cell-ca.main.probe) echo "$probe" ;;
		auto-pci-cell-ca.main.switch_mode) echo "$mode" ;;
		*) return 1 ;;
		esac
	}
	for mode in '' manual invalid; do
		probe=
		load_config
		expect "$SWITCH_MODE/$PROBE/$CA_TARGET" manual/0/4
		probe=1
		load_config
		expect "$SWITCH_MODE/$PROBE" manual/1
	done
	mode=auto
	load_config
	expect "$SWITCH_MODE/$PROBE" auto/1
}

monitor_only() {
	# Reproduce the router's open -> 240/1725 -> trial -> restore sequence.
	search_setup
	SWITCH_MODE=manual PROBE=1 lock=0 STARTED=0 TARGET=0
	serving_reply='+QENG:servingcell,NOCONN,LTE,FDD,413,01,A,240,1725,3,5,5,1,-85,-9,-62,12
OK'
	second_reply=OK
	ca_reply=OK
	scan='+QENG:neighbourcellintra,LTE,1725,40,-10,-86
OK'
	search_tick 0; search_tick 30; search_tick 3600
	expect "$STATE/$CA_SEARCH/$writes/$lock" monitoring/manual/0/0
	expect "$(grep '^switch_mode=' "$STATUS")" switch_mode=manual
	expect "$(grep '^priority=' "$STATUS")" priority=2
	expect "$(grep '^ca_state=' "$STATUS")" ca_state=inactive
	expect "$(grep '^cell_4=' "$STATUS")" 'cell_4=40,1725,available,0,0,'
	test ! -e "$ORIG" || return 1
	test ! -e "$HISTORY" || return 1
	# No automatic re-lock, fallback to another cell or unlock on service loss.
	serving_reply= lock=1,333,88
	search_tick 0; search_tick 30; search_tick 600
	expect "$writes/$lock" '0/1,333,88'
	lock=$second
	search_tick 60; search_tick 60
	expect "$STATE/$writes/$lock" 'monitoring/0/1,1725,240'
	lock=0
	search_tick 60; search_tick 60
	expect "$STATE/$writes/$lock" 'monitoring/0/0'
	CA_TARGET=0
	search_tick 300; search_tick 300
	expect "$writes" 0
}

manual_pass() {
	search_setup
	SWITCH_MODE=manual PROBE=0
	: > "$RUN/pause_search"
	search_tick 0; search_tick 60
	expect "$STATE/$CA_SEARCH/$writes" monitoring/manual/0
	echo "$clock" > "$RUN/restart_search"
	search_tick 0
	expect "$CA_SEARCH/$writes" observing/0
	search_tick 30
	expect "$STATE/$CA_SEARCH/$writes/$lock" 'monitoring/met/1/1,1725,240'
	second_reply=OK
	search_tick 600; search_tick 600
	expect "$CA_SEARCH/$writes/$lock" 'met/1/1,1725,240'
	lock=0
	search_tick 600
	expect "$writes/$lock" 1/0
}

manual_open() {
	# A single listed candidate is eligible if the starting cell is unlisted.
	search_setup
	SWITCH_MODE=manual PROBE=0 lock=0 TARGET=0 STARTED=0 N=0
	add_cell 240 1725
	ca_reply=OK second_reply=OK
	search_tick 0
	echo "$clock" > "$RUN/restart_search"
	search_tick 0; search_tick 30; search_tick 300
	expect "$CA_SEARCH/$writes/$lock" complete/2/0
	expect "$(cut -d'|' -f2,3,4,6 "$HISTORY")" 'open|240/1725|ca_probe|ca_miss'
	search_tick 600
	expect "$STATE/$writes" monitoring/2
}

manual_no_reopen() {
	search_setup
	SWITCH_MODE=manual PROBE=1 scan='+QENG:neighbourcellinter,LTE,525,46,-10,-81
OK'
	ca_reply=OK
	search_tick 0
	echo "$clock" > "$RUN/restart_search"
	search_tick 0; search_tick 30
	expect "$CA_SEARCH/$writes" no_candidates/0
	scan='+QENG:neighbourcellinter,LTE,1725,240,-10,-85
OK'
	search_tick 30; search_tick 30; search_tick 600
	expect "$CA_SEARCH/$writes" no_candidates/0
	echo "$clock" > "$RUN/restart_search"
	search_tick 0; search_tick 30
	expect "$CA_SEARCH/$writes" met/1
}

manual_guards() {
	search_setup
	SWITCH_MODE=manual
	search_tick 0
	for t in '' 2 100000 bad; do
		echo "$t" > "$RUN/restart_search"
		search_tick 0; search_tick 30
		test ! -f "$RUN/restart_search" || return 1
		expect "$writes" 0
	done
	echo "$clock" > "$RUN/restart_search"
	search_tick 0
	paused=1; search_tick 30
	paused=0; search_tick 30; search_tick 600
	expect "$writes" 0
	echo "$clock" > "$RUN/restart_search"
	search_tick 0
	reset_search
	search_tick 30; search_tick 600
	expect "$writes" 0
	echo "$clock" > "$RUN/restart_search"
	peer=1; search_tick 0
	peer=0 PORT=fake; search_tick 0; search_tick 30
	expect "$writes" 0
}

manual_backup_failure() {
	search_setup
	SWITCH_MODE=manual
	search_tick 0
	echo "$clock" > "$RUN/restart_search"
	search_tick 0
	# If the lock can no longer be verified, a new click is required.
	bad_reads=3
	search_tick 30
	expect "$STATE/$MANUAL_PASS/$writes" lock_unknown/0/0
	search_tick 30; search_tick 600
	expect "$CA_SEARCH/$writes" manual/0
}

manual_interrupted() {
	search_setup
	SWITCH_MODE=manual
	search_tick 0
	echo "$clock" > "$RUN/restart_search"
	search_tick 0
	# An interrupted attempt may roll back only its own temporary lock.
	( data_up() { exit 0; }; search_tick 30 )
	test -s "$TRIAL" || return 1
	lock=$second STARTED=0 TARGET=0
	reset_search
	search_tick 0; search_tick 30; search_tick 600
	expect "$STATE/$CA_SEARCH/$lock/$writes" 'monitoring/manual/1,525,252/1'
	test ! -e "$TRIAL"
}

monitor_empty() {
	search_setup
	SWITCH_MODE=manual N=0
	search_tick 0; search_tick 3600
	expect "$STATE/$CA_COUNT/$writes" no_cells/3/0
	expect "$(grep '^ca_bandwidth=' "$STATUS")" ca_bandwidth=45
	expect "$(grep '^priority=' "$STATUS")" priority=0
}

search_from_first() {
	search_setup
	search_tick 0
	expect "$(grep '^ca_bandwidth=' "$STATUS")/$writes" 'ca_bandwidth=45/0'
	expect "$(grep '^cell_1=' "$STATUS")" 'cell_1=252,525,active,0,3,'
	expect "$(grep '^cell_2=' "$STATUS")" 'cell_2=240,1725,available,0,0,'
	search_tick 30
	expect "$TARGET/$lock/$writes" '2/1,1725,240/1'
	expect "$(grep '^ca_count=' "$STATUS")" ca_count=4
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=met
	expect "$(grep '^cell_2=' "$STATUS")" 'cell_2=240,1725,active,1,4,ok'
	expect "$(cut -d'|' -f4,6 "$HISTORY")" 'ca_probe|ok'
	expect "$(cat "$ORIG")" '1,525,252'
	second_reply=OK
	search_tick 600
	expect "$TARGET/$writes" 2/1
	expect "$(grep '^ca_state=' "$STATUS")" ca_state=inactive
	expect "$(grep '^cell_2=' "$STATUS")" 'cell_2=240,1725,active,1,4,ok'
}

cell_observations() {
	search_setup
	# A working 2CA trial misses 4CA. A failed lock produces no CA evidence.
	second_reply='+QCAINFO:PCC,1725,100,LTEBAND3,1,240,-85
+QCAINFO:SCC,525,75,LTEBAND1,2,252,-89
OK'
	third=missing
	data_up() {
		if [ "$lock" = "$second" ]; then
			expect "$(grep '^cell_2=' "$STATUS")" 'cell_2=240,1725,available,0,0,testing'
		fi
		return 0
	}
	search_tick 0; search_tick 30
	expect "$(grep '^cell_2=' "$STATUS")" 'cell_2=240,1725,available,0,2,ca_miss'
	search_tick 300
	expect "$(grep '^cell_3=' "$STATUS")" 'cell_3=252,400,unavailable,0,0,failed'
	expect "$lock/$TARGET" '1,525,252/1'
	PORT=different
	write_status
	expect "$(grep '^cell_2=' "$STATUS")" 'cell_2=240,1725,available,0,0,'
}

search_once() {
	search_setup
	second_reply=OK third_reply=ERROR
	search_tick 0
	search_tick 30
	expect "$lock/$writes/$TARGET/$FAILS_2" '1,525,252/2/1/0'
	expect "$(grep '^ca_count=' "$STATUS")" ca_count=3
	search_tick 30
	expect "$writes" 2
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=waiting
	search_tick 300
	search_tick 600
	search_tick 3600
	expect "$lock/$writes/$TARGET" '1,525,252/4/1'
	expect "$(cut -d'|' -f3,4,6 "$HISTORY")" '240/1725|ca_probe|ca_miss
252/400|ca_probe|ca_unknown'
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=complete
	expect "$(grep '^ca_tried=' "$STATUS")" ca_tried=2
	expect "$(grep '^cell_2=' "$STATUS")" 'cell_2=240,1725,available,0,1,ca_miss'
	expect "$(grep '^cell_3=' "$STATUS")" 'cell_3=252,400,available,0,0,ca_unknown'
	: > "$RUN/restart_search"
	search_tick 0
	expect "$(grep '^cell_3=' "$STATUS")" 'cell_3=252,400,available,0,0,'
	search_tick 30
	expect "$writes" 6
	[ ! -f "$RUN/restart_search" ]
}

search_late_cell() {
	search_setup
	second_reply=OK third_reply=OK
	# Three alternatives missed. PCI 41 was absent until after completion.
	scan='+QENG:neighbourcellinter,LTE,1725,40,-10,-92
OK'
	search_tick 0; search_tick 30; search_tick 300; search_tick 300; search_tick 300
	expect "$CA_SEARCH/$CA_TRIED/$writes" complete/3/6
	scan='+QENG:neighbourcellinter,LTE,1725,41,-10,-82
OK'
	search_tick 30; search_tick 5
	expect "$SEEN_5/$CA_TRIED/$writes" 1/3/6
	# A missing observation breaks the streak. Repeated ticks do not
	# manufacture a second sighting from the last neighbour scan.
	late=$scan
	scan='+QENG:neighbourcellinter,LTE,525,46,-10,-81
OK'
	search_tick 30
	scan=$late
	search_tick 30; search_tick 5
	expect "$SEEN_5/$CA_TRIED/$writes" 1/3/6
	search_tick 30; search_tick 300; search_tick 3600
	expect "$CA_SEARCH/$CA_TRIED/$writes" complete/4/8
	expect "$(cut -d'|' -f3 "$HISTORY")" '240/1725
252/400
40/1725
41/1725'
}

search_late_guards() {
	search_setup
	ca_reply=OK scan='+QENG:neighbourcellinter,LTE,525,46,-10,-81
OK'
	search_tick 0; search_tick 30
	expect "$CA_SEARCH/$writes" no_candidates/0
	empty=$scan
	scan='+QENG:neighbourcellinter,LTE,1725,240,-10,-82
OK'
	late=$scan
	LAST_PROBE=$clock
	search_tick 30; search_tick 30
	expect "$CA_SEARCH/$writes" waiting/0
	PROBE_SCHED=1 PROBE_FROM=00:00 PROBE_TO=00:00
	search_tick 300
	expect "$CA_SEARCH/$writes" scheduled/0
	PROBE_SCHED=0 clcc='+CLCC:1,0,0,0,0'
	search_tick 30
	expect "$CA_SEARCH/$PENDING/$writes" protected/2/0
	# The proposed cell disappeared during the call.
	clcc=OK GRACE=0 scan=$empty
	search_tick 5
	expect "$PENDING/$CA_NEXT/$writes" 0//0
	scan=$late
	search_tick 30; search_tick 30
	expect "$CA_SEARCH/$writes" met/1
	second_reply=OK scan='+QENG:neighbourcellinter,LTE,400,252,-10,-82
OK'
	search_tick 300; search_tick 300
	expect "$CA_SEARCH/$writes" met/1
	# A new manual pass starts on the current lock. If loss recovery
	# moves to a different primary, never auto-probe this starting cell.
	: > "$RUN/restart_search"
	scan=$empty
	search_tick 0; search_tick 30
	lock=$third
	startup_target
	scan=$late
	search_tick 300; search_tick 300
	expect "$CA_SEARCH/$writes" no_candidates/1
	CA_SEARCH=interrupted
	scan='+QENG:neighbourcellinter,LTE,525,252,-10,-82
OK'
	search_tick 300; search_tick 300
	expect "$CA_SEARCH/$writes" interrupted/1
}

search_guards() {
	search_setup
	PROBE=0
	search_tick 0; search_tick 300
	expect "$writes" 0
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=disabled
	PROBE=1 PROBE_SCHED=1 PROBE_FROM=00:00 PROBE_TO=00:00
	search_tick 0; search_tick 300
	expect "$writes" 0
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=scheduled
	PROBE_SCHED=0 clcc='+CLCC:1,0,0,0,0'
	search_tick 300
	expect "$writes/$PENDING" 0/2
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=protected
	clcc=OK GRACE=0
	search_tick 5
	expect "$lock/$writes" '1,1725,240/1'
}

search_data_failure() {
	search_setup
	data_rc=1
	search_tick 0; search_tick 30
	expect "$TARGET/$writes/$lock" '1/2/1,525,252'
	expect "$(cut -d'|' -f6 "$HISTORY")" ca_data
	expect "$(grep '^cell_2=' "$STATUS")" 'cell_2=240,1725,available,0,0,ca_data'
	if ca_met 2; then return 1; fi
	data_rc=0
	search_tick 30
	expect "$writes" 2
}

search_minimum() {
	search_setup
	CA_TARGET=2 ca_reply=OK
	search_tick 0; search_tick 30
	expect "$TARGET/$writes" 2/1
	expect "$(grep '^ca_count=' "$STATUS")" ca_count=4
}

search_skip() {
	search_setup
	ca_reply=ERROR
	search_tick 0; search_tick 300
	expect "$writes" 0
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=unavailable
	ca_reply=OK scan='+QENG:neighbourcellintra,LTE,525,46,-10,-77
OK'
	search_tick 0; search_tick 300
	expect "$writes" 0
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=no_candidates
}

search_active_secondary() {
	search_setup
	# The network may list a carrier in QCAINFO but omit it from QENG.
	scan='+QENG:neighbourcellintra,LTE,525,46,-10,-77
OK'
	search_tick 0; search_tick 30
	expect "$TARGET/$lock/$writes" '2/1,1725,240/1'
}

search_secondary_fallback() {
	search_setup
	# QENG can list the same pair as QCAINFO without a usable RSRP.
	# Neither duplicate rows nor the SCC count as extra observations.
	scan='+QENG:neighbourcellinter,LTE,1725,240,-10,-
+QENG:neighbourcellinter,LTE,1725,240,-10,-32768
+QENG:neighbourcellinter,LTE,400,252,-10,-90
+QENG:neighbourcellinter,LTE,400,252,-10,-
OK'
	search_tick 0
	expect "$SEEN_2/$SEEN_3/$writes" 1/1/0
	expect "$NEIGH_LIST" '1725:240:-83 400:252:-90'
	search_tick 30
	expect "$TARGET/$lock/$writes" '2/1,1725,240/1'
}

search_interrupted() {
	search_setup
	search_tick 0
	# Simulate procd stopping the daemon after the trial lock was applied.
	( data_up() { exit 0; }; search_tick 30 )
	lock=$second
	STARTED=0 TARGET=0
	peer=1
	search_tick 30
	expect "$lock/$writes" '1,1725,240/0'
	peer=0 PORT=fake
	search_tick 30
	expect "$lock/$writes" '1,525,252/1'
	[ ! -e "$RUN/ca_trial" ]
}

search_peer_change() {
	search_setup
	search_tick 0
	( data_up() { exit 0; }; search_tick 30 )
	# A different lock deliberately left by another controller must stay.
	lock=$third STARTED=0 TARGET=0
	search_tick 30
	expect "$lock/$writes" '1,400,252/0'
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=interrupted
	[ ! -e "$RUN/ca_trial" ]
}

trial_ownership() {
	search_setup
	second_reply=OK
	data_up() { clcc='+CLCC:1,0,0,0,0'; return 0; }
	search_tick 0; search_tick 30
	expect "$lock/$writes/$ROLLBACK" '1,1725,240/1/1,525,252'
	clcc=OK GRACE=0
	PORT=other
	search_tick 30
	expect "$lock/$writes/$STATE" '1,1725,240/1/modem_mismatch'
	PORT=fake
	# The port now talks to another device with an identical temporary lock.
	modem_id=543210987654321
	search_tick 30
	expect "$lock/$writes" '1,1725,240/1'
	[ -f "$TRIAL" ] || return 1
	# While waiting, a user selected a different lock on the original modem.
	modem_id=123456789012345 lock=$third
	search_tick 30; search_tick 30; search_tick 600
	expect "$lock/$writes/$ROLLBACK" '1,400,252/1/'
	expect "$STATE/$CA_SEARCH" 'lock_conflict/interrupted'
	[ ! -f "$TRIAL" ]
}

search_delayed_rollback() {
	search_setup
	second_reply=OK
	data_up() { clcc='+CLCC:1,0,0,0,0'; return 0; }
	search_tick 0; search_tick 30
	expect "$lock/$writes/$ROLLBACK" '1,1725,240/1/1,525,252'
	expect "$(grep '^ca_search=' "$STATUS")" ca_search=restoring
	peer=1; search_tick 5
	expect "$lock/$writes" '1,1725,240/1'
	peer=0 PORT=fake clcc=OK GRACE=0
	search_tick 30
	expect "$lock/$writes" '1,525,252/2'
}

ca_ranking() {
	add_cell 55 525
	add_cell 66 650
	add_cell 77 750
	CA_TARGET=3 TARGET=4
	ca_peak 2 4
	ca_peak 3 3
	ca_peak 2 2
	rank_cells better
	expect "$R" ' 2 3 1'
	CA_TARGET=4
	rank_cells better
	expect "$R" ' 2 1 3'
	CA_TARGET=3
	# Preserve the selected minimum across list reordering. Match by pair.
	N=0
	add_cell 66 650
	add_cell 55 525
	add_cell 175 400
	add_cell 77 750
	rank_cells better
	expect "$R" ' 1 2 3'
	TARGET=2
	rank_cells better
	expect "$R" ' 1'
	# With no listed match the preference must not create extra probes.
	PORT=other TARGET=1
	rank_cells better
	expect "$R" ''
}

failed=0
for test in backup_failure fallback retry_rollback existing_backup empty_list empty_reply delayed_data \
	manual_check test_guards upgrade_pause upgrade_priority pause_during_switch cancel_stale_move \
	monitor_settings monitor_only manual_pass manual_open manual_no_reopen manual_guards manual_interrupted manual_backup_failure monitor_empty \
	foreign_lock manual_unlock no_backup_release invalid_backup modem_owner trial_ownership \
	weak_call idle_snapshot observation_window search_late_cell search_late_guards search_secondary_fallback \
	call_states phone_grace switch_history disabled firmware_pause peer_pause peer_handoff peer_removed single_failure schedules \
	neighbour_expiry canonical_cells network_transports network_radio network_operator ca_active ca_idle ca_errors ca_main_loop ca_watched_only \
	ca_transient ca_noisy ca_last_confirmed ca_no_stale_search \
	ca_settings ca_target_preference ca_probe_and_loss ca_ranking cell_observations search_from_first search_once \
	search_guards search_data_failure search_minimum search_skip search_active_secondary \
	search_interrupted search_peer_change search_delayed_rollback; do
	rm -f "$ORIG" "$ORIG.modem" "$APC_PEER_ORIG" "$FXS_STATE" "$HISTORY" "$STATUS" "$WANTED" "$RUN/restart_search" "$RUN/ca_trial" "$RUN/test_internet" "$RUN/pause_search" "$dir"/peak-*
	if ( "$test" ); then
		echo "ok $test"
	else
		echo "FAIL $test"
		failed=1
	fi
done
exit "$failed"
