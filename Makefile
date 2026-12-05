include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-openwrt-services
PKG_VERSION?=1.3.0
PKG_RELEASE:=1

PKG_LICENSE:=GPL-3.0
PKG_MAINTAINER:=bkbilly

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-openwrt-services
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI support for OpenWrt Router Services
  PKGARCH:=all
  DEPENDS:=+luci-base +mosquitto-client-nossl +coreutils-stdbuf
endef

define Package/luci-app-openwrt-services/description
  Web interface and UCI-managed services for OpenWrt:
  Network Speed Monitor, IP Presence Monitor, New Device Monitor,
  Router System Monitor, and Wi-Fi Client Monitor.
endef

define Package/luci-app-openwrt-services/conffiles
/etc/config/openwrt_services
endef

define Build/Compile
	true
endef

define Package/luci-app-openwrt-services/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/openwrt_services $(1)/etc/config/openwrt_services

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/network_speed $(1)/etc/init.d/network_speed
	$(INSTALL_BIN) ./files/etc/init.d/ip_monitor $(1)/etc/init.d/ip_monitor
	$(INSTALL_BIN) ./files/etc/init.d/new_device_monitor $(1)/etc/init.d/new_device_monitor
	$(INSTALL_BIN) ./files/etc/init.d/system_monitor $(1)/etc/init.d/system_monitor
	$(INSTALL_BIN) ./files/etc/init.d/wifi_monitor $(1)/etc/init.d/wifi_monitor
	$(INSTALL_BIN) ./files/etc/init.d/vpn_monitor $(1)/etc/init.d/vpn_monitor
	$(INSTALL_BIN) ./files/etc/init.d/mqtt_commands $(1)/etc/init.d/mqtt_commands

	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/etc/uci-defaults/99-openwrt-services $(1)/etc/uci-defaults/99-openwrt-services

	$(INSTALL_DIR) $(1)/usr/lib/openwrt-services
	$(INSTALL_DATA) ./files/usr/lib/openwrt-services/common.sh $(1)/usr/lib/openwrt-services/common.sh

	$(INSTALL_DIR) $(1)/usr/libexec/rpcd
	$(INSTALL_BIN) ./files/usr/libexec/rpcd/openwrt_services $(1)/usr/libexec/rpcd/openwrt_services

	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/network_speed.sh $(1)/usr/bin/network_speed.sh
	$(INSTALL_BIN) ./files/usr/bin/ip_monitor.sh $(1)/usr/bin/ip_monitor.sh
	$(INSTALL_BIN) ./files/usr/bin/new_device_monitor.sh $(1)/usr/bin/new_device_monitor.sh
	$(INSTALL_BIN) ./files/usr/bin/system_monitor.sh $(1)/usr/bin/system_monitor.sh
	$(INSTALL_BIN) ./files/usr/bin/wifi_monitor.sh $(1)/usr/bin/wifi_monitor.sh
	$(INSTALL_BIN) ./files/usr/bin/vpn_monitor.sh $(1)/usr/bin/vpn_monitor.sh
	$(INSTALL_BIN) ./files/usr/bin/mqtt_commands.sh $(1)/usr/bin/mqtt_commands.sh

	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/openwrt_services
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/openwrt_services/*.js \
		$(1)/www/luci-static/resources/view/openwrt_services/

	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/luci-app-openwrt-services.json \
		$(1)/usr/share/luci/menu.d/luci-app-openwrt-services.json

	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/luci-app-openwrt-services.json \
		$(1)/usr/share/rpcd/acl.d/luci-app-openwrt-services.json
endef

define Package/luci-app-openwrt-services/postinst
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	for svc in network_speed ip_monitor new_device_monitor system_monitor wifi_monitor vpn_monitor mqtt_commands; do
		/etc/init.d/$$svc enable >/dev/null 2>&1 || true
	done
	/etc/init.d/rpcd reload >/dev/null 2>&1 || true
	rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
fi
exit 0
endef

$(eval $(call BuildPackage,luci-app-openwrt-services))
