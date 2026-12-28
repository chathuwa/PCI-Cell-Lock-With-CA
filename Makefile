
include $(TOPDIR)/rules.mk

PKG_NAME:=auto-pci-cell
PKG_VERSION:=0.6.0
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-only
PKG_MAINTAINER:=perz3us

include $(INCLUDE_DIR)/package.mk

define Package/auto-pci-cell
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=Auto Pci Cell with CA
  URL:=https://github.com/chathuwa/PCI-Cell-Lock-With-CA
  DEPENDS:=+luci-base +rpcd +jshn
  PKGARCH:=all
endef

define Package/auto-pci-cell/conffiles
/etc/config/auto-pci-cell
endef

define Build/Compile
endef

define Package/auto-pci-cell/install
	$(INSTALL_DIR) $(1)/usr/sbin $(1)/etc/init.d $(1)/etc/config $(1)/usr/libexec/rpcd \
		$(1)/www/luci-static/resources/view $(1)/usr/share/luci/menu.d $(1)/usr/share/rpcd/acl.d
	$(INSTALL_BIN) ./files/auto-pci-cell $(1)/usr/sbin/auto-pci-cell
	$(INSTALL_BIN) ./files/auto-pci-cell.init $(1)/etc/init.d/auto-pci-cell
	$(INSTALL_CONF) ./files/auto-pci-cell.config $(1)/etc/config/auto-pci-cell
	$(INSTALL_BIN) ./files/auto-pci-cell.rpcd $(1)/usr/libexec/rpcd/auto-pci-cell
	$(INSTALL_DATA) ./files/auto-pci-cell.js $(1)/www/luci-static/resources/view/auto-pci-cell.js
	$(INSTALL_DATA) ./files/menu.json $(1)/usr/share/luci/menu.d/luci-app-auto-pci-cell.json
	$(INSTALL_DATA) ./files/acl.json $(1)/usr/share/rpcd/acl.d/luci-app-auto-pci-cell.json
endef

define Package/auto-pci-cell/postinst
#!/bin/sh
[ -n "$$IPKG_INSTROOT" ] || {
	rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache
	/etc/init.d/rpcd reload
	/etc/init.d/auto-pci-cell enable
	/etc/init.d/auto-pci-cell restart
	/sbin/reload_config
}
exit 0
endef

define Package/auto-pci-cell/prerm
#!/bin/sh
[ -z "$$IPKG_INSTROOT" ] && [ "$$PKG_UPGRADE" != 1 ] || exit 0
# OpenWrt's APK wrapper stops the service before running this hook.
if ! /usr/sbin/auto-pci-cell release; then
	echo "auto-pci-cell could not release the lock. Keep /etc/auto-pci-cell/original." >&2
	echo "If removed, reinstall the package. Retry removal once the modem is idle and reachable." >&2
	exit 1
fi
exit 0
endef

$(eval $(call BuildPackage,auto-pci-cell))
