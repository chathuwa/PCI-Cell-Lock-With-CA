#!/bin/sh
# Exercise apk's package database and file ownership in a disposable root.
# OpenWrt service hooks are tested separately by tests/package.sh.
set -eu
cd "$(dirname "$0")/.."
version=$(sed -n 's/^PKG_VERSION:=//p' Makefile)
release=$(sed -n 's/^PKG_RELEASE:=//p' Makefile)
ca="$PWD/dist/auto-pci-cell-ca-$version-r$release.apk"
original="$PWD/dist/auto-pci-cell-0.5.0-r1.apk"
previous="$PWD/dist/auto-pci-cell-0.6.1-r1.apk"
upgrade_from=0.9.1-r1
previous_ca="$PWD/dist/auto-pci-cell-ca-$upgrade_from.apk"
box=$(mktemp -d /tmp/auto-pci-coinstall.XXXXXX)
trap 'case "$box" in /tmp/auto-pci-coinstall.??????) rm -rf "$box" ;; esac' EXIT

mkdir "$box/deps"
echo 'Offline test dependencies' > "$box/deps/fixture"
apk mkpkg --info 'name:fixture' --info 'version:1-r0' --info 'arch:noarch' \
	--info 'provides:libc=1 luci-base=1 rpcd=1 jshn=1' --files "$box/deps" --output "$box/fixture.apk"

test_apk() {
	apk --root "$root" --no-progress --allow-untrusted --no-network --no-scripts --force-non-repository "$@"
}

check_apps() {
	local name
	apk --root "$root" info -e auto-pci-cell auto-pci-cell-ca
	for name in auto-pci-cell auto-pci-cell-ca; do
		test -s "$root/etc/config/$name"
		test -x "$root/etc/init.d/$name"
		test -x "$root/usr/libexec/rpcd/$name"
		test -f "$root/www/luci-static/resources/view/$name.js"
		test -f "$root/usr/share/luci/menu.d/luci-app-$name.json"
		test -f "$root/usr/share/rpcd/acl.d/luci-app-$name.json"
	done
	test -x "$root/usr/sbin/auto-pci-cell"
	test -x "$root/usr/sbin/auto-pci-ca"
}

check_pair() {
	local root="$box/$1" first="$2" second="$3" keep="$4" remove="$5"
	mkdir "$root"
	test_apk --initdb add "$box/fixture.apk" "$first"
	echo '# saved user settings' >> "$root/etc/config/$keep"
	mkdir -p "$root/etc/$keep" "$root/var/run/$keep"
	echo '1,400,175' > "$root/etc/$keep/original"
	echo 'user history' > "$root/var/run/$keep/history"
	# Only app files belong in the comparison. apk updates its own world and log.
	(cd "$root" && find etc/config etc/init.d "etc/$keep" "var/run/$keep" www usr lib/apk/packages \
		-type f -exec sha256sum {} \;) > "$box/saved"
	test "$(wc -l < "$box/saved")" -ge 12
	test_apk add "$second"
	check_apps
	(cd "$root" && sha256sum -c "$box/saved" >/dev/null)
	test_apk del "$remove"
	apk --root "$root" info -e "$keep"
	test ! -e "$root/etc/init.d/$remove"
	(cd "$root" && sha256sum -c "$box/saved" >/dev/null)
	echo "ok $1 preserved $keep files and settings after adding and removing $remove"
}

check_upgrade() {
	local root="$box/upgrade" name pci ear path
	mkdir "$root"
	test_apk --initdb add "$box/fixture.apk" "$original" "$previous_ca"
	apk --root "$root" info -e auto-pci-cell=0.5.0-r1 "auto-pci-cell-ca=$upgrade_from"

	# Different cells make accidental copying between the two apps detectable.
	for name in auto-pci-cell auto-pci-cell-ca; do
		if [ "$name" = auto-pci-cell ]; then
			pci=175 ear=400
		else
			pci=115 ear=1650
		fi
		test -s "$root/etc/config/$name"
		printf "\nconfig cell\n\toption pci '%s'\n\toption earfcn '%s'\n" "$pci" "$ear" >> "$root/etc/config/$name"
		mkdir -p "$root/etc/$name" "$root/var/run/$name"
		echo "1,$ear,$pci" > "$root/etc/$name/original"
		echo "1000|open|$pci/$ear|probe|3|ok" > "$root/var/run/$name/history"
		sha256sum "$root/etc/config/$name" "$root/etc/$name/original" "$root/var/run/$name/history"
	done > "$box/upgrade-saved"
	# The original app's installed files must also survive the CA upgrade unchanged.
	while IFS= read -r path; do
		sha256sum "$root$path"
	done < "$root/lib/apk/packages/auto-pci-cell.list" >> "$box/upgrade-saved"

	test_apk add "$ca"
	apk --root "$root" info -e auto-pci-cell=0.5.0-r1 "auto-pci-cell-ca=$version-r$release"
	check_apps
	sha256sum -c "$box/upgrade-saved" >/dev/null
	echo "ok upgrade preserved both apps, settings, saved locks and histories from CA $upgrade_from to $version-r$release"
}

check_pair original-first "$original" "$ca" auto-pci-cell auto-pci-cell-ca
check_pair ca-first "$ca" "$original" auto-pci-cell-ca auto-pci-cell
check_pair previous-ca "$previous" "$ca" auto-pci-cell auto-pci-cell-ca
check_upgrade
