#!/bin/ash

. /lib/functions.sh
. /usr/lib/openwrt-services/common.sh

STATUS_FILE="/tmp/openwrt_services_wifi_monitor.json"

load_config() {
	load_mqtt_config
	config_get INTERVAL wifi_monitor interval "30"
	config_get MQTT_TOPIC wifi_monitor topic "openwrt/wifi"
	config_get_bool RETAIN wifi_monitor retain 1
}

publish_ha_discovery() {
	[ "$HA_DISCOVERY" -eq 1 ] || return 0
	local dev
	dev=$(ha_device_json)

	ha_publish_discovery "sensor" "wifi_clients" \
		"{\"name\":\"Wi-Fi Clients\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_wifi_clients\",\"state_topic\":\"${MQTT_TOPIC}\",\"value_template\":\"{{ value_json.count }}\",\"unit_of_measurement\":\"clients\",\"state_class\":\"measurement\",\"icon\":\"mdi:wifi\",\"json_attributes_topic\":\"${MQTT_TOPIC}\",\"device\":${dev}}"
}

scan_once() {
	local ifaces dev essid channel mac rssi ip hostname
	local clients_json="" count=0 first=1 now json entry

	if command -v iwinfo >/dev/null 2>&1; then
		ifaces=$(iwinfo 2>/dev/null | awk '/ESSID:/ {print $1}')
		if [ -z "$ifaces" ] && command -v ubus >/dev/null 2>&1; then
			ifaces=$(ubus list 'hostapd.*' 2>/dev/null | sed 's/^hostapd\.//')
		fi
		for dev in $ifaces; do
			essid=$(iwinfo "$dev" info 2>/dev/null | awk -F'ESSID: "' '/ESSID:/ {sub(/".*/, "", $2); print $2}')
			channel=$(iwinfo "$dev" info 2>/dev/null | awk '/Channel:/ {for(i=1;i<=NF;i++) if($i=="Channel:") print $(i+1)}')

			iwinfo "$dev" assoclist 2>/dev/null | grep -E '^[0-9A-Fa-f:]{17}' | while read -r mac rssi _; do
				echo "$dev|$essid|$channel|$mac|$rssi"
			done > /tmp/.wifi_clients_tmp.$$

			while IFS='|' read -r wdev wessid wchan wmac wrssi; do
				[ -n "$wmac" ] || continue
				ip=""
				hostname=""
				if [ -f /tmp/dhcp.leases ]; then
					ip=$(awk -v m="$wmac" 'tolower($2) == tolower(m) {print $3; exit}' /tmp/dhcp.leases)
					hostname=$(awk -v m="$wmac" 'tolower($2) == tolower(m) {print $4; exit}' /tmp/dhcp.leases)
				fi
				[ "$hostname" = "*" ] || [ "$hostname" = "-" ] && hostname=""
				if [ -z "$ip" ]; then
					ip=$(ip neigh show 2>/dev/null | awk -v m="$wmac" 'tolower($5) == tolower(m) {print $1; exit}')
				fi

				entry=$(awk -v mac="$wmac" -v ip="$ip" -v host="$hostname" -v dev="$wdev" -v ssid="$wessid" -v ch="$wchan" -v rssi="$wrssi" '
					BEGIN {
						printf "{\"mac\":\"%s\",\"ip\":\"%s\",\"hostname\":\"%s\",\"interface\":\"%s\",\"ssid\":\"%s\",\"channel\":\"%s\",\"rssi\":%d}", mac, ip, host, dev, ssid, ch, rssi+0
					}
				')
				if [ "$first" -eq 1 ]; then
					clients_json="$entry"
					first=0
				else
					clients_json="${clients_json},${entry}"
				fi
				count=$((count + 1))
			done < /tmp/.wifi_clients_tmp.$$
			rm -f /tmp/.wifi_clients_tmp.$$
		done
	fi

	now=$(date '+%Y-%m-%d %H:%M:%S')
	json=$(printf '{"timestamp":"%s","count":%d,"clients":[%s]}\n' "$now" "$count" "$clients_json")
	printf '%s\n' "$json" > "${STATUS_FILE}.tmp" && mv "${STATUS_FILE}.tmp" "$STATUS_FILE"
	mqtt_publish "$MQTT_TOPIC" "$json" "$RETAIN"
}

load_config

if [ "$1" = "--once" ]; then
	scan_once
	exit $?
fi

publish_ha_discovery

while :; do
	scan_once
	sleep "${INTERVAL:-30}"
done
