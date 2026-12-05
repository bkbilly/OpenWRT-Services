#!/bin/sh
# New Device Monitor for OpenWrt
# Detects new devices via DHCP leases and ARP table, publishes to MQTT.

. /lib/functions.sh
. /usr/lib/openwrt-services/common.sh

load_config() {
	load_mqtt_config
	config_get ARP_SCAN_INTERVAL new_device_monitor arp_scan_interval "60"
	config_get MQTT_TOPIC new_device_monitor topic "openwrt/network/new_device"
	config_get_bool RETAIN new_device_monitor retain 0
	config_get KNOWN_DEVICES_FILE new_device_monitor known_devices_file "/etc/new_device_monitor/known_devices.txt"
	config_get IP_HOSTNAME_MAP_FILE new_device_monitor ip_hostname_map_file "/etc/new_device_monitor/ip_hostname_map.txt"
	config_get LOG_FILE new_device_monitor log_file "/var/log/new_device_monitor.log"
}

publish_ha_discovery() {
	[ "$HA_DISCOVERY" -eq 1 ] || return 0
	local dev
	dev=$(ha_device_json)

	ha_publish_discovery "sensor" "new_device" \
		"{\"name\":\"Last New Device\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_new_device\",\"state_topic\":\"${MQTT_TOPIC}\",\"value_template\":\"{{ value_json.hostname | default(value_json.ip) }}\",\"json_attributes_topic\":\"${MQTT_TOPIC}\",\"icon\":\"mdi:lan-connect\",\"device\":${dev}}"
}

log_message() {
	echo "$(date +'%Y-%m-%d %H:%M:%S') - $1" >> "$LOG_FILE"
	if [ -f "$LOG_FILE" ] && [ "$(wc -l < "$LOG_FILE" 2>/dev/null || echo 0)" -gt 600 ]; then
		tail -n 500 "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE"
	fi
}

json_escape() {
	echo "$1" | sed 's/\\/\\\\/g' | sed 's/"/\\"/g'
}

load_dhcp_leases_map() {
	log_message "Loading/Refreshing IP-to-Hostname map from /tmp/dhcp.leases..."
	: > "$IP_HOSTNAME_MAP_FILE"
	if [ -f /tmp/dhcp.leases ]; then
		while read -r _ mac_address ip_address hostname _; do
			local sanitized_hostname="$hostname"
			if [ "$sanitized_hostname" = "*" ] || [ "$sanitized_hostname" = "-" ] || [ -z "$sanitized_hostname" ]; then
				sanitized_hostname=""
			fi
			if [ -n "$ip_address" ] && [ -n "$sanitized_hostname" ]; then
				echo "$ip_address $sanitized_hostname" >> "$IP_HOSTNAME_MAP_FILE"
			fi
		done < /tmp/dhcp.leases
	fi
	log_message "IP-to-Hostname map refreshed. Entries: $(wc -l < "$IP_HOSTNAME_MAP_FILE")"
}

lookup_hostname_by_ip() {
	local ip_to_lookup="$1"
	local hostname=""

	hostname=$(grep -E "^${ip_to_lookup} " "$IP_HOSTNAME_MAP_FILE" | awk '{print $2}' | head -n1)

	if [ -z "$hostname" ]; then
		local nslookup_output
		nslookup_output=$(nslookup "$ip_to_lookup" 2>/dev/null | \
			grep -E "name = |Name:" | \
			awk '{print $NF}' | \
			sed 's/\.$//' | \
			grep -vE "^${ip_to_lookup}$")

		if [ -n "$nslookup_output" ]; then
			hostname=$(echo "$nslookup_output" | head -n1)
		fi

		if [ "$hostname" = "*" ] || [ "$hostname" = "-" ] || [ -z "$hostname" ]; then
			hostname=""
		fi
	fi

	echo "$hostname"
}

