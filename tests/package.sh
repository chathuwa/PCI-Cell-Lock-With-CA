#!/bin/sh
# Build an IPK with a local SDK fixture and exercise the package hooks offline.
set -eu
cd "$(dirname "$0")/.."
# The fixture substitutes these paths into build.sh. Keep them free of
# spaces even when the checkout path contains spaces.
box=$(mktemp -d /tmp/auto-pci-package.XXXXXX)
trap 'case "$box" in /tmp/auto-pci-package.??????) rm -rf "$box" ;; esac' EXIT
src=$box/src
sdk=$box/cache/openwrt-sdk-test
dist=$src/dist
mkdir -p "$dist" "$box/tools" "$box/cache" "$box/launch/package/auto-pci-cell-ca"
cp -R Makefile files "$src/"
version=$(sed -n 's/^PKG_VERSION:=//p' Makefile)
release=$(sed -n 's/^PKG_RELEASE:=//p' Makefile)
export apk_name="auto-pci-cell-ca-$version-r$release.apk"
ipk_name="auto-pci-cell-ca_$version-${release}_all.ipk"
original_apk="auto-pci-cell-$version-r$release.apk"
original_ipk="auto-pci-cell_$version-${release}_all.ipk"
sed "s|/src/|$src/|g; s|/cache/|$box/cache/|g" build.sh > "$src/build.sh"
cat > "$box/tools/make" <<'EOF'
#!/bin/sh
if [ "$1" = defconfig ]; then touch .config; fi
case "$1" in
defconfig|package/auto-pci-cell-ca/clean|package/auto-pci-cell-ca/compile) ;;
*) echo "Unexpected make target $1" >&2; exit 1 ;;
esac
if [ "$1" = package/auto-pci-cell-ca/compile ] && [ "$produce" = 1 ]; then
	echo fresh > "bin/packages/$apk_name"
fi
EOF
chmod +x "$box/tools/make"
export PATH="$box/tools:$PATH" produce=1
failures=0
fail() {
	echo "FAIL $1" >&2
	failures=$((failures + 1))
}
build() {
	(cd "$box/launch" && sh "$src/build.sh") > "$box/log" 2>&1
}

# No SDK must fail before modifying the caller's package tree or config.
touch "$box/launch/package/auto-pci-cell-ca/mine" "$box/launch/.config"
mkdir -p "$box/launch/feeds/luci" "$box/launch/bin/packages"
if build; then fail 'build succeeded without an SDK'; fi
[ -f "$box/launch/package/auto-pci-cell-ca/mine" ] && [ ! -s "$box/launch/.config" ] ||
	fail 'missing SDK modified the calling directory'

mkdir -p "$sdk/bin/packages" "$sdk/package" "$sdk/scripts" "$sdk/feeds/luci"
if build; then fail 'build accepted an incomplete SDK directory'; fi
[ ! -f "$sdk/.config" ] || fail 'build modified an incomplete SDK'
touch "$sdk/Makefile"
printf '#!/bin/sh\nexit 0\n' > "$sdk/scripts/feeds"
chmod +x "$sdk/scripts/feeds"
echo stale > "$sdk/bin/packages/$apk_name"
echo old > "$sdk/bin/packages/auto-pci-cell-ca-0.4.1-r1.apk"
# A cached SDK and output directory can also contain the original app.
mkdir "$sdk/package/auto-pci-cell"
echo original > "$sdk/package/auto-pci-cell/Makefile"
echo CONFIG_PACKAGE_auto-pci-cell=y > "$sdk/.config"
echo original > "$sdk/bin/packages/$original_apk"
echo original > "$dist/$original_apk"
echo original > "$dist/$original_ipk"
echo keep > "$dist/other.apk"
echo keep > "$dist/other.ipk"
produce=0
if build; then fail 'build succeeded with only stale APKs'; fi
mkdir "$box/cache/openwrt-sdk-incomplete"
produce=1
build || { cat "$box/log" >&2; exit 1; }
[ "$(cat "$dist/$apk_name")" = fresh ] || fail 'missing fresh APK'
[ ! -e "$dist/auto-pci-cell-ca-0.4.1-r1.apk" ] || fail 'published a cached older APK'
[ -s "$dist/other.apk" ] && [ -s "$dist/other.ipk" ] || fail 'removed unrelated dist files'
for f in "$sdk/package/auto-pci-cell/Makefile" "$sdk/bin/packages/$original_apk" "$dist/$original_apk" "$dist/$original_ipk"; do
	grep -qx original "$f" || fail "changed original app file $f"
