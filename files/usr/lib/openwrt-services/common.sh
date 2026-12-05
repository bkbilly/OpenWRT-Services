#!/bin/sh
# Shared helpers for OpenWRT-Services

load_mqtt_config() {
	config_load openwrt_services
	config_get MQTT_HOST mqtt host "192.168.1.1"
	config_get MQTT_PORT mqtt port "1883"
	config_get MQTT_USER mqtt username ""
	config_get MQTT_PASS mqtt password ""
}

mqtt_publish() {
	local topic="$1"
	local message="$2"

	if [ -z "$MQTT_HOST" ] || [ -z "$topic" ]; then
		return 1
	fi

	set -- -h "$MQTT_HOST" -p "${MQTT_PORT:-1883}" -t "$topic" -m "$message" -q 1
	if [ -n "$MQTT_USER" ]; then
		set -- "$@" -u "$MQTT_USER"
	fi
	if [ -n "$MQTT_PASS" ]; then
		set -- "$@" -P "$MQTT_PASS"
	fi

	mosquitto_pub "$@"
}

is_service_enabled() {
	local section="$1"
	local enabled
	config_load openwrt_services
	config_get_bool enabled "$section" enabled 0
	[ "$enabled" -eq 1 ]
}
