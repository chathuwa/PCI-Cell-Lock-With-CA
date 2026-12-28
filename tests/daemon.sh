#!/bin/sh
# Run from the project root. Exercise the daemon with a simulated modem and clock.
dir=$(mktemp -d) || exit 1
trap 'rm -f "$dir/defs" "$dir/phone" "$dir/status" "$dir/history" "$dir/original" "$dir/wanted"; rmdir "$dir"' EXIT
sed '/^case "\$1" in$/,$d' files/auto-pci-cell > "$dir/defs" || exit 1
APC_RUN="$dir" APC_DATA="$dir" APC_FXS_STATE="$dir/phone" APC_RJ11_STATE="$dir/none"
. "$dir/defs"

now() { NOW=$clock; }
sleep() { clock=$((clock + $1)); }
sync() { :; }
log() { :; }
ps() { :; }
pidof() { [ "$1" = fxsd ]; }
uci() { return 1; }
fix_data() { return "$data_rc"; }
other_lock_on() { [ "$paused" = 1 ]; }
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
		case "$lock" in
		0) serving=55,525 ;;
		"$reachable") serving=${lock##*,},${lock#*,}; serving=${serving%,*} ;;
		*) AT_OUT='+QENG:servingcell,SEARCH'; return 0 ;;
		esac
		AT_OUT="+QENG:servingcell,NOCONN,LTE,FDD,1,2,A,$serving,1,2,3,4,-80,-9,-60,10" ;;
	'AT+QENG="neighbourcell"') AT_OUT=$scan ;;
	'AT+CLCC') AT_OUT=$clcc ;;
	'AT+CPMS?') AT_OUT='+CPMS:ME,0,20' ;;
	*) return 1 ;;
	esac
	return 0
}

clock=1000 lock=1,400,175 bad_reads=0 writes=0 reachable= clcc=OK scan=OK data_rc=0 paused=0
PORT=fake ENABLED=1 GRACE=5 SMS_HOLD=20 LOST_SECS=10 MIN_RSRP=-125 RETRY=60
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
	data_up() { return 0; }
	clock=$((clock + 120))
	tick_on
	expect "$DATA_STATE" up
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

failed=0
for test in backup_failure fallback retry_rollback existing_backup empty_list empty_reply delayed_data \
	pause_during_switch cancel_stale_move \
	foreign_lock manual_unlock no_backup_release invalid_backup \
	call_states phone_grace switch_history disabled firmware_pause single_failure schedules \
	neighbour_expiry canonical_cells; do
	rm -f "$ORIG" "$FXS_STATE" "$HISTORY" "$STATUS" "$WANTED"
	if ( "$test" ); then
		echo "ok $test"
	else
		echo "FAIL $test"
		failed=1
	fi
done
exit "$failed"