done
grep -qx CONFIG_PACKAGE_auto-pci-cell=y "$sdk/.config" || fail 'changed original app SDK selection'
grep -qx CONFIG_PACKAGE_auto-pci-cell-ca=m "$sdk/.config" || fail 'did not select CA package in SDK'
cmp Makefile "$sdk/package/auto-pci-cell-ca/Makefile"
grep -qx 'PKG_NAME:=auto-pci-cell-ca' Makefile || fail 'incorrect APK package name'
grep -qx '/etc/config/auto-pci-cell-ca' Makefile || fail 'wrong APK config path'

tar -xzf "$dist/$ipk_name" -C "$box"
mkdir "$box/data"
tar -xzf "$box/data.tar.gz" -C "$box/data"
tar -xzf "$box/control.tar.gz" -C "$box"
grep -qx 'Package: auto-pci-cell-ca' "$box/control" || fail 'incorrect IPK package name'
grep -qx '/etc/config/auto-pci-cell-ca' "$box/conffiles" || fail 'wrong IPK config path'
grep -Fq "var VERSION = '$version';" "$box/data/www/luci-static/resources/view/auto-pci-cell-ca.js" ||
	fail 'LuCI footer version differs from package'
# Both formats must own exactly these files and no paths belonging to the original app.
cat > "$box/paths" <<'EOF'
auto-pci-cell /usr/sbin/auto-pci-ca
auto-pci-cell.init /etc/init.d/auto-pci-cell-ca
auto-pci-cell.config /etc/config/auto-pci-cell-ca
auto-pci-cell.rpcd /usr/libexec/rpcd/auto-pci-cell-ca
auto-pci-cell.js /www/luci-static/resources/view/auto-pci-cell-ca.js
menu.json /usr/share/luci/menu.d/luci-app-auto-pci-cell-ca.json
acl.json /usr/share/rpcd/acl.d/luci-app-auto-pci-cell-ca.json
EOF
while read -r source dest; do
	cmp "files/$source" "$box/data$dest"
	grep -Fq "./files/$source \$(1)$dest" Makefile || fail "missing APK path $dest"
done < "$box/paths"
[ "$(find "$box/data" -type f | wc -l)" -eq 7 ] || fail 'unexpected IPK files'
[ "$(grep -c '^[[:space:]]*\$(INSTALL_.* ./files/' Makefile)" -eq 7 ] || fail 'unexpected APK files'

