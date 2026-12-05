#!/bin/sh
# Shared helpers for OpenWRT-Services

MQTT_STATUS_FILE="/tmp/openwrt_services_mqtt_status"

load_mqtt_config() {
	config_load openwrt_services
	config_get MQTT_HOST mqtt host "192.168.1.1"
	config_get MQTT_PORT mqtt port "1883"
	config_get MQTT_USER mqtt username ""
	config_get MQTT_PASS mqtt password ""
	config_get_bool HA_DISCOVERY mqtt ha_discovery 0
	config_get HA_PREFIX mqtt ha_prefix "homeassistant"
	config_get HA_DEVICE_NAME mqtt device_name ""

	if [ -z "$HA_DEVICE_NAME" ]; then
		HA_DEVICE_NAME=$(uci -q get system.@system[0].hostname || cat /proc/sys/kernel/hostname 2>/dev/null || echo "OpenWrt")
	fi

	HA_DEVICE_ID=$(printf '%s' "$HA_DEVICE_NAME" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_]/_/g')
}

mqtt_publish() {
	local topic="$1"
	local message="$2"
	local retain="$3"
	local err_out rc now

	if [ -z "$MQTT_HOST" ] || [ -z "$topic" ]; then
		return 1
	fi

	set -- -h "$MQTT_HOST" -p "${MQTT_PORT:-1883}" -t "$topic" -m "$message" -q 1
	if [ "$retain" = "1" ]; then
		set -- "$@" -r
	fi
	if [ -n "$MQTT_USER" ]; then
		set -- "$@" -u "$MQTT_USER"
	fi
	if [ -n "$MQTT_PASS" ]; then
		set -- "$@" -P "$MQTT_PASS"
	fi

	err_out=$(mosquitto_pub "$@" 2>&1)
	rc=$?
	now=$(date '+%Y-%m-%d %H:%M:%S')

	if [ "$rc" -eq 0 ]; then
		printf 'ok|%s|%s|\n' "$now" "$topic" > "$MQTT_STATUS_FILE"
	else
		err_out=$(printf '%s' "$err_out" | tr '\n|' '  ')
		printf 'error|%s|%s|%s\n' "$now" "$topic" "${err_out:-exit code $rc}" > "$MQTT_STATUS_FILE"
	fi

	return "$rc"
}

ha_device_json() {
	printf '{"identifiers":["openwrt_%s"],"name":"%s","manufacturer":"OpenWrt","model":"Router"}' \
		"$HA_DEVICE_ID" "$HA_DEVICE_NAME"
}

ha_publish_discovery() {
	local component="$1"
	local object_id="$2"
	local payload="$3"

	[ "$HA_DISCOVERY" -eq 1 ] || return 0
	mqtt_publish "${HA_PREFIX}/${component}/${HA_DEVICE_ID}/${object_id}/config" "$payload" "1"
}

is_service_enabled() {
	local section="$1"
	local enabled
	config_load openwrt_services
	config_get_bool enabled "$section" enabled 0
	[ "$enabled" -eq 1 ]
}
