#!/bin/ash

. /lib/functions.sh
. /usr/lib/openwrt-services/common.sh

STATUS_FILE="/tmp/openwrt_services_ip_monitor.json"
STATE_DIR="/tmp/openwrt_services_ip_monitor"

append_target_ip() {
	TARGET_IPS="${TARGET_IPS:+$TARGET_IPS }$1"
}

load_config() {
	TARGET_IPS=""
	load_mqtt_config
	config_get INTERVAL ip_monitor interval "10"
	config_get DEBOUNCE_TIME ip_monitor debounce_time "0"
	case "$DEBOUNCE_TIME" in
		''|*[!0-9]*) DEBOUNCE_TIME=0 ;;
	esac
	config_get MQTT_TOPIC ip_monitor topic "openwrt/presence"
	config_get_bool RETAIN ip_monitor retain 1
	config_get HOME_LAT ip_monitor home_latitude ""
	config_get HOME_LON ip_monitor home_longitude ""
	config_list_foreach ip_monitor target_ip append_target_ip
}

publish_ha_discovery() {
	[ "$HA_DISCOVERY" -eq 1 ] || return 0
	local dev ip topic_suffix
	dev=$(ha_device_json)

	for ip in $TARGET_IPS; do
		topic_suffix=$(echo "$ip" | sed 's/\./_/g')
		# Clear any legacy binary_sensor discovery entry
		mqtt_publish "${HA_PREFIX}/binary_sensor/${HA_DEVICE_ID}/ip_${topic_suffix}/config" "" "1"
		ha_publish_discovery "device_tracker" "ip_${topic_suffix}" \
			"{\"name\":\"IP ${ip}\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_ip_${topic_suffix}\",\"state_topic\":\"${MQTT_TOPIC}/${topic_suffix}\",\"value_template\":\"{{ value_json.status }}\",\"payload_home\":\"online\",\"payload_not_home\":\"offline\",\"source_type\":\"router\",\"json_attributes_topic\":\"${MQTT_TOPIC}/${topic_suffix}\",\"device\":${dev}}"
	done
}

get_hostname() {
	local ip_addr="$1"
	local hostname
	hostname=$(awk -v ip="$ip_addr" '$3 == ip {print $4; exit}' /tmp/dhcp.leases 2>/dev/null)
	echo "${hostname:-unknown}"
}

scan_once() {
	local ip arp_output mac_addr arp_status status host_name json_payload topic_suffix
	local devices_json="" first=1 now now_epoch state_file last_seen elapsed

	now_epoch=$(date +%s)
	[ "$DEBOUNCE_TIME" -gt 0 ] && mkdir -p "$STATE_DIR"

	for ip in $TARGET_IPS; do
		topic_suffix=$(echo "$ip" | sed 's/\./_/g')
		state_file="${STATE_DIR}/${topic_suffix}"

		arp_output=$(ip neigh show "$ip")
		mac_addr=$(echo "$arp_output" | awk '{print $5}' 2>/dev/null)
		arp_status=$(echo "$arp_output" | awk '{print $NF}' 2>/dev/null)

		if [ -z "$arp_status" ]; then
			arp_status="FAILED"
			mac_addr="00:00:00:00:00:00"
		fi

		if echo "$arp_status" | grep -q 'REACHABLE\|STALE\|DELAY\|PERMANENT'; then
			status="online"
			if [ "$DEBOUNCE_TIME" -gt 0 ]; then
				echo "$now_epoch" > "$state_file"
			fi
		else
			status="offline"
			if [ "$DEBOUNCE_TIME" -gt 0 ] && [ -f "$state_file" ]; then
				last_seen=$(cat "$state_file" 2>/dev/null)
				case "$last_seen" in
					''|*[!0-9]*) last_seen=0 ;;
				esac
				elapsed=$((now_epoch - last_seen))
				if [ "$elapsed" -ge 0 ] && [ "$elapsed" -lt "$DEBOUNCE_TIME" ]; then
					status="online"
				else
					rm -f "$state_file"
				fi
			elif [ "$DEBOUNCE_TIME" -eq 0 ] && [ -f "$state_file" ]; then
				rm -f "$state_file"
			fi
		fi

		host_name=$(get_hostname "$ip")

		json_payload=$(awk -v ip="$ip" -v mac="$mac_addr" -v name="$host_name" -v arp="$arp_status" -v status="$status" -v lat="$HOME_LAT" -v lon="$HOME_LON" '
			BEGIN {
				coords = "";
				if (lat != "" && lon != "") {
					if (status == "online") {
						coords = sprintf(", \"latitude\":%s, \"longitude\":%s", lat, lon);
					} else {
						coords = ", \"latitude\":null, \"longitude\":null";
					}
				}
				printf "{\"ip\":\"%s\", \"mac\":\"%s\", \"hostname\":\"%s\", \"arp_status\":\"%s\", \"status\":\"%s\"%s}", ip, mac, name, arp, status, coords
			}
		')

		mqtt_publish "${MQTT_TOPIC}/${topic_suffix}" "$json_payload" "$RETAIN"

		if [ "$first" -eq 1 ]; then
			devices_json="$json_payload"
			first=0
		else
			devices_json="${devices_json},${json_payload}"
		fi
	done

	now=$(date '+%Y-%m-%d %H:%M:%S')
	printf '{"timestamp":"%s","devices":[%s]}\n' "$now" "$devices_json" > "${STATUS_FILE}.tmp" && mv "${STATUS_FILE}.tmp" "$STATUS_FILE"
}

load_config

if [ "$1" = "--once" ]; then
	scan_once
	exit $?
fi

publish_ha_discovery

while :; do
	scan_once
	sleep "${INTERVAL:-10}"
done