# The init service, daemon and RPC plugin must agree about the running app.
(
	sed "s|/var/run/|$box/init-run/|g" "$box/data/etc/init.d/auto-pci-cell-ca" > "$box/init"
	. "$box/init"
	unset PKG_UPGRADE
	procd_open_instance() {
		if [ "${PKG_UPGRADE:-0}" = 1 ]; then
			test -f "$box/init-run/auto-pci-cell-ca/pause_search"
		else
			test ! -e "$box/init-run/auto-pci-cell-ca/pause_search"
		fi
	}
	procd_close_instance() { :; }
	procd_set_param() { echo "$*"; }
	procd_add_reload_trigger() { echo "reload $*"; }
	start_service
	PKG_UPGRADE=1 start_service
	service_triggers
) > "$box/params"
grep -qx 'command /usr/sbin/auto-pci-ca' "$box/params"
grep -qx 'file /etc/config/auto-pci-cell-ca' "$box/params"
grep -qx 'reload auto-pci-cell-ca' "$box/params"
(
	unset APC_DATA APC_RUN APC_PEER_ORIG
	sed '/^case "\$1" in$/,$d' "$box/data/usr/sbin/auto-pci-ca" > "$box/daemon"
	. "$box/daemon"
	[ "$NAME" = auto-pci-cell-ca ]
	[ "$HISTORY" = /var/run/auto-pci-cell-ca/history ]
	[ "$ORIG" = /etc/auto-pci-cell-ca/original ]
	[ "$PEER_ORIG" = /etc/auto-pci-cell/original ]
	[ "$PEER_INIT" = /etc/init.d/auto-pci-cell ]
	sed -e '/^\. .*jshn.sh/d' -e '/^case "\$1" in$/,$d' "$box/data/usr/libexec/rpcd/auto-pci-cell-ca" > "$box/rpcd"
	unset RUN ORIG HISTORY PEER_ORIG PEER_INIT
	. "$box/rpcd"
	[ "$HISTORY" = /var/run/auto-pci-cell-ca/history ]
	[ "$ORIG" = /etc/auto-pci-cell-ca/original ]
	[ "$PEER_ORIG" = /etc/auto-pci-cell/original ]
	[ "$PEER_INIT" = /etc/init.d/auto-pci-cell ]
	grep -q 'pidof auto-pci-ca ' "$box/rpcd"
	# Verify the status plugin exports each CA field separately, including
	# blank values when a previous version wrote the last status snapshot.
	RUN="$box/sample" STATUS="$box/sample/status" HISTORY="$box/sample/history" ORIG="$box/sample/original"
	mkdir "$RUN"
	printf '%s\n' 'cell_1=252,525,active,0,3,' 'cell_2=240,1725,available,0,2,ca_miss' 'cell_3=41,1725,available,0' > "$STATUS"
	printf '%s\n' 'operator=Example Mobile' 'mcc=413' 'mnc=01' 'nr_band=78' >> "$STATUS"
	pidof() { return 1; }
	json_init() { :; }
	json_add_boolean() { :; }
	json_add_array() { :; }
	json_close_array() { :; }
	json_select() { :; }
	json_add_object() { :; }
	json_close_object() { :; }
	json_dump() { :; }
	json_add_string() { echo "$1=$2"; }
	UPTIME="$box/uptime"
	echo '1000.01 14.1' > "$UPTIME"
	echo 911 > "$RUN/test_internet"
	status > "$box/export"
	grep -qx data_pending=1 "$box/export" || { echo 'FAIL pending internet test missing'; exit 1; }
	echo 910 > "$RUN/test_internet"
	status > "$box/export"
	if grep -qx data_pending=1 "$box/export"; then echo 'FAIL expired internet test still pending'; exit 1; fi
	[ "$(grep -E '^(operator|mcc|mnc|nr_band)=' "$box/export")" = 'operator=Example Mobile
mcc=413
mnc=01
nr_band=78' ] || { echo 'FAIL network details in rpcd'; exit 1; }
	[ "$(grep '^ca_best=' "$box/export")" = 'ca_best=3
ca_best=2
ca_best=' ] || { echo 'FAIL per-cell CA counts in rpcd'; exit 1; }
	[ "$(grep '^ca_result=' "$box/export")" = 'ca_result=
ca_result=ca_miss
ca_result=' ] || { echo 'FAIL per-cell trial results in rpcd'; exit 1; }
)

# A manual restart requests a new pass without bypassing protection or writing
# a lock directly from rpcd. A pending search cannot be restarted by polling.
sed '/^\. .*jshn.sh/d' "$box/data/usr/libexec/rpcd/auto-pci-cell-ca" > "$box/plugin"
mkdir "$box/run"
rpc_call() {
	APC_RUN="$box/run" APC_PEER_ORIG="$box/peer" sh "$box/plugin" "$@"
}
rpc_call list | grep -q '"restart_search"' || fail 'missing search RPC'
for state in testing waiting observing; do
	printf 'enabled=1\nstate=locked\nca_target=4\nca_search=%s\n' "$state" > "$box/run/status"
	rpc_call call restart_search >/dev/null
	test ! -e "$box/run/restart_search"
done
printf 'enabled=1\nstate=locked\nca_target=4\nca_search=complete\n' > "$box/run/status"
touch "$box/peer"
rpc_call call restart_search >/dev/null
test ! -e "$box/run/restart_search"
rm "$box/peer"
rpc_call call restart_search | grep -q '"ok"' || fail 'failed to enqueue a new search'
test -f "$box/run/restart_search"
rm "$box/run/restart_search"
printf 'enabled=1\nstate=locked\nca_target=4\nca_search=paused\n' > "$box/run/status"
rpc_call call restart_search | grep -q '"ok"' || fail 'could not start a paused search'
test -f "$box/run/restart_search"
rm "$box/run/restart_search"
printf 'enabled=1\nstate=locked\nswitch_mode=auto\nca_target=4\nca_search=complete\n' > "$box/run/status"
rpc_call call restart_search | grep -q '"ok"' || fail 'explicit automatic mode lost legacy restart'
rm "$box/run/restart_search"

# Only a write grant may request a mobile check. The RPC must only enqueue
# work for the daemon; stub out every modem, network and service operation.
acl="$box/data/usr/share/rpcd/acl.d/luci-app-auto-pci-cell-ca.json"
rpc_call list | grep -q '"test_internet": {}' || fail 'missing internet check RPC'
if sed -n '/"read":/,/"write":/p' "$acl" | grep -q '"test_internet"'; then
	fail 'read-only ACL permits internet tests'
fi
sed -n '/"write":/,$p' "$acl" | grep -q '"auto-pci-cell-ca".*"test_internet"' || fail 'write ACL lacks internet tests'
mock_rpc() (
	APC_RUN="$box/run" APC_PEER_ORIG="$box/peer" APC_UPTIME="$box/uptime"
	pidof() { [ "$1" = auto-pci-ca ] && [ "$running" = 1 ]; }
	date() { [ "$1" = +%s ] && echo 1700000000; }
	uci() {
		case "$*" in
		'-q get pcilock.cfg.enabled') echo "$firmware" ;;
		'-q get auto-pci-cell.main.enabled') echo 0 ;;
		*) touch "$box/unexpected" ;;
		esac
	}
	ubus() { touch "$box/unexpected"; return 1; }
	ifup() { touch "$box/unexpected"; return 1; }
	curl() { touch "$box/unexpected"; return 1; }
	ping() { touch "$box/unexpected"; return 1; }
	sms_tool() { touch "$box/unexpected"; return 1; }
	sms_tool_q() { touch "$box/unexpected"; return 1; }
	tom_modem() { touch "$box/unexpected"; return 1; }
	mmcli() { touch "$box/unexpected"; return 1; }
	set -- call "$1"
	. "$box/plugin"
)
internet_rpc() { mock_rpc test_internet; }
internet_status() {
	printf 'enabled=%s\nstate=%s\nport=%s\nserving=%s\nca_search=%s\n' "$enabled" "$1" "$2" "$3" "${4:-}" > "$box/run/status"
}
refuse_internet() {
	internet_rpc | grep -q '"unavailable"' || fail "internet check accepted $1"
	test ! -e "$box/run/test_internet"
}
running=1 firmware=0 enabled=1
internet_status monitoring qmodem lte manual
internet_rpc | grep -q '"ok"' || fail 'manual LTE monitoring refused internet check'
rm "$box/run/test_internet"
for state in no_modem no_answer switching peer_lock other_lock lock_conflict lock_unknown modem_mismatch backup_unbound; do
	internet_status "$state" qmodem lte
	refuse_internet "$state"
