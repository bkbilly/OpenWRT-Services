# OpenWrt Services (`luci-app-openwrt-services`)

A LuCI web interface for managing OpenWrt monitoring services that publish router data to MQTT (with optional Home Assistant MQTT Auto-Discovery).

## Included Services

| Service | Description |
| :--- | :--- |
| **Network Speed** | Publishes real-time upload/download speeds (Mbit/s) for a selected interface. |
| **IP Presence Monitor** | Tracks device presence (`online`/`offline`, MAC, hostname) via the ARP table. |
| **New Device Monitor** | Detects new devices joining the network via DHCP/ARP and identifies randomized MACs. |
| **System Monitor** | Publishes CPU load, memory usage, disk free space, uptime, temperature, WAN IP, and DHCP lease count. |
| **Wi-Fi Clients** | Scans connected Wi-Fi clients via `iwinfo` and publishes client count, SSID, channel, and RSSI. |
| **VPN / WireGuard** | Monitors WireGuard tunnel peers, handshake times, and RX/TX traffic counters. |
| **MQTT Commands** | Two-way MQTT control for allowlisted buttons (reboot, WAN restart, Wi-Fi reload, scan) and switches (Wi-Fi SSIDs, radios, WireGuard, firewall rules, port forwards, LEDs). |

---

## Installation

### OpenWrt 25.12+ (`apk`)
1. **Add the feed & signing key** (one-time):
   - Add the signing key to `/etc/apk/keys/`:
     ```sh
     wget -O /etc/apk/keys/openwrt-services.pem https://bkbilly.github.io/OpenWRT-Services/openwrt-services.pem
     ```
   - In LuCI, go to **System → Software → Configure** (or edit `/etc/apk/repositories.d/customfeeds.list`) and add:
     ```text
     https://bkbilly.github.io/OpenWRT-Services/packages.adb
     ```
2. In LuCI, go to **System → Software**, click **Update lists**, search for `luci-app-openwrt-services`, and click **Install**.

### OpenWrt 23.05 / 24.10 (`opkg`)
1. Download `luci-app-openwrt-services_*_all.ipk` from [Releases](../../releases).
2. In LuCI, go to **System → Software → Upload Package** and upload the `.ipk` file.

---

## Usage in LuCI

After installing, log out and back into LuCI, then open **Services → OpenWrt Services**:

- **Overview & MQTT:** Configure your MQTT broker, enable **Home Assistant Discovery**, click **Test MQTT Connection**, view last publish status, and restart/stop services.
- **Network Speed / IP Presence Monitor / New Device Monitor / System Monitor / Wi-Fi Clients:** View live status, trigger an immediate scan/measurement, enable the service, configure **Retain MQTT Messages**, and click **Save & Apply**.
