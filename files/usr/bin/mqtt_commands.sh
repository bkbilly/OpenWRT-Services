#!/bin/ash

. /lib/functions.sh
. /usr/lib/openwrt-services/common.sh

CMD_LOG="/tmp/openwrt_services_commands.log"

append_list_item() {
	local var="$1"
	local val="$2"
	eval "$var=\"\${$var:+\$$var }$val\""
}

load_config() {
	WIFI_IFACES=""
	WIFI_RADIOS=""
	WG_IFACES=""
	FW_RULES=""
	PORT_FORWARDS=""

	load_mqtt_config
	config_get TOPIC_PREFIX mqtt_commands topic_prefix "openwrt/command"
	config_get STATE_PREFIX mqtt_commands state_prefix "openwrt/state"
	config_get WAN_IFACE mqtt_commands wan_interface "wan"
	config_get_bool ALLOW_REBOOT mqtt_commands allow_reboot 0
	config_get_bool ALLOW_WAN_RESTART mqtt_commands allow_wan_restart 0
	config_get_bool ALLOW_WIFI_RELOAD mqtt_commands allow_wifi_reload 0
	config_get_bool ALLOW_SCAN_NOW mqtt_commands allow_scan_now 0
	config_get_bool ALLOW_LEDS mqtt_commands allow_leds 0

	config_list_foreach mqtt_commands wifi_iface append_list_item WIFI_IFACES
	config_list_foreach mqtt_commands wifi_radio append_list_item WIFI_RADIOS
	config_list_foreach mqtt_commands wireguard_iface append_list_item WG_IFACES
	config_list_foreach mqtt_commands firewall_rule append_list_item FW_RULES
	config_list_foreach mqtt_commands port_forward append_list_item PORT_FORWARDS
}

log_cmd() {
	echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" >> "$CMD_LOG"
	if [ -f "$CMD_LOG" ] && [ "$(wc -l < "$CMD_LOG" 2>/dev/null || echo 0)" -gt 150 ]; then
		tail -n 100 "$CMD_LOG" > "${CMD_LOG}.tmp" && mv "${CMD_LOG}.tmp" "$CMD_LOG"
	fi
}

in_list() {
	local needle="$1"
	local haystack="$2"
	local item
	for item in $haystack; do
		[ "$item" = "$needle" ] && return 0
	done
	return 1
}

get_wireless_state() {
	local id="$1"
	local disabled
	disabled=$(uci -q get "wireless.${id}.disabled" 2>/dev/null)
	[ "$disabled" = "1" ] && echo "OFF" || echo "ON"
}

get_firewall_state() {
	local id="$1"
	local enabled
	enabled=$(uci -q get "firewall.${id}.enabled" 2>/dev/null)
	[ "$enabled" = "0" ] && echo "OFF" || echo "ON"
}

get_wireguard_state() {
	local id="$1"
	local up=""
	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		up=$(ubus call "network.interface.${id}" status 2>/dev/null | jsonfilter -e '@.up' 2>/dev/null)
	fi
	[ "$up" = "true" ] && echo "ON" || echo "OFF"
}