done
for search in testing restoring; do
	internet_status locked qmodem lte "$search"
	refuse_internet "$search"
done
internet_status locked '' lte
refuse_internet 'missing port'
internet_status locked qmodem none
refuse_internet 'missing service'
internet_status locked qmodem lte
touch "$box/run/ca_trial"
refuse_internet 'active trial'
rm "$box/run/ca_trial"
touch "$box/peer"
refuse_internet 'peer lock'
rm "$box/peer"
firmware=1
refuse_internet 'firmware lock'
firmware=0 running=0
refuse_internet 'stopped service'
running=1
queued="$box/run/test_internet"
internet_rpc | grep -q '"ok"' || fail 'failed to enqueue LTE check'
printf '1000\n' > "$box/stamp"
cmp "$box/stamp" "$queued"
cmp "$box/stamp" "$box/run/wanted"
echo '1089.96 59.7' > "$box/uptime"
internet_rpc | grep -q '"unavailable"' || fail 'duplicate check accepted'
cmp "$box/stamp" "$queued"
echo '1090.01 59.8' > "$box/uptime"
internet_rpc | grep -q '"ok"' || fail 'stale request blocked a new test'
grep -qx 1090 "$queued"
rm "$queued"
enabled=0
for serving in lte other; do
	internet_status off qmodem "$serving"
	internet_rpc | grep -q '"ok"' || fail "monitor-only $serving refused"
	grep -qx 1090 "$queued"
	rm "$queued"
