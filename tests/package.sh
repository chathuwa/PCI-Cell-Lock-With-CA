#!/bin/sh
# Build an IPK with a local SDK fixture and exercise both removal hooks offline.
set -eu
cd "$(dirname "$0")/.."
# The fixture substitutes these paths into build.sh. Keep them free of
# spaces even when the checkout path contains spaces.
box=$(mktemp -d /tmp/auto-pci-package.XXXXXX)
trap 'case "$box" in /tmp/auto-pci-package.??????) rm -rf "$box" ;; esac' EXIT
src=$box/src
sdk=$box/cache/openwrt-sdk-test
dist=$src/dist
mkdir -p "$dist" "$box/tools" "$box/cache" "$box/launch/package/auto-pci-cell"
cp -R Makefile files "$src/"
version=$(sed -n 's/^PKG_VERSION:=//p' Makefile)
release=$(sed -n 's/^PKG_RELEASE:=//p' Makefile)
export apk_name="auto-pci-cell-$version-r$release.apk"
ipk_name="auto-pci-cell_$version-${release}_all.ipk"
sed "s|/src/|$src/|g; s|/cache/|$box/cache/|g" build.sh > "$src/build.sh"
cat > "$box/tools/make" <<'EOF'
#!/bin/sh
if [ "$1" = defconfig ]; then touch .config; fi
if [ "$1" = package/auto-pci-cell/compile ] && [ "$produce" = 1 ]; then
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
touch "$box/launch/package/auto-pci-cell/mine" "$box/launch/.config"
mkdir -p "$box/launch/feeds/luci" "$box/launch/bin/packages"
if build; then fail 'build succeeded without an SDK'; fi
[ -f "$box/launch/package/auto-pci-cell/mine" ] && [ ! -s "$box/launch/.config" ] ||
	fail 'missing SDK modified the calling directory'

mkdir -p "$sdk/bin/packages" "$sdk/package" "$sdk/scripts" "$sdk/feeds/luci"
if build; then fail 'build accepted an incomplete SDK directory'; fi
[ ! -f "$sdk/.config" ] || fail 'build modified an incomplete SDK'
touch "$sdk/Makefile"
printf '#!/bin/sh\nexit 0\n' > "$sdk/scripts/feeds"
chmod +x "$sdk/scripts/feeds"
echo stale > "$sdk/bin/packages/$apk_name"
echo old > "$sdk/bin/packages/auto-pci-cell-0.4.1-r1.apk"
echo keep > "$dist/other.apk"
echo keep > "$dist/other.ipk"
produce=0
if build; then fail 'build succeeded with only stale APKs'; fi
mkdir "$box/cache/openwrt-sdk-incomplete"
produce=1
build || { cat "$box/log" >&2; exit 1; }
[ "$(cat "$dist/$apk_name")" = fresh ] || fail 'missing fresh APK'
[ ! -e "$dist/auto-pci-cell-0.4.1-r1.apk" ] || fail 'published a cached older APK'
[ -s "$dist/other.apk" ] && [ -s "$dist/other.ipk" ] || fail 'removed unrelated dist files'

tar -xzf "$dist/$ipk_name" -C "$box"
tar -xzf "$box/data.tar.gz" -C "$box"
cmp files/auto-pci-cell "$box/usr/sbin/auto-pci-cell"
cmp files/auto-pci-cell.rpcd "$box/usr/libexec/rpcd/auto-pci-cell"
cmp files/auto-pci-cell.js "$box/www/luci-static/resources/view/auto-pci-cell.js"
tar -xzf "$box/control.tar.gz" -C "$box" ./prerm
sed -n '/^define Package\/auto-pci-cell\/prerm$/,/^endef$/ {
	/^define /d
	/^endef$/d
	s/\$\$/\$/g
	p
}' Makefile > "$box/apk"
cat > "$box/tools/service" <<'EOF'
#!/bin/sh
echo "$1" >> "$actions"
if [ "$1" = release ]; then exit "$release_rc"; fi
EOF
chmod +x "$box/tools/service"
export actions="$box/actions" PKG_UPGRADE=0 IPKG_INSTROOT= release_rc=1
for hook in apk prerm; do
	sed "s|/etc/init.d/auto-pci-cell|$box/tools/service|g; s|/usr/sbin/auto-pci-cell|$box/tools/service|g" \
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
