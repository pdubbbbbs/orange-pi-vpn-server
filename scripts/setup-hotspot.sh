#!/bin/bash

set -e

# WiFi Hotspot configuration script for Orange Pi Zero
HOSTAPD_CONFIG="/etc/hostapd/hostapd.conf"
DNSMASQ_CONFIG="/etc/dnsmasq.conf"
DHCPCD_CONFIG="/etc/dhcpcd.conf"
INTERFACES_CONFIG="/etc/network/interfaces"

# Default configuration
DEFAULT_SSID="OrangePi-VPN"
DEFAULT_PASSWORD="OrangePiVPN2024"
DEFAULT_CHANNEL="7"
DEFAULT_IP="192.168.4.1"
DEFAULT_DHCP_RANGE="192.168.4.2,192.168.4.20"
INTERFACE="wlan0"

log() {
    echo "[Hotspot Setup] $1"
}

setup_hostapd() {
    local ssid="${1:-$DEFAULT_SSID}"
    local password="${2:-$DEFAULT_PASSWORD}"
    local channel="${3:-$DEFAULT_CHANNEL}"
    
    log "Configuring hostapd..."
    
    # Create hostapd configuration
    cat > "${HOSTAPD_CONFIG}" << EOF
# Interface to use
interface=${INTERFACE}
driver=nl80211

# WiFi configuration
ssid=${ssid}
hw_mode=g
channel=${channel}
wmm_enabled=0
macaddr_acl=0
auth_algs=1
ignore_broadcast_ssid=0

# WPA2 security
wpa=2
wpa_passphrase=${password}
wpa_key_mgmt=WPA-PSK
wpa_pairwise=TKIP
rsn_pairwise=CCMP

# Country code (adjust as needed)
country_code=US

# Additional security settings
wpa_group_rekey=86400
ieee80211n=1
require_ht=1
ht_capab=[HT40][SHORT-GI-20][DSSS_CCK-40]
EOF

    # Configure hostapd daemon
    cat > "/etc/default/hostapd" << EOF
DAEMON_CONF="${HOSTAPD_CONFIG}"
EOF

    log "hostapd configured"
}

setup_dnsmasq() {
    local ip="${1:-$DEFAULT_IP}"
    local dhcp_range="${2:-$DEFAULT_DHCP_RANGE}"
    
    log "Configuring dnsmasq..."
    
    # Backup original config
    if [[ -f "${DNSMASQ_CONFIG}" ]]; then
        cp "${DNSMASQ_CONFIG}" "${DNSMASQ_CONFIG}.backup"
    fi
    
    # Create dnsmasq configuration
    cat > "${DNSMASQ_CONFIG}" << EOF
# DHCP server configuration for hotspot
interface=${INTERFACE}
bind-dynamic
domain-needed
bogus-priv
dhcp-range=${dhcp_range},255.255.255.0,24h

# DNS servers
server=8.8.8.8
server=1.1.1.1

# Cache settings
cache-size=1000

# Log queries for debugging (comment out for production)
log-queries
log-dhcp

# Additional DHCP options
dhcp-option=3,${ip}  # Default gateway
dhcp-option=6,8.8.8.8,1.1.1.1  # DNS servers
EOF

    log "dnsmasq configured"
}

setup_network_interfaces() {
    local ip="${1:-$DEFAULT_IP}"
    
    log "Configuring network interfaces..."
    
    # Configure static IP for wlan0
    cat >> "${DHCPCD_CONFIG}" << EOF

# Static IP configuration for hotspot
interface ${INTERFACE}
static ip_address=${ip}/24
nohook wpa_supplicant
EOF

    # Configure iptables for NAT
    log "Setting up iptables rules..."
    
    # Enable IP forwarding
    echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf
    
    # Create iptables rules script
    cat > "/etc/iptables-hotspot.sh" << 'EOF'
#!/bin/bash

# Clear existing rules
iptables -F
iptables -t nat -F

# Set default policies
iptables -P INPUT ACCEPT
iptables -P FORWARD ACCEPT
iptables -P OUTPUT ACCEPT

# Enable NAT for hotspot clients
iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE
iptables -t nat -A POSTROUTING -o wg0 -j MASQUERADE
iptables -A FORWARD -i wlan0 -o eth0 -j ACCEPT
iptables -A FORWARD -i eth0 -o wlan0 -m state --state RELATED,ESTABLISHED -j ACCEPT
iptables -A FORWARD -i wlan0 -o wg0 -j ACCEPT
iptables -A FORWARD -i wg0 -o wlan0 -m state --state RELATED,ESTABLISHED -j ACCEPT

# Allow hotspot traffic
iptables -A INPUT -i wlan0 -j ACCEPT
iptables -A OUTPUT -o wlan0 -j ACCEPT

# Save iptables rules
iptables-save > /etc/iptables/rules.v4
EOF
    
    chmod +x /etc/iptables-hotspot.sh
    
    log "Network interfaces configured"
}