done
test ! -e "$box/unexpected"

# Manual search accepts a fresh LTE snapshot even without a managed lock.
# A single listed cell is an alternative only when it is not the primary.
manual="$box/run/restart_search"
cat > "$box/monitor" <<'EOF'
enabled=1
switch_mode=manual
state=monitoring
ca_target=4
ca_search=manual
serving=lte
port=qmodem
ca_state=active
ca_count=3
count=1
priority=0
pending=0
updated=1699999999
EOF
manual_refused() {
	mock_rpc restart_search | grep -q '"unavailable"' || fail "manual search accepted $1"
	test ! -e "$manual"
}
for change in enabled=0 state=locked state=peer_lock state=other_lock state=lock_conflict \
	state=switching switch_mode=auto serving=other serving=none port= count=0 priority=1 priority=6 pending=2 \
	ca_target=0 ca_target=3 ca_count=4 ca_count=1 ca_count= ca_state=waiting ca_state=unavailable \
	ca_search=testing ca_search=restoring ca_search=waiting ca_search=scheduled ca_search=protected \
	updated=1699999910 updated=1700000001 updated=; do
	sed "s/^${change%%=*}=.*/$change/" "$box/monitor" > "$box/run/status"
	manual_refused "$change"
done
sed 's/^state=.*/state=locked/;s/^ca_search=.*/ca_search=complete/' "$box/monitor" > "$box/run/status"
manual_refused 'manual mode via the legacy locked path'
cp "$box/monitor" "$box/run/status"
touch "$box/peer"
manual_refused 'original app owns lock'
rm "$box/peer"
touch "$box/run/ca_trial"
manual_refused 'trial pending'
rm "$box/run/ca_trial"
firmware=1
manual_refused 'firmware lock'
firmware=0 running=0
manual_refused 'daemon stopped'
running=1
echo '2000.05 61.0' > "$box/uptime"
mock_rpc restart_search | grep -q '"ok"' || fail 'unlisted primary blocked manual search'
printf '2000\n' > "$box/manual-stamp"
cmp "$box/manual-stamp" "$manual"
echo '2089.99 61.0' > "$box/uptime"
mock_rpc restart_search | grep -q '"unavailable"' || fail 'duplicate manual search accepted'
cmp "$box/manual-stamp" "$manual"
echo '2090.01 61.0' > "$box/uptime"
mock_rpc restart_search | grep -q '"ok"' || fail 'stale manual search blocked new request'
grep -qx 2090 "$manual"
rm "$manual"
for stopped in met complete no_candidates interrupted; do
	sed "s/^ca_search=.*/ca_search=$stopped/; s/^ca_state=.*/ca_state=inactive/; /^ca_count=/d; s/^count=.*/count=2/; s/^priority=.*/priority=1/" \
		"$box/monitor" > "$box/run/status"
	mock_rpc restart_search | grep -q '"ok"' || fail "manual search refused on single LTE carrier after $stopped"
	rm "$manual"
done
test ! -e "$box/unexpected"

