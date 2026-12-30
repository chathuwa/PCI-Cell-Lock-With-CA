#!/bin/sh
set -e
SDK=
for dir in /cache/openwrt-sdk-*/; do
	[ -f "$dir/Makefile" ] && [ -x "$dir/scripts/feeds" ] && [ -d "$dir/package" ] || continue
	SDK=$dir
	break
done
[ -n "$SDK" ] || { echo "No complete OpenWrt SDK in /cache/" >&2; exit 1; }
cd "$SDK"
[ -d feeds/luci ] || { ./scripts/feeds update base luci >/dev/null && ./scripts/feeds install luci-base rpcd libubox >/dev/null; }
rm -rf package/auto-pci-cell-ca
mkdir -p package/auto-pci-cell-ca
cp -r /src/Makefile /src/files package/auto-pci-cell-ca/
[ -f .config ] || make defconfig >/dev/null
sed -i '/CONFIG_PACKAGE_auto-pci-cell-ca[= ]/d' .config
echo 'CONFIG_PACKAGE_auto-pci-cell-ca=m' >> .config
make defconfig >/dev/null
V=$(sed -n 's/^PKG_VERSION:=//p' /src/Makefile)
R=$(sed -n 's/^PKG_RELEASE:=//p' /src/Makefile)
APK=auto-pci-cell-ca-$V-r$R.apk
IPK_NAME=auto-pci-cell-ca_$V-${R}_all.ipk
make package/auto-pci-cell-ca/clean >/dev/null
# The cache may contain the same package version from another build.
if [ -d bin ]; then find bin -type f -name "$APK" -delete; fi
make package/auto-pci-cell-ca/compile -j4 || make package/auto-pci-cell-ca/compile V=s
apk_file=$(find bin -type f -name "$APK" -print -quit)
[ -s "$apk_file" ] || { echo "SDK did not produce $APK" >&2; exit 1; }
IPK=$(mktemp -d /tmp/auto-pci-cell-ca.XXXXXX)
trap 'rm -rf "$IPK"' EXIT
mkdir -p $IPK/c $IPK/d/usr/sbin $IPK/d/etc/init.d $IPK/d/etc/config $IPK/d/usr/libexec/rpcd $IPK/d/www/luci-static/resources/view $IPK/d/usr/share/luci/menu.d $IPK/d/usr/share/rpcd/acl.d
F=/src/files
install -m755 $F/auto-pci-cell $IPK/d/usr/sbin/auto-pci-ca
install -m755 $F/auto-pci-cell.init $IPK/d/etc/init.d/auto-pci-cell-ca
install -m600 $F/auto-pci-cell.config $IPK/d/etc/config/auto-pci-cell-ca
install -m755 $F/auto-pci-cell.rpcd $IPK/d/usr/libexec/rpcd/auto-pci-cell-ca
install -m644 $F/auto-pci-cell.js $IPK/d/www/luci-static/resources/view/auto-pci-cell-ca.js
install -m644 $F/menu.json $IPK/d/usr/share/luci/menu.d/luci-app-auto-pci-cell-ca.json
install -m644 $F/acl.json $IPK/d/usr/share/rpcd/acl.d/luci-app-auto-pci-cell-ca.json
cat > $IPK/c/control <<EOC
Package: auto-pci-cell-ca
Version: $V-$R
Depends: luci-base, rpcd, jshn
Section: luci
Architecture: all
Maintainer: perz3us
License: GPL-2.0-only
Description: Auto Pci Cell with CA
 Locks a Quectel modem to a preferred 4G cell and monitors carrier aggregation.
EOC
echo /etc/config/auto-pci-cell-ca > $IPK/c/conffiles
cat > "$IPK/c/postinst" <<'EOF'
#!/bin/sh
[ -z "$IPKG_INSTROOT" ] || exit 0
service=/etc/init.d/auto-pci-cell-ca
if [ "$PKG_UPGRADE" = 1 ] || [ "$1" = upgrade ]; then
	mkdir -p /var/run/auto-pci-cell-ca && cut -d. -f1 /proc/uptime > /var/run/auto-pci-cell-ca/pause_search || exit 1
elif ! "$service" enabled; then
	"$service" enable || exit 1
fi
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache
/etc/init.d/rpcd reload
# The APK wrapper may already have started the service.
if "$service" enabled && ! "$service" running; then
	"$service" start || exit 1
fi
exit 0
EOF
cat > "$IPK/c/prerm" <<'EOF'
#!/bin/sh
[ -z "$IPKG_INSTROOT" ] || exit 0
service=/etc/init.d/auto-pci-cell-ca
was_running=0
if "$service" running; then
	was_running=1
	"$service" stop || exit 1
fi
[ "$PKG_UPGRADE" != 1 ] && [ "$1" != upgrade ] || exit 0
if ! /usr/sbin/auto-pci-ca release; then
	echo "auto-pci-cell-ca could not release the lock. Retry removal once the modem is idle and reachable." >&2
	[ "$was_running" = 0 ] || "$service" start
	exit 1
fi
"$service" disable
EOF
chmod 755 $IPK/c/postinst $IPK/c/prerm
echo 2.0 > $IPK/debian-binary
tar --numeric-owner --owner=0 --group=0 -C $IPK/d -czf $IPK/data.tar.gz .
tar --numeric-owner --owner=0 --group=0 -C $IPK/c -czf $IPK/control.tar.gz .
tar --numeric-owner --owner=0 --group=0 -C "$IPK" -czf "$IPK/$IPK_NAME" ./debian-binary ./data.tar.gz ./control.tar.gz
mkdir -p /src/dist
cp "$apk_file" /src/dist/
mv "$IPK/$IPK_NAME" /src/dist/
ls -la /src/dist