add_and_notify_device() {
	local mac="$1"
	local ip="$2"
	local source="$3"
	local hostname="$4"

	if grep -q -i "^${mac}$" "$KNOWN_DEVICES_FILE"; then
		return
	fi

	local current_time
	current_time=$(date +'%Y-%m-%dT%H:%M:%S%z')
	log_message "New device detected: MAC=$mac, IP=$ip, Hostname=$hostname, Source=$source"
	echo "$mac" >> "$KNOWN_DEVICES_FILE"

	local first_octet_hex second_nibble mac_type
	first_octet_hex=$(echo "$mac" | cut -d: -f1)
	second_nibble=$(echo "$first_octet_hex" | cut -c2)
	mac_type="physical"

	case "$second_nibble" in
		2|6|A|E|a|e)
			mac_type="random"
			;;
	esac

	local json_msg="{"
	json_msg="${json_msg}\"timestamp\": \"$(json_escape "$current_time")\","
	json_msg="${json_msg}\"mac\": \"$(json_escape "$mac")\","
	json_msg="${json_msg}\"ip\": \"$(json_escape "$ip")\","
	json_msg="${json_msg}\"source\": \"$(json_escape "$source")\","
	json_msg="${json_msg}\"mac_type\": \"$(json_escape "$mac_type")\""

	if [ -n "$hostname" ]; then
		json_msg="${json_msg},\"hostname\": \"$(json_escape "$hostname")\""
	fi
	json_msg="${json_msg}}"

	log_message "JSON Msg: $json_msg"
	mqtt_publish "$MQTT_TOPIC" "$json_msg" "$RETAIN"
}

DHCP_PID=""
cleanup() {
	if [ -n "$DHCP_PID" ]; then
		kill "$DHCP_PID" 2>/dev/null
	fi
	exit 0
}
trap cleanup TERM INT EXIT

load_config

mkdir -p "$(dirname "$KNOWN_DEVICES_FILE")" "$(dirname "$IP_HOSTNAME_MAP_FILE")" "$(dirname "$LOG_FILE")"
[ -f "$KNOWN_DEVICES_FILE" ] || touch "$KNOWN_DEVICES_FILE"
[ -f "$IP_HOSTNAME_MAP_FILE" ] || touch "$IP_HOSTNAME_MAP_FILE"

log_message "Initial wait to allow network to initialize..."
sleep 10
log_message "Starting new device monitor..."

publish_ha_discovery
load_dhcp_leases_map

log_message "Initial neighbor table scan to populate known devices..."
ip neigh show | while read -r line; do
	if echo "$line" | grep -q "lladdr" && echo "$line" | grep -q "REACHABLE"; then
		ip=$(echo "$line" | awk '{print $1}')
		mac=$(echo "$line" | awk '{print $5}')
		if [ -n "$mac" ] && echo "$mac" | grep -q ":"; then
			if ! grep -q -i "^${mac}$" "$KNOWN_DEVICES_FILE"; then
				echo "$mac" >> "$KNOWN_DEVICES_FILE"
			fi
		fi
	fi
done
log_message "Initial neighbor table scan complete. Known devices count: $(wc -l < "$KNOWN_DEVICES_FILE")"

(
	log_message "Monitoring DHCP leases file: /tmp/dhcp.leases"
	stdbuf -oL tail -F /tmp/dhcp.leases 2>/dev/null | while read -r timestamp mac_address ip_address hostname client_id; do
		load_dhcp_leases_map
		if [ -n "$mac_address" ] && echo "$mac_address" | grep -q ":"; then
			sanitized_hostname="$hostname"
			if [ "$sanitized_hostname" = "*" ] || [ "$sanitized_hostname" = "-" ] || [ -z "$sanitized_hostname" ]; then
				sanitized_hostname=""
			fi
			add_and_notify_device "$mac_address" "$ip_address" "DHCP" "$sanitized_hostname"
		fi
	done
) &
DHCP_PID=$!

LAST_ARP_SCAN=$(date +%s)
while :; do
	CURRENT_TIME=$(date +%s)
	ELAPSED_TIME=$((CURRENT_TIME - LAST_ARP_SCAN))

	if [ "$ELAPSED_TIME" -ge "${ARP_SCAN_INTERVAL:-60}" ]; then
		log_message "Performing IP neighbor table scan..."
		ip neigh show | while read -r line; do
			if echo "$line" | grep -q "lladdr" && echo "$line" | grep -q "REACHABLE"; then
				ip=$(echo "$line" | awk '{print $1}')
				mac=$(echo "$line" | awk '{print $5}')
				if [ -n "$mac" ] && echo "$mac" | grep -q ":"; then
					resolved_hostname=$(lookup_hostname_by_ip "$ip")
					add_and_notify_device "$mac" "$ip" "Neighbor Table" "$resolved_hostname"
				fi
			fi
		done
		LAST_ARP_SCAN="$CURRENT_TIME"
		log_message "IP neighbor table scan complete."
	fi
	sleep 5
done
