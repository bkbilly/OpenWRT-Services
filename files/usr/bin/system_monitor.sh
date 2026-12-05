#!/bin/ash

. /lib/functions.sh
. /usr/lib/openwrt-services/common.sh

STATUS_FILE="/tmp/openwrt_services_system_monitor.json"

load_config() {
	load_mqtt_config
	config_get INTERVAL system_monitor interval "30"
	config_get MQTT_TOPIC system_monitor topic "openwrt/system"
	config_get WAN_IFACE system_monitor wan_interface "wan"
	config_get_bool RETAIN system_monitor retain 1
}

publish_ha_discovery() {
	[ "$HA_DISCOVERY" -eq 1 ] || return 0
	local dev
	dev=$(ha_device_json)

	ha_publish_discovery "sensor" "cpu_load" \
		"{\"name\":\"CPU Load (1m)\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_cpu_load\",\"state_topic\":\"${MQTT_TOPIC}\",\"value_template\":\"{{ value_json.cpu_load }}\",\"state_class\":\"measurement\",\"icon\":\"mdi:cpu-64-bit\",\"device\":${dev}}"

	ha_publish_discovery "sensor" "memory_used_pct" \
		"{\"name\":\"Memory Usage\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_memory_used_pct\",\"state_topic\":\"${MQTT_TOPIC}\",\"value_template\":\"{{ value_json.memory_used_pct }}\",\"unit_of_measurement\":\"%\",\"state_class\":\"measurement\",\"icon\":\"mdi:memory\",\"device\":${dev}}"

	ha_publish_discovery "sensor" "uptime_seconds" \
		"{\"name\":\"Uptime\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_uptime_seconds\",\"state_topic\":\"${MQTT_TOPIC}\",\"value_template\":\"{{ value_json.uptime_seconds }}\",\"unit_of_measurement\":\"s\",\"device_class\":\"duration\",\"state_class\":\"total_increasing\",\"icon\":\"mdi:clock-outline\",\"device\":${dev}}"

	ha_publish_discovery "sensor" "wan_ip" \
		"{\"name\":\"WAN IP\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_wan_ip\",\"state_topic\":\"${MQTT_TOPIC}\",\"value_template\":\"{{ value_json.wan_ip }}\",\"icon\":\"mdi:ip-network\",\"device\":${dev}}"

	ha_publish_discovery "sensor" "dhcp_leases" \
		"{\"name\":\"DHCP Leases\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_dhcp_leases\",\"state_topic\":\"${MQTT_TOPIC}\",\"value_template\":\"{{ value_json.dhcp_leases }}\",\"state_class\":\"measurement\",\"icon\":\"mdi:lan\",\"device\":${dev}}"

	if [ -r /sys/class/thermal/thermal_zone0/temp ]; then
		ha_publish_discovery "sensor" "temperature" \
			"{\"name\":\"Router Temperature\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_temperature\",\"state_topic\":\"${MQTT_TOPIC}\",\"value_template\":\"{{ value_json.temperature_c }}\",\"unit_of_measurement\":\"°C\",\"device_class\":\"temperature\",\"state_class\":\"measurement\",\"device\":${dev}}"
	fi

	ha_publish_discovery "sensor" "disk_free_pct" \
		"{\"name\":\"Disk Free\",\"unique_id\":\"openwrt_${HA_DEVICE_ID}_disk_free_pct\",\"state_topic\":\"${MQTT_TOPIC}\",\"value_template\":\"{{ value_json.disk_free_pct }}\",\"unit_of_measurement\":\"%\",\"state_class\":\"measurement\",\"icon\":\"mdi:harddisk\",\"device\":${dev}}"
}

sample_once() {
	local cpu_load uptime_sec mem_info mem_total_mb mem_used_pct temp_raw temp_c="null" wan_ip="" leases=0 now json
	local disk_target="/overlay" disk_info disk_free_pct="0.0" disk_free_mb="0.0"

	cpu_load=$(awk '{print $1}' /proc/loadavg 2>/dev/null || echo "0")
	uptime_sec=$(awk '{printf "%d", $1}' /proc/uptime 2>/dev/null || echo "0")

	mem_info=$(awk '
		/MemTotal:/ { total=$2 }
		/MemAvailable:/ { avail=$2 }
		/MemFree:/ { free=$2 }
		/Buffers:/ { buf=$2 }
		/^Cached:/ { cached=$2 }
		END {
			if (avail == 0) avail = free + buf + cached;
			if (total > 0) {
				used_pct = ((total - avail) * 100) / total;
				printf "%.1f %.1f", total / 1024, used_pct;
			} else {
				printf "0.0 0.0";
			}
		}
	' /proc/meminfo 2>/dev/null)
	mem_total_mb=$(echo "$mem_info" | awk '{print $1}')
	mem_used_pct=$(echo "$mem_info" | awk '{print $2}')

	if [ -r /sys/class/thermal/thermal_zone0/temp ]; then
		temp_raw=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null)
		if [ -n "$temp_raw" ]; then
			temp_c=$(awk -v t="$temp_raw" 'BEGIN { printf "%.1f", t / 1000 }')
		fi
	fi

	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		wan_ip=$(ubus call "network.interface.${WAN_IFACE}" status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null | head -n1)
	fi

	[ -f /tmp/dhcp.leases ] && leases=$(wc -l < /tmp/dhcp.leases 2>/dev/null || echo 0)

	[ -d "$disk_target" ] || disk_target="/"
	disk_info=$(df -k "$disk_target" 2>/dev/null | awk 'NR==2 { total=$2; avail=$4; if (total>0) printf "%.1f %.1f", (avail*100)/total, avail/1024; else print "0.0 0.0" }')
	if [ -n "$disk_info" ]; then
		disk_free_pct=$(echo "$disk_info" | awk '{print $1}')
		disk_free_mb=$(echo "$disk_info" | awk '{print $2}')
	fi

	now=$(date '+%Y-%m-%d %H:%M:%S')
	json=$(printf '{"timestamp":"%s","cpu_load":%s,"memory_total_mb":%s,"memory_used_pct":%s,"disk_free_pct":%s,"disk_free_mb":%s,"uptime_seconds":%s,"temperature_c":%s,"wan_ip":"%s","dhcp_leases":%s}' \
		"$now" "$cpu_load" "$mem_total_mb" "$mem_used_pct" "$disk_free_pct" "$disk_free_mb" "$uptime_sec" "$temp_c" "$wan_ip" "$leases")

	printf '%s\n' "$json" > "${STATUS_FILE}.tmp" && mv "${STATUS_FILE}.tmp" "$STATUS_FILE"
	mqtt_publish "$MQTT_TOPIC" "$json" "$RETAIN"
}

load_config

if [ "$1" = "--once" ]; then
	sample_once
	exit $?
fi

publish_ha_discovery

while :; do
	sample_once
	sleep "${INTERVAL:-30}"
done
