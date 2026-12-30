#!/bin/sh
# Exercise the daemon's network decisions without contacting a modem or the network.
cd "$(dirname "$0")/.." || exit 1
dir=$(mktemp -d) || exit 1
trap 'rm -f "$dir/defs" "$dir/setopt.sh" "$dir/helper"; rmdir "$dir"' EXIT
sed '/^case "\$1" in$/,$d' files/auto-pci-cell > "$dir/defs" || exit 1
APC_PEER_ORIG="$dir/peer"
. "$dir/defs"
PEER_INIT="$dir/defs"
G5_AT=$dir/atcmd.sh
printf '%s\n' '#!/bin/sh' 'echo "$1" > "${0%/*}/helper"' > "$dir/setopt.sh"
chmod +x "$dir/setopt.sh"

failures=0
expect() {
	if [ "$1" != "$2" ]; then
		echo "FAIL $3 (expected '$2', got '$1')" >&2
		failures=$((failures + 1))
	fi
}

clock=1000 blocked=0 interfaces= calls= PORT=test
now() { NOW=$clock; }
sleep() { clock=$((clock + $1)); }
log() { :; }
uci() {
	case "$3" in
	pcilock.cfg.enabled) echo "$blocked" ;;
	auto-pci-cell.main.enabled) echo "${peer:-0}" ;;
	*) return 1 ;;
	esac
}
ubus() {
	local name IFS=' '
	for name in $interfaces; do echo "network.interface.$name"; done
}
ifstatus() {
	case "$1" in
	first) echo wwan0 ;;
	second) echo wwan1 ;;
	lan) echo br-lan ;;
	esac
}
jsonfilter() { read -r value; echo "$value"; }
ifup() { calls="${calls}$1 "; return "${ifup_rc:-0}"; }
at() { [ "$1" = 'AT+CGPADDR' ] || return 1; AT_OUT="+CGPADDR:1,$modem_ip"; }
ip() {
	echo '1: wwan0 inet 10.0.0.1/24'
	echo '2: wwan1@usb0 inet 10.0.0.2/24'
}

has_curl=0 has_ping=1 ping_rc=1 curl_rc=1
command() {
	case "$2" in
	curl) [ "$has_curl" = 1 ] ;;
	ping) [ "$has_ping" = 1 ] ;;
	*) return 1 ;;
	esac
}
ping() {
	case " $* " in *" -I $wanted_dev "*) return "$ping_rc" ;; *) return 1 ;; esac
}
curl() {
	case " $* " in *" --interface $wanted_dev "*) ;; *) return 1 ;; esac
	# A timed-out transfer can still report a nonzero connection time.
	case " $* " in *" -w "*) [ "$curl_rc" = 0 ] || echo 0.3 ;; esac
	return "$curl_rc"
}

interfaces=lan
data_up; expect "$?" 2 'no mobile interface is unverified'
fix_data; expect "$?" 2 'repair reports unverifiable connectivity'
expect "$calls" '' 'no reconnect without a mobile interface'
interfaces='lan first' wanted_dev=wwan0
data_up; expect "$?" 1 'failed ping with no curl is a failed check'
ping_rc=0
data_up; expect "$?" 0 'a single mobile interface works without curl'
has_ping=0
data_up; expect "$?" 2 'no installed probe is unverified'
has_curl=1 curl_rc=0 ping_rc=1
data_up; expect "$?" 0 'a successful curl needs no minimum latency'
curl_rc=28
data_up; expect "$?" 1 'a timed-out curl does not count as success'

has_curl=0 has_ping=1 ping_rc=0 interfaces='first second'
data_up; expect "$?" 2 'two unmapped mobile interfaces are ambiguous'
(
	failures=0
	# A different modem can be the only one up while ours is attaching.
	interfaces=first wanted_dev=wwan0 modem_ip=10.0.0.3
	for modem_ip in 0.0.0.0 '' 10.0.0.3; do
		check_data map
		data_up; expect "$?" 2 'a modem still attaching cannot use the sole remaining interface'
	done
	check_data
	data_up; expect "$?" 2 'a known but unmatched address cannot validate another modem'
	reconnect; expect "$?" 2 'a known but unmatched address cannot reconnect another modem'
	expect "$calls" '' 'wrong modem remained untouched'
	modem_ip=10.0.0.1
	check_data
	data_up; expect "$?" 0 'data verification resumes once the modem address matches'
	modem_ip=10.0.0.3
	check_data
	data_up; expect "$?" 2 'a stale address is not proof of current connectivity'
	[ "$failures" = 0 ]
) || failures=$((failures+1))
modem_ip=10.0.0.2 wanted_dev=wwan1
check_data
data_up; expect "$?" 0 'probe follows the matching modem IP on the second interface'
modem_ip=10.0.0.3
check_data
clock=$((clock + 30))
check_data
expect "$calls" 'second ' 'stale IP reconnects only the previously matched interface'
interfaces=first calls=
data_up; expect "$?" 2 'a missing matched interface must not fall back to the other modem'
modem_ip=10.0.0.2
check_data
data_up; expect "$?" 2 'a device with no corresponding logical interface stays unverified'
reconnect
expect "$calls" '' 'no reconnect of a different modem'

interfaces='first second' blocked=1 ping_rc=1
check_data
modem_ip=10.0.0.3
reconnect
clock=$((clock + 200))
check_data
clock=$((clock + 30))
check_data
expect "$calls" '' 'firmware lock suppresses both reconnect paths'
blocked=0 peer=1 calls=
reconnect
expect "$?" 2 'original Auto Pci Cell suppresses reconnect'
expect "$calls" '' 'original Auto Pci Cell keeps control of the interface'
peer=0 calls=
modem_ip=10.0.0.2
check_data
fix_data; expect "$?" 1 'failed probes after reconnect must be reported'
expect "$calls" 'second ' 'repair reconnects the matched interface once'
ping_rc=0
fix_data; expect "$?" 0 'working connectivity passes the repair check'
expect "$calls" 'second ' 'working connectivity needs no additional reconnect'
ifup_rc=7 ping_rc=1
fix_data; expect "$?" 1 'ifup errors yield a failed repair, regardless of exit code'
ifup_rc=0

PORT=5gmodem interfaces=first calls=
blocked=1
reconnect
expect "$([ -f "$dir/helper" ] && echo yes)" '' 'firmware lock suppresses the 5G Modem helper'
blocked=0
reconnect
expect "$(cat "$dir/helper" 2>/dev/null)" reconnect '5G Modem uses its own helper'
expect "$calls" '' '5G Modem does not also call ifup'

[ "$failures" = 0 ] || exit 1
echo 'Data checks passed'
