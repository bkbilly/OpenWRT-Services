#!/bin/ash

. /lib/functions.sh
. /usr/lib/openwrt-services/common.sh

append_target_ip() {
	TARGET_IPS="${TARGET_IPS:+$TARGET_IPS }$1"
}

load_config() {
	TARGET_IPS=""
	load_mqtt_config
	config_get INTERVAL ip_monitor interval "10"
	config_get MQTT_TOPIC ip_monitor topic "openwrt/presence"
	config_list_foreach ip_monitor target_ip append_target_ip
}

get_hostname() {
	local ip_addr="$1"
	local hostname
	hostname=$(awk -v ip="$ip_addr" '$3 == ip {print $4; exit}' /tmp/dhcp.leases 2>/dev/null)
	echo "${hostname:-unknown}"
}

scan_once() {
	local ip arp_output mac_addr arp_status status host_name json_payload topic_suffix

	for ip in $TARGET_IPS; do
		arp_output=$(ip neigh show "$ip")
		mac_addr=$(echo "$arp_output" | awk '{print $5}' 2>/dev/null)
		arp_status=$(echo "$arp_output" | awk '{print $NF}' 2>/dev/null)

		if [ -z "$arp_status" ]; then
			arp_status="FAILED"
			mac_addr="00:00:00:00:00:00"
		fi

		if echo "$arp_status" | grep -q 'REACHABLE\|STALE\|DELAY\|PERMANENT'; then
			status="online"
		else
			status="offline"
		fi

		host_name=$(get_hostname "$ip")

		json_payload=$(awk -v ip="$ip" -v mac="$mac_addr" -v name="$host_name" -v arp="$arp_status" -v status="$status" '
			BEGIN {
				printf "{\"ip\":\"%s\", \"mac\":\"%s\", \"hostname\":\"%s\", \"arp_status\":\"%s\", \"status\":\"%s\"}", ip, mac, name, arp, status
			}
		')

		topic_suffix=$(echo "$ip" | sed 's/\./_/g')
		mqtt_publish "${MQTT_TOPIC}/${topic_suffix}" "$json_payload"
	done
}

load_config

if [ "$1" = "--once" ]; then
	scan_once
	exit $?
fi

while :; do
	scan_once
	sleep "${INTERVAL:-10}"
done
