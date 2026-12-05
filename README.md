# OpenWrt Services (`luci-app-openwrt-services`)

A LuCI web interface for managing OpenWrt monitoring services that publish router data to MQTT (ideal for Home Assistant).

## Included Services

| Service | Description |
| :--- | :--- |
| **Network Speed** | Publishes real-time upload/download speeds (Mbit/s) for a selected interface. |
| **IP Monitor** | Tracks device presence (`online`/`offline`, MAC, hostname) via the ARP table. |
| **New Device Monitor** | Detects new devices joining the network via DHCP/ARP and identifies randomized MACs. |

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

- **Overview & MQTT:** Configure your MQTT broker host, port, and optional username/password, and view or restart running services.
- **Network Speed:** Enable the service, choose the network interface, set the sampling interval, and set the MQTT topics.
- **IP Monitor:** Enable the service, set the scan interval and MQTT topic, and add the IP addresses to monitor.
- **New Device Monitor:** Enable the service, set the ARP scan interval and MQTT topic, and view recorded devices or recent logs.

Click **Save & Apply** on any tab to apply changes and automatically reload the services.
