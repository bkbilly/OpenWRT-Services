#!/bin/ash

. /lib/functions.sh
. /usr/lib/openwrt-services/common.sh

STATUS_FILE="/tmp/openwrt_services_network_speed.json"

load_config() {
	load_mqtt_config
	config_get INTERFACE network_speed interface "wan"
	config_get INTERVAL network_speed interval "5"
	config_get MQTT_TOPIC_DOWN network_speed topic_down "openwrt/speed/download"
	config_get MQTT_TOPIC_UP network_speed topic_up "openwrt/speed/upload"
	config_get_bool RETAIN network_speed retain 0
}

publish_ha_discovery() {
	[ "$HA_DISCOVERY" -eq 1 ] || return 0
	local dev
	dev=$(ha_device_json)

	ha_publish_discovery "sensor" "download_speed" \
		"{\"name\":\"Download Speed\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_download_speed\",\"state_topic\":\"${MQTT_TOPIC_DOWN}\",\"unit_of_measurement\":\"Mbit/s\",\"device_class\":\"data_rate\",\"state_class\":\"measurement\",\"icon\":\"mdi:download\",\"device\":${dev}}"

	ha_publish_discovery "sensor" "upload_speed" \
		"{\"name\":\"Upload Speed\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_upload_speed\",\"state_topic\":\"${MQTT_TOPIC_UP}\",\"unit_of_measurement\":\"Mbit/s\",\"device_class\":\"data_rate\",\"state_class\":\"measurement\",\"icon\":\"mdi:upload\",\"device\":${dev}}"
}

resolve_netdev() {
	local iface="$1"
	if [ -d "/sys/class/net/${iface}/statistics" ]; then
		echo "$iface"
		return 0
	fi
	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		local dev
		dev=$(ubus call "network.interface.${iface}" status 2>/dev/null | jsonfilter -e '@.l3_device' -e '@.device' | head -n1)
		if [ -n "$dev" ] && [ -d "/sys/class/net/${dev}/statistics" ]; then
			echo "$dev"
			return 0
		fi
	fi
	echo "$iface"
}

sample_once() {
	local netdev prev_rx_file prev_tx_file prev_ts_file
	local current_rx current_tx current_ts
	local prev_rx prev_tx prev_ts delta_rx delta_tx time_delta
	local download_mbps="0.000" upload_mbps="0.000" now

	netdev=$(resolve_netdev "$INTERFACE")
	prev_rx_file="/tmp/${netdev}_rx_prev"
	prev_tx_file="/tmp/${netdev}_tx_prev"
	prev_ts_file="/tmp/${netdev}_ts_prev"

	current_rx=$(cat "/sys/class/net/${netdev}/statistics/rx_bytes" 2>/dev/null)
	current_tx=$(cat "/sys/class/net/${netdev}/statistics/tx_bytes" 2>/dev/null)
	current_ts=$(date +%s)

	if [ -z "$current_rx" ] || [ -z "$current_tx" ]; then
		echo "Error: Cannot read statistics for interface ${INTERFACE} (${netdev})" >&2
		return 1
	fi

	if [ ! -f "$prev_ts_file" ]; then
		echo "$current_rx" > "$prev_rx_file"
		echo "$current_tx" > "$prev_tx_file"
		echo "$current_ts" > "$prev_ts_file"
		return 0
	fi

	prev_rx=$(cat "$prev_rx_file")
	prev_tx=$(cat "$prev_tx_file")
	prev_ts=$(cat "$prev_ts_file")

	echo "$current_rx" > "$prev_rx_file"
	echo "$current_tx" > "$prev_tx_file"
	echo "$current_ts" > "$prev_ts_file"

	delta_rx=$((current_rx - prev_rx))
	delta_tx=$((current_tx - prev_tx))
	time_delta=$((current_ts - prev_ts))

	if [ "$time_delta" -le 0 ]; then
		return 0
	fi

	if [ "$delta_rx" -ge 0 ]; then
		download_mbps=$(awk -v rx="$delta_rx" -v ts="$time_delta" 'BEGIN { printf "%.3f", (rx * 8) / (ts * 1000000) }')
		mqtt_publish "$MQTT_TOPIC_DOWN" "$download_mbps" "$RETAIN"
	fi

	if [ "$delta_tx" -ge 0 ]; then
		upload_mbps=$(awk -v tx="$delta_tx" -v ts="$time_delta" 'BEGIN { printf "%.3f", (tx * 8) / (ts * 1000000) }')
		mqtt_publish "$MQTT_TOPIC_UP" "$upload_mbps" "$RETAIN"
	fi

	now=$(date '+%Y-%m-%d %H:%M:%S')
	printf '{"interface":"%s","download_mbps":%s,"upload_mbps":%s,"timestamp":"%s"}\n' \
		"$netdev" "$download_mbps" "$upload_mbps" "$now" > "${STATUS_FILE}.tmp" && mv "${STATUS_FILE}.tmp" "$STATUS_FILE"
}

load_config

if [ "$1" = "--once" ]; then
	sample_once
	exit $?
fi

publish_ha_discovery

while :; do
	sample_once
	sleep "${INTERVAL:-5}"
done