# Simulate Auto Pci Cell taking control while a QModem command waits for the port.
for program in daemon rpcd; do
	sed "s|/var/lock|$box/locks|g" "$box/$program" > "$box/queued"
	(
		. "$box/queued"
		PEER_INIT="$box/daemon" PEER_ORIG="$box/saved-lock"
		qm_port() { echo /dev/test; }
		uci() { echo 0; }
		flock() { [ "$busy" = 0 ] || touch "$PEER_ORIG"; }
		tom_modem() { echo sent; }
		sms_tool_q() { echo sent; }
		busy=0
		[ "$(qm_at AT 5)" = sent ]
		busy=1
		if qm_at AT 5; then exit 1; fi
		test -f "$PEER_ORIG"
		rm "$PEER_ORIG"
		# A QModem device assigned to at-daemon must use the same queue.
		busy=0
		uci() {
			case "$2:$3" in
			show:qmodem)
				echo "qmodem.first.at_port='/dev/other'"
				echo "qmodem.first.use_ubus='1'"
				echo "qmodem.second.at_port='/dev/test'"
				echo "qmodem.second.use_ubus='$shared'" ;;
			get:qmodem.second.use_ubus) echo "$shared" ;;
			*) echo 0 ;;
			esac
		}
		ubus() {
			if [ "$1" = list ]; then echo at-daemon; return; fi
			[ "$3 $4 $5" = 'call at-daemon sendat' ] || return 1
			case "$6" in
			*'"at_port":"/dev/test"'*'"at_cmd":"AT+QCAINFO"'*'"timeout":3'*) ;;
			*) return 1 ;;
			esac
			[ "$lost" = 0 ] || return 1
			echo '{"status":"success","response":"OK"}'
		}
		jsonfilter() {
			case "$*" in
			*response*) echo OK ;;
			*status*) echo success ;;
			esac
		}
		shared=0 lost=0
		[ "$(qm_at AT+QCAINFO 3)" = sent ] || exit 1
		shared=1
		[ "$(qm_at AT+QCAINFO 3)" = OK ] || fail "ignored QModem ubus mode for $program"
		lost=1
		if qm_at AT+QCAINFO 3; then exit 1; fi
	)
done

sed -n '/^define Package\/auto-pci-cell-ca\/postinst$/,/^endef$/ {
	/^define /d
	/^endef$/d
	s/\$\$/\$/g
	p
}' Makefile > "$box/apk-postinst"
cmp "$box/apk-postinst" "$box/postinst"
if grep -Eq '(^|[[:space:]/])reload_config([[:space:]]|$)' "$box/postinst"; then
	fail 'custom post-install should not reload all router settings'
fi
# Run the matching APK/IPK post-install body with private cache, init and
# run directories. APK's default_postinst can already have started the app.
export mock="$box/install"
mkdir -p "$mock/init.d" "$mock/cache/luci-modulecache"
touch "$mock/cache/luci-indexcache.first"
sed "s|/etc/init.d/|$mock/init.d/|g; s|/var/run/|$mock/run/|g; s|/tmp/luci-|$mock/cache/luci-|g; s|/sbin/reload_config|$mock/reload_config|g" \
	"$box/postinst" > "$mock/postinst"
cat > "$mock/init.d/auto-pci-cell-ca" <<'EOF'
#!/bin/sh
case "$1" in
enabled|running) [ -f "$mock/$1" ]; exit $? ;;
enable) touch "$mock/enabled" ;;
start)
	[ -f "$mock/enabled" ] && [ ! -e "$mock/running" ] || exit 1
	if [ "$expect_pause" = 1 ] && [ ! -f "$mock/run/auto-pci-cell-ca/pause_search" ]; then
		echo 'started before pausing' >> "$mock/actions"
	fi
	touch "$mock/running" ;;
