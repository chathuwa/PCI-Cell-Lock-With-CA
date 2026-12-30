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

clock=1000 interfaces= calls= PORT=test link=true
now() { NOW=$clock; }
sleep() { clock=$((clock + $1)); }
log() { :; }
uci() { echo 0; }
ubus() {
	local name IFS=' '
	for name in $interfaces; do echo "network.interface.$name"; done
}
ifstatus() {
	case "$1" in
	first) echo "wwan0 $link" ;;
	second) echo "wwan1 $link" ;;
	lan) echo 'br-lan true' ;;
	esac
}
jsonfilter() {
	IFS=' ' read -r dev up
	case "$2" in
	@.up) echo "$up" ;;
	@.l3_device) echo "$dev" ;;
	esac
}
ifup() { calls="${calls}$1 "; }
at() { [ "$1" = 'AT+CGPADDR' ] || return 1; AT_OUT="+CGPADDR:1,$modem_ip"; }
ip() {
	echo '1: wwan0 inet 10.0.0.1/24'
	echo '2: wwan1@usb0 inet 10.0.0.2/24'
}

has_curl=0 has_ping=1 ping_rc=1 curl_rc=0
command() {
	case "$2" in
	curl) [ "$has_curl" = 1 ] ;;
	ping) [ "$has_ping" = 1 ] ;;
	*) return 1 ;;
	esac
}
ping() {
	ping_count=$((ping_count + 1))
	case " $* " in *" -I $wanted_dev "*) return "$ping_rc" ;; *) return 1 ;; esac
}
curl() {
	local IFS=' '
	[ "$1" = -q ] || return 1
	case " $* " in *" --interface $wanted_dev "*) ;; *) return 1 ;; esac
	case " $* " in *" --max-time 3 "*) ;; *) return 1 ;; esac
	case " $* " in
	*" https://www.gstatic.com/generate_204 "*) echo "$google" ;;
	*" http://cp.cloudflare.com/generate_204 "*) echo "$cloudflare" ;;
	*) return 1 ;;
	esac
	return "$curl_rc"
}

interfaces=lan
data_up; expect "$?/$DATA_DETAIL" 2/no_device 'no mobile interface is unverified'
interfaces='lan first' wanted_dev=wwan0
data_up; expect "$?/$DATA_DETAIL" 1/no_web 'blocked ICMP with no curl is inconclusive'
ping_rc=0
data_up; expect "$?/$DATA_DETAIL" 0/ 'a single mobile interface works without curl'
has_ping=0
data_up; expect "$?/$DATA_DETAIL" 2/no_tools 'no installed probe is unverified'
has_curl=1 has_ping=1 ping_rc=1 ping_count=0 google=204 cloudflare=500
data_up; expect "$?/$ping_count" 0/0 'HTTPS can verify browsing with blocked ping'
google=302 cloudflare=204
data_up; expect "$?/$ping_count" 0/0 'independent web endpoint works after a redirect'
google=200 cloudflare=403
data_up; expect "$?/$DATA_DETAIL/$ping_count" 1/probes/1 'captive portal and proxy errors do not count'
google=204 cloudflare=204 curl_rc=28
data_up; expect "$?" 1 'a timed-out transfer never counts even with HTTP 204'
ping_rc=0
data_up; expect "$?" 0 'ping can succeed after blocked web tests'

interfaces='first second'
data_up; expect "$?" 2 'two unmapped mobile interfaces are ambiguous'
interfaces=first
for modem_ip in 0.0.0.0 '' 10.0.0.3; do
	check_data
	data_up; expect "$?/$DATA_DETAIL" 2/address 'an attaching modem cannot use the other interface'
done
modem_ip=10.0.0.1
check_data
data_up; expect "$?" 0 'verification resumes when the modem address matches'
interfaces='first second' modem_ip=10.0.0.2 wanted_dev=wwan1
check_data
data_up; expect "$?" 0 'probe follows the matching modem address on the second interface'
modem_ip=10.0.0.3
check_data
clock=$((clock + 30))
check_data
data_up; expect "$?" 2 'stale address is not proof of current connectivity'
expect "$calls" '' 'stale IP leaves the interface alone'
link=false
verify_data
expect "$DATA_STATE" down 'netifd confirms a previously mapped mobile interface is down'
interfaces=first link=true
data_up; expect "$?" 2 'no fallback to the other modem when matched interface disappears'
modem_ip=10.0.0.2
check_data
data_up; expect "$?" 2 'a device with no matching logical interface stays unverified'
interfaces='first second' ping_rc=1
verify_data
expect "$DATA_STATE/$SWITCH_RESULT" failed/data_failed 'failed probes are inconclusive'
expect "$calls" '' 'failed probes cannot bring down the interface'
ping_rc=0
verify_data
expect "$DATA_STATE/$SWITCH_RESULT" up/ok 'working data after a switch'
PORT=5gmodem interfaces=first modem_ip=10.0.0.1 wanted_dev=wwan0 ping_rc=1
verify_data
expect "$DATA_STATE" failed '5G Modem probe failure'
expect "$([ -f "$dir/helper" ] && echo yes)" '' '5G Modem reconnect helper never runs'
expect "$calls" '' 'no network restart on any failure'
if grep -Eq '(^|[[:space:]/])(ifup|ifdown|setopt\.sh)([[:space:]"]|$)' files/auto-pci-cell; then
	echo 'FAIL mobile checks must leave network management to the router' >&2
	exit 1
fi

[ "$failures" = 0 ] || exit 1
echo 'Data checks passed'