get_leds_state() {
	local led b
	for led in /sys/class/leds/*; do
		[ -r "$led/brightness" ] || continue
		b=$(cat "$led/brightness" 2>/dev/null || echo 0)
		if [ "$b" -gt 0 ] 2>/dev/null; then
			echo "ON"
			return 0
		fi
	done
	echo "OFF"
}

publish_all_states() {
	local id
	[ "$ALLOW_LEDS" -eq 1 ] && mqtt_publish "${STATE_PREFIX}/leds" "$(get_leds_state)" "1"
	for id in $WIFI_IFACES; do
		mqtt_publish "${STATE_PREFIX}/wifi_iface/${id}" "$(get_wireless_state "$id")" "1"
	done
	for id in $WIFI_RADIOS; do
		mqtt_publish "${STATE_PREFIX}/wifi_radio/${id}" "$(get_wireless_state "$id")" "1"
	done
	for id in $WG_IFACES; do
		mqtt_publish "${STATE_PREFIX}/wireguard/${id}" "$(get_wireguard_state "$id")" "1"
	done
	for id in $FW_RULES; do
		mqtt_publish "${STATE_PREFIX}/firewall_rule/${id}" "$(get_firewall_state "$id")" "1"
	done
	for id in $PORT_FORWARDS; do
		mqtt_publish "${STATE_PREFIX}/redirect/${id}" "$(get_firewall_state "$id")" "1"
	done
}

publish_ha_discovery() {
	[ "$HA_DISCOVERY" -eq 1 ] || return 0
	local dev id label ssid band port
	dev=$(ha_device_json)

	if [ "$ALLOW_REBOOT" -eq 1 ]; then
		ha_publish_discovery "button" "cmd_reboot" \
			"{\"name\":\"Reboot Router\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_cmd_reboot\",\"command_topic\":\"${TOPIC_PREFIX}/reboot\",\"payload_press\":\"PRESS\",\"device_class\":\"restart\",\"device\":${dev}}"
	fi
	if [ "$ALLOW_WAN_RESTART" -eq 1 ]; then
		ha_publish_discovery "button" "cmd_wan_restart" \
			"{\"name\":\"Restart WAN\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_cmd_wan_restart\",\"command_topic\":\"${TOPIC_PREFIX}/wan_restart\",\"payload_press\":\"PRESS\",\"icon\":\"mdi:wan\",\"device\":${dev}}"
	fi
	if [ "$ALLOW_WIFI_RELOAD" -eq 1 ]; then
		ha_publish_discovery "button" "cmd_wifi_reload" \
			"{\"name\":\"Reload Wi-Fi\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_cmd_wifi_reload\",\"command_topic\":\"${TOPIC_PREFIX}/wifi_reload\",\"payload_press\":\"PRESS\",\"icon\":\"mdi:wifi-refresh\",\"device\":${dev}}"
	fi
	if [ "$ALLOW_SCAN_NOW" -eq 1 ]; then
		ha_publish_discovery "button" "cmd_scan_now" \
			"{\"name\":\"Scan Monitors Now\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_cmd_scan_now\",\"command_topic\":\"${TOPIC_PREFIX}/scan_now\",\"payload_press\":\"PRESS\",\"icon\":\"mdi:radar\",\"device\":${dev}}"
	fi
	if [ "$ALLOW_LEDS" -eq 1 ]; then
		ha_publish_discovery "switch" "cmd_leds" \
			"{\"name\":\"Router LEDs\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_cmd_leds\",\"command_topic\":\"${TOPIC_PREFIX}/leds/set\",\"state_topic\":\"${STATE_PREFIX}/leds\",\"payload_on\":\"ON\",\"payload_off\":\"OFF\",\"icon\":\"mdi:led-on\",\"device\":${dev}}"
	fi

	for id in $WIFI_IFACES; do
		ssid=$(uci -q get "wireless.${id}.ssid" 2>/dev/null)
		label="${ssid:-$id}"
		ha_publish_discovery "switch" "wifi_iface_${id}" \
			"{\"name\":\"Wi-Fi: ${label}\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_wifi_iface_${id}\",\"command_topic\":\"${TOPIC_PREFIX}/wifi_iface/${id}/set\",\"state_topic\":\"${STATE_PREFIX}/wifi_iface/${id}\",\"payload_on\":\"ON\",\"payload_off\":\"OFF\",\"icon\":\"mdi:wifi\",\"device\":${dev}}"
	done

	for id in $WIFI_RADIOS; do
		band=$(uci -q get "wireless.${id}.band" 2>/dev/null)
		label="${id}${band:+ ($band)}"
		ha_publish_discovery "switch" "wifi_radio_${id}" \
			"{\"name\":\"Wi-Fi Radio: ${label}\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_wifi_radio_${id}\",\"command_topic\":\"${TOPIC_PREFIX}/wifi_radio/${id}/set\",\"state_topic\":\"${STATE_PREFIX}/wifi_radio/${id}\",\"payload_on\":\"ON\",\"payload_off\":\"OFF\",\"icon\":\"mdi:radio-tower\",\"device\":${dev}}"
	done

	for id in $WG_IFACES; do
		ha_publish_discovery "switch" "wireguard_${id}" \
			"{\"name\":\"WireGuard: ${id}\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_wireguard_${id}\",\"command_topic\":\"${TOPIC_PREFIX}/wireguard/${id}/set\",\"state_topic\":\"${STATE_PREFIX}/wireguard/${id}\",\"payload_on\":\"ON\",\"payload_off\":\"OFF\",\"icon\":\"mdi:vpn\",\"device\":${dev}}"
	done

	for id in $FW_RULES; do
		label=$(uci -q get "firewall.${id}.name" 2>/dev/null)
		label="${label:-$id}"
		ha_publish_discovery "switch" "fw_rule_${id}" \
			"{\"name\":\"Firewall Rule: ${label}\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_fw_rule_${id}\",\"command_topic\":\"${TOPIC_PREFIX}/firewall_rule/${id}/set\",\"state_topic\":\"${STATE_PREFIX}/firewall_rule/${id}\",\"payload_on\":\"ON\",\"payload_off\":\"OFF\",\"icon\":\"mdi:shield\",\"device\":${dev}}"
	done

	for id in $PORT_FORWARDS; do
		label=$(uci -q get "firewall.${id}.name" 2>/dev/null)
		port=$(uci -q get "firewall.${id}.src_dport" 2>/dev/null)
		label="${label:-$id}${port:+ ($port)}"
		ha_publish_discovery "switch" "redirect_${id}" \
			"{\"name\":\"Port Forward: ${label}\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_redirect_${id}\",\"command_topic\":\"${TOPIC_PREFIX}/redirect/${id}/set\",\"state_topic\":\"${STATE_PREFIX}/redirect/${id}\",\"payload_on\":\"ON\",\"payload_off\":\"OFF\",\"icon\":\"mdi:lan-pending\",\"device\":${dev}}"
	done
}

handle_message() {
	local topic="$1"
	local payload="$2"
	local sub="${topic#${TOPIC_PREFIX}/}"
	local id val led max_b svc

	case "$sub" in
		reboot)
			if [ "$ALLOW_REBOOT" -eq 1 ] && [ "$payload" = "PRESS" ]; then
				log_cmd "Executing: reboot"
				reboot
			fi
			;;
		wan_restart)
			if [ "$ALLOW_WAN_RESTART" -eq 1 ] && [ "$payload" = "PRESS" ]; then
				log_cmd "Executing: ifup $WAN_IFACE"
				ifup "$WAN_IFACE"
			fi
			;;
		wifi_reload)
			if [ "$ALLOW_WIFI_RELOAD" -eq 1 ] && [ "$payload" = "PRESS" ]; then
				log_cmd "Executing: wifi reload"
				wifi reload
			fi
			;;
		scan_now)
			if [ "$ALLOW_SCAN_NOW" -eq 1 ] && [ "$payload" = "PRESS" ]; then
				log_cmd "Executing: scan_now"
				for svc in network_speed ip_monitor system_monitor wifi_monitor vpn_monitor; do
					is_service_enabled "$svc" && "/usr/bin/${svc}.sh" --once >/dev/null 2>&1
				done
			fi
			;;
		leds/set)
			if [ "$ALLOW_LEDS" -eq 1 ]; then
				if [ "$payload" = "ON" ]; then
					for led in /sys/class/leds/*; do
						[ -w "$led/brightness" ] || continue
						max_b=$(cat "$led/max_brightness" 2>/dev/null || echo 255)
						echo "$max_b" > "$led/brightness" 2>/dev/null
					done
					log_cmd "LEDs set ON"
					mqtt_publish "${STATE_PREFIX}/leds" "ON" "1"
				elif [ "$payload" = "OFF" ]; then
					for led in /sys/class/leds/*; do
						[ -w "$led/brightness" ] || continue
						echo 0 > "$led/brightness" 2>/dev/null
					done
					log_cmd "LEDs set OFF"
					mqtt_publish "${STATE_PREFIX}/leds" "OFF" "1"
				fi
			fi
			;;
		wifi_iface/*/set)
			id="${sub#wifi_iface/}"
			id="${id%/set}"
			if in_list "$id" "$WIFI_IFACES"; then
				[ "$payload" = "ON" ] && val=0 || val=1
				if [ "$payload" = "ON" ] || [ "$payload" = "OFF" ]; then
					uci set "wireless.${id}.disabled=${val}"
					uci commit wireless
					wifi reload
					log_cmd "Wi-Fi interface $id set $payload"
					mqtt_publish "${STATE_PREFIX}/wifi_iface/${id}" "$payload" "1"
				fi
			fi
			;;
		wifi_radio/*/set)
			id="${sub#wifi_radio/}"
			id="${id%/set}"
			if in_list "$id" "$WIFI_RADIOS"; then
				[ "$payload" = "ON" ] && val=0 || val=1
				if [ "$payload" = "ON" ] || [ "$payload" = "OFF" ]; then
					uci set "wireless.${id}.disabled=${val}"
					uci commit wireless
					wifi reload
					log_cmd "Wi-Fi radio $id set $payload"
					mqtt_publish "${STATE_PREFIX}/wifi_radio/${id}" "$payload" "1"
				fi
			fi
			;;
		wireguard/*/set)
			id="${sub#wireguard/}"
			id="${id%/set}"
			if in_list "$id" "$WG_IFACES"; then
				if [ "$payload" = "ON" ]; then
					ifup "$id"
					log_cmd "WireGuard $id set ON"
					mqtt_publish "${STATE_PREFIX}/wireguard/${id}" "ON" "1"
				elif [ "$payload" = "OFF" ]; then
					ifdown "$id"
					log_cmd "WireGuard $id set OFF"
					mqtt_publish "${STATE_PREFIX}/wireguard/${id}" "OFF" "1"
				fi
			fi
			;;
		firewall_rule/*/set)
			id="${sub#firewall_rule/}"
			id="${id%/set}"
			if in_list "$id" "$FW_RULES"; then
				[ "$payload" = "ON" ] && val=1 || val=0
				if [ "$payload" = "ON" ] || [ "$payload" = "OFF" ]; then
					uci set "firewall.${id}.enabled=${val}"
					uci commit firewall
					/etc/init.d/firewall reload >/dev/null 2>&1
					log_cmd "Firewall rule $id set $payload"
					mqtt_publish "${STATE_PREFIX}/firewall_rule/${id}" "$payload" "1"
				fi
			fi
			;;
		redirect/*/set)
			id="${sub#redirect/}"
			id="${id%/set}"
			if in_list "$id" "$PORT_FORWARDS"; then
				[ "$payload" = "ON" ] && val=1 || val=0
				if [ "$payload" = "ON" ] || [ "$payload" = "OFF" ]; then
					uci set "firewall.${id}.enabled=${val}"
					uci commit firewall
					/etc/init.d/firewall reload >/dev/null 2>&1
					log_cmd "Port forward $id set $payload"
					mqtt_publish "${STATE_PREFIX}/redirect/${id}" "$payload" "1"
				fi
			fi
			;;
	esac
}

load_config
publish_ha_discovery
publish_all_states

while :; do
	set -- -h "$MQTT_HOST" -p "${MQTT_PORT:-1883}" -v -t "${TOPIC_PREFIX}/#" -q 1
	[ -n "$MQTT_USER" ] && set -- "$@" -u "$MQTT_USER"
	[ -n "$MQTT_PASS" ] && set -- "$@" -P "$MQTT_PASS"

	mosquitto_sub "$@" 2>/dev/null | while read -r topic payload; do
		[ -n "$topic" ] && handle_message "$topic" "$payload"
	done
	sleep 5
done
