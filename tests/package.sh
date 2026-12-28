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
	. "$box/data/etc/init.d/auto-pci-cell-ca"
	procd_open_instance() { :; }
	procd_close_instance() { :; }
	procd_set_param() { echo "$*"; }
	procd_add_reload_trigger() { echo "reload $*"; }
	start_service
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
	status > "$box/export"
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
grep -qx '[[:space:]]*/etc/init.d/auto-pci-cell-ca enable' "$box/postinst" || fail 'did not enable CA service'
grep -qx '[[:space:]]*/etc/init.d/auto-pci-cell-ca restart' "$box/postinst" || fail 'did not restart CA service'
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
