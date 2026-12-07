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

get_arp_info() {
	ip neigh show "$1" 2>/dev/null | awk '
		function rank(s) {
			if (s == "REACHABLE") return 5
			if (s == "PERMANENT") return 4
			if (s == "DELAY") return 3
			if (s == "PROBE") return 2
			if (s == "STALE") return 1
			return 0
		}
		NF > 0 {
			st = $NF
			mac = ""
			for (i = 1; i < NF; i++) {
				if ($i == "lladdr") {
					mac = $(i + 1)
					break
				}
			}
			r = rank(st)
			if (!found || r > best_rank) {
				found = 1
				best_rank = r
				best_st = st
				best_mac = mac
			}
		}
		END {
			if (!found) {
				best_st = "FAILED"
			}
			if (best_mac == "") {
				best_mac = "00:00:00:00:00:00"
			}
			printf "%s %s\n", best_mac, best_st
		}
	'
}

scan_once() {
	local ip arp_info mac_addr arp_status status host_name json_payload topic_suffix
	local devices_json="" first=1 now now_epoch state_file last_seen elapsed
	local ping_dir="" ping_ok

	now_epoch=$(date +%s)
	[ "$DEBOUNCE_TIME" -gt 0 ] && mkdir -p "$STATE_DIR"

	# Actively probe non-REACHABLE IPs in parallel so stale/missing ARP entries
	# are verified rather than treated as online.
	for ip in $TARGET_IPS; do
		arp_info=$(get_arp_info "$ip")
		arp_status="${arp_info##* }"
		case "$arp_status" in
			REACHABLE|PERMANENT) ;;
			*)
				if [ -z "$ping_dir" ]; then
					ping_dir="/tmp/openwrt_services_ip_ping.$$"
					mkdir -p "$ping_dir"
				fi
				topic_suffix=$(echo "$ip" | sed 's/\./_/g')
				( ping -c 1 -W 1 "$ip" >/dev/null 2>&1 && touch "${ping_dir}/${topic_suffix}" ) &
				;;
		esac
	done
	[ -n "$ping_dir" ] && wait

	for ip in $TARGET_IPS; do
		topic_suffix=$(echo "$ip" | sed 's/\./_/g')
		state_file="${STATE_DIR}/${topic_suffix}"
		ping_ok=0
		[ -n "$ping_dir" ] && [ -f "${ping_dir}/${topic_suffix}" ] && ping_ok=1

		arp_info=$(get_arp_info "$ip")
		mac_addr="${arp_info%% *}"
		arp_status="${arp_info##* }"

		if [ "$ping_ok" -eq 1 ] || [ "$arp_status" = "REACHABLE" ] || [ "$arp_status" = "PERMANENT" ]; then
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
	[ -n "$ping_dir" ] && rm -rf "$ping_dir"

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
