#!/bin/ash

. /lib/functions.sh
. /usr/lib/openwrt-services/common.sh

STATUS_FILE="/tmp/openwrt_services_vpn_monitor.json"

load_config() {
	load_mqtt_config
	config_get INTERVAL vpn_monitor interval "30"
	config_get MQTT_TOPIC vpn_monitor topic "openwrt/vpn"
	config_get_bool RETAIN vpn_monitor retain 1
}

publish_ha_discovery() {
	[ "$HA_DISCOVERY" -eq 1 ] || return 0
	local dev
	dev=$(ha_device_json)

	ha_publish_discovery "sensor" "vpn_connected_peers" \
		"{\"name\":\"VPN Connected Peers\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_vpn_connected_peers\",\"state_topic\":\"${MQTT_TOPIC}\",\"value_template\":\"{{ value_json.connected }}\",\"state_class\":\"measurement\",\"icon\":\"mdi:vpn\",\"json_attributes_topic\":\"${MQTT_TOPIC}\",\"device\":${dev}}"
}

scan_once() {
	local now_str now_epoch peers_json="" total=0 connected=0 first=1 json
	local iface pubkey endpoint hs rx tx age is_conn entry

	now_str=$(date '+%Y-%m-%d %H:%M:%S')
	now_epoch=$(date +%s)

	if command -v wg >/dev/null 2>&1; then
		wg show all dump 2>/dev/null | awk -F'\t' 'NF == 9 { print $1 "|" $2 "|" $4 "|" $6 "|" $7 "|" $8 }' > /tmp/.wg_peers_tmp.$$
		while IFS='|' read -r iface pubkey endpoint hs rx tx; do
			[ -n "$iface" ] || continue
			if [ -n "$hs" ] && [ "$hs" -gt 0 ] 2>/dev/null; then
				age=$((now_epoch - hs))
				if [ "$age" -le 180 ]; then
					is_conn="true"
					connected=$((connected + 1))
				else
					is_conn="false"
				fi
			else
				age=-1
				is_conn="false"
			fi

			entry=$(awk -v iface="$iface" -v peer="$(echo "$pubkey" | cut -c1-12)" -v ep="$endpoint" -v age="$age" -v rx="$rx" -v tx="$tx" -v conn="$is_conn" '
				BEGIN {
					printf "{\"type\":\"wireguard\",\"interface\":\"%s\",\"peer\":\"%s\",\"endpoint\":\"%s\",\"handshake_age_s\":%d,\"rx_bytes\":%s,\"tx_bytes\":%s,\"connected\":%s}", iface, peer, ep, age, rx+0, tx+0, conn
				}
			')
			if [ "$first" -eq 1 ]; then
				peers_json="$entry"
				first=0
			else
				peers_json="${peers_json},${entry}"
			fi
			total=$((total + 1))
		done < /tmp/.wg_peers_tmp.$$
		rm -f /tmp/.wg_peers_tmp.$$
	fi

	json=$(printf '{"timestamp":"%s","total":%d,"connected":%d,"peers":[%s]}\n' "$now_str" "$total" "$connected" "$peers_json")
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