create_hotspot_service() {
    log "Creating hotspot management service..."
    
    # Create systemd service for hotspot management
    cat > "/etc/systemd/system/orangepi-hotspot.service" << EOF
[Unit]
Description=Orange Pi WiFi Hotspot
After=network.target
Wants=network.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/hotspot-manager start
ExecStop=/usr/local/bin/hotspot-manager stop
ExecReload=/usr/local/bin/hotspot-manager restart

[Install]
WantedBy=multi-user.target
EOF

    # Create hotspot manager script
    cat > "/usr/local/bin/hotspot-manager" << 'EOF'
#!/bin/bash

INTERFACE="wlan0"
HOSTAPD_CONFIG="/etc/hostapd/hostapd.conf"

start_hotspot() {
    echo "Starting WiFi hotspot..."
    
    # Configure interface
    ip addr flush dev $INTERFACE
    ip addr add 192.168.4.1/24 dev $INTERFACE
    ip link set $INTERFACE up
    
    # Apply iptables rules
    /etc/iptables-hotspot.sh
    
    # Start services
    systemctl start hostapd
    systemctl start dnsmasq
    
    echo "WiFi hotspot started"
}

stop_hotspot() {
    echo "Stopping WiFi hotspot..."
    
    # Stop services
    systemctl stop hostapd
    systemctl stop dnsmasq
    
    # Flush interface
    ip addr flush dev $INTERFACE
    ip link set $INTERFACE down
    
    echo "WiFi hotspot stopped"
}

case "$1" in
    start)
        start_hotspot
        ;;
    stop)
        stop_hotspot
        ;;
    restart)
        stop_hotspot
        sleep 2
        start_hotspot
        ;;
    status)
        if systemctl is-active --quiet hostapd && systemctl is-active --quiet dnsmasq; then
            echo "Hotspot is running"
            exit 0
        else
            echo "Hotspot is not running"
            exit 1
        fi
        ;;
    *)
        echo "Usage: $0 {start|stop|restart|status}"
        exit 1
        ;;
esac
EOF
    
    chmod +x /usr/local/bin/hotspot-manager
    
    # Enable the service
    systemctl daemon-reload
    systemctl enable orangepi-hotspot.service
    
    log "Hotspot service created and enabled"
}

install_hostapd_dnsmasq() {
    log "Installing hostapd and dnsmasq..."
    apt-get update
    apt-get install -y hostapd dnsmasq iptables-persistent
    
    # Stop services during configuration
    systemctl stop hostapd
    systemctl stop dnsmasq
    systemctl disable hostapd
    systemctl disable dnsmasq
    
    log "Packages installed"
}

# Main setup function
setup_hotspot() {
    local ssid="$1"
    local password="$2"
    local channel="$3"
    local ip="$4"
    local dhcp_range="$5"
    
    log "Setting up WiFi hotspot..."
    
    install_hostapd_dnsmasq
    setup_hostapd "$ssid" "$password" "$channel"
    setup_dnsmasq "$ip" "$dhcp_range"
    setup_network_interfaces "$ip"
    create_hotspot_service
    
    log "WiFi hotspot setup complete!"
    log "SSID: ${ssid:-$DEFAULT_SSID}"
    log "Password: ${password:-$DEFAULT_PASSWORD}"
    log "IP: ${ip:-$DEFAULT_IP}"
    log ""
    log "Use 'sudo hotspot-manager start' to start the hotspot"
    log "Use 'sudo systemctl enable orangepi-hotspot' to start on boot"
}

# Main execution
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    case "${1:-setup}" in
        "setup")
            setup_hotspot "$2" "$3" "$4" "$5" "$6"
            ;;
        "start"|"stop"|"restart"|"status")
            if [[ -f "/usr/local/bin/hotspot-manager" ]]; then
                /usr/local/bin/hotspot-manager "$1"
            else
                echo "Hotspot not configured. Run '$0 setup' first."
                exit 1
            fi
            ;;
        *)
            echo "Usage: $0 [setup|start|stop|restart|status] [ssid] [password] [channel] [ip] [dhcp_range]"
            echo "  setup [options]  - Setup WiFi hotspot with optional parameters"
            echo "  start            - Start the hotspot"
            echo "  stop             - Stop the hotspot"
            echo "  restart          - Restart the hotspot"
            echo "  status           - Check hotspot status"
            exit 1
            ;;
    esac
fi