esac
echo "$1" >> "$mock/actions"
EOF
cat > "$mock/init.d/rpcd" <<'EOF'
#!/bin/sh
echo "rpcd $1" >> "$mock/actions"
EOF
chmod +x "$mock/init.d/"*
export IPKG_INSTROOT= PKG_UPGRADE=0 expect_pause=0
pause="$mock/run/auto-pci-cell-ca/pause_search"
: > "$mock/actions"
IPKG_INSTROOT="$box/offline" PKG_UPGRADE=1 sh "$mock/postinst" upgrade
[ ! -s "$mock/actions" ] && [ ! -e "$pause" ] && [ -f "$mock/cache/luci-indexcache.first" ] ||
	fail 'offline installation changed runtime state'
sh "$mock/postinst" configure
[ "$(cat "$mock/actions")" = 'enable
rpcd reload
start' ] && [ ! -e "$pause" ] || fail 'fresh installation did not enable and start exactly once'
test ! -e "$mock/cache/luci-indexcache.first"
test ! -e "$mock/cache/luci-modulecache"
: > "$mock/actions"
sh "$mock/postinst" configure
[ "$(cat "$mock/actions")" = 'rpcd reload' ] || fail 'duplicated fresh-install service start'
expect_pause=1
: > "$mock/actions"
PKG_UPGRADE=1 sh "$mock/postinst"
[ -f "$pause" ] && [ "$(cat "$mock/actions")" = 'rpcd reload' ] ||
	fail 'upgrade should pause CA search without restarting a running instance'
rm -f "$pause" "$mock/running"
: > "$mock/actions"
sh "$mock/postinst" upgrade
[ -f "$pause" ] && [ "$(cat "$mock/actions")" = 'rpcd reload
start' ] || fail 'opkg upgrade should pause before starting an enabled service'
rm -f "$pause" "$mock/running" "$mock/enabled"
: > "$mock/actions"
PKG_UPGRADE=1 sh "$mock/postinst"
[ -f "$pause" ] && [ "$(cat "$mock/actions")" = 'rpcd reload' ] &&
	[ ! -f "$mock/enabled" ] && [ ! -f "$mock/running" ] || fail 'upgrade re-enabled a disabled service'
sed -n '/^define Package\/auto-pci-cell-ca\/prerm$/,/^endef$/ {
	/^define /d
	/^endef$/d
	s/\$\$/\$/g
	p
}' Makefile > "$box/apk"
if grep -Eq 'auto-pci-cell([^a-zA-Z0-9_-]|$)' "$box/postinst" "$box/prerm" "$box/apk"; then
	echo 'FAIL hooks reference the original app' >&2
	exit 1
fi
cat > "$box/tools/service" <<'EOF'
#!/bin/sh
echo "$1" >> "$actions"
if [ "$1" = release ]; then exit "$release_rc"; fi
EOF
chmod +x "$box/tools/service"
export actions="$box/actions" PKG_UPGRADE=0 IPKG_INSTROOT= release_rc=1
for hook in apk prerm; do
	sed "s|/etc/init.d/auto-pci-cell-ca|$box/tools/service|g; s|/usr/sbin/auto-pci-ca|$box/tools/service|g" \
		"$box/$hook" > "$box/hook"
	: > "$actions"
	IPKG_INSTROOT="$box/offline" sh "$box/hook" remove
	[ ! -s "$actions" ] || fail "$hook changed an offline installation"
	PKG_UPGRADE=1 sh "$box/hook" remove
	if grep -Eq '^(disable|release)$' "$actions"; then fail "$hook released the lock during upgrade"; fi
	: > "$actions"
	if sh "$box/hook" remove 2> "$box/error"; then fail "$hook hid failed release"; fi
	[ -s "$box/error" ] || fail "$hook gave no recovery instructions"
	if [ "$hook" = prerm ]; then
		grep -qx start "$actions" || fail 'opkg left the service stopped after a failed removal'
		if grep -qx disable "$actions"; then fail 'opkg disabled the service before release succeeded'; fi
	fi
	: > "$actions"
	release_rc=0 sh "$box/hook" remove
	grep -qx release "$actions" || fail "$hook skipped release during removal"
	if [ "$hook" = prerm ]; then
		grep -qx disable "$actions" || fail 'opkg left service enabled after successful removal'
	fi
done
[ "$failures" = 0 ] || exit 1
echo 'Package checks passed'
