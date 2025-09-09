#!/bin/bash

set -e

# WireGuard configuration script for Orange Pi Zero
WGCONFIG_DIR="/etc/wireguard"
SERVER_PRIVATE_KEY_FILE="${WGCONFIG_DIR}/privatekey"
SERVER_PUBLIC_KEY_FILE="${WGCONFIG_DIR}/publickey"
WG_CONFIG_FILE="${WGCONFIG_DIR}/wg0.conf"

# Network configuration
WG_INTERFACE="wg0"
WG_PORT="51820"
WG_SERVER_IP="10.0.0.1/24"
WG_CLIENT_RANGE="10.0.0.0/24"

log() {
    echo "[WG Setup] $1"
}

setup_wireguard_server() {
    log "Setting up WireGuard server..."
    
    # Create WireGuard directory
    mkdir -p "${WGCONFIG_DIR}"
    chmod 700 "${WGCONFIG_DIR}"
    
    # Generate server keys if they don't exist
    if [[ ! -f "${SERVER_PRIVATE_KEY_FILE}" ]]; then
        log "Generating server keys..."
        wg genkey | tee "${SERVER_PRIVATE_KEY_FILE}" | wg pubkey > "${SERVER_PUBLIC_KEY_FILE}"
        chmod 600 "${SERVER_PRIVATE_KEY_FILE}"
        chmod 644 "${SERVER_PUBLIC_KEY_FILE}"
    fi
    
    SERVER_PRIVATE_KEY=$(cat "${SERVER_PRIVATE_KEY_FILE}")
    SERVER_PUBLIC_KEY=$(cat "${SERVER_PUBLIC_KEY_FILE}")
    
    # Create WireGuard server configuration
    cat > "${WG_CONFIG_FILE}" << EOF
[Interface]
PrivateKey = ${SERVER_PRIVATE_KEY}
Address = ${WG_SERVER_IP}
ListenPort = ${WG_PORT}
SaveConfig = true

# Enable IP forwarding
PostUp = echo 1 > /proc/sys/net/ipv4/ip_forward
# Add iptables rules for NAT
PostUp = iptables -A FORWARD -i %i -j ACCEPT; iptables -A FORWARD -o %i -j ACCEPT; iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE
PostUp = iptables -t nat -A POSTROUTING -o wlan0 -j MASQUERADE
# Remove iptables rules on shutdown
PostDown = iptables -D FORWARD -i %i -j ACCEPT; iptables -D FORWARD -o %i -j ACCEPT; iptables -t nat -D POSTROUTING -o eth0 -j MASQUERADE
PostDown = iptables -t nat -D POSTROUTING -o wlan0 -j MASQUERADE

# Client configurations will be added here automatically
EOF
    
    chmod 600 "${WG_CONFIG_FILE}"
    
    log "WireGuard server configuration created"
    log "Server public key: ${SERVER_PUBLIC_KEY}"
    
    # Enable WireGuard service
    systemctl enable wg-quick@wg0
    
    # Configure IP forwarding permanently
    echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf
    
    log "WireGuard server setup complete"
}

generate_client_config() {
    local client_name="$1"
    local client_ip="$2"
    
    if [[ -z "$client_name" || -z "$client_ip" ]]; then
        echo "Usage: generate_client_config <client_name> <client_ip>"
        return 1
    fi
    
    log "Generating client configuration for ${client_name}..."
    
    CLIENT_DIR="${WGCONFIG_DIR}/clients"
    mkdir -p "${CLIENT_DIR}"
    
    CLIENT_PRIVATE_KEY_FILE="${CLIENT_DIR}/${client_name}_private.key"
    CLIENT_PUBLIC_KEY_FILE="${CLIENT_DIR}/${client_name}_public.key"
    CLIENT_CONFIG_FILE="${CLIENT_DIR}/${client_name}.conf"
    
    # Generate client keys
    wg genkey | tee "${CLIENT_PRIVATE_KEY_FILE}" | wg pubkey > "${CLIENT_PUBLIC_KEY_FILE}"
    chmod 600 "${CLIENT_PRIVATE_KEY_FILE}"
    chmod 644 "${CLIENT_PUBLIC_KEY_FILE}"
    
    CLIENT_PRIVATE_KEY=$(cat "${CLIENT_PRIVATE_KEY_FILE}")
    CLIENT_PUBLIC_KEY=$(cat "${CLIENT_PUBLIC_KEY_FILE}")
    SERVER_PUBLIC_KEY=$(cat "${SERVER_PUBLIC_KEY_FILE}")
    
    # Create client configuration file
    cat > "${CLIENT_CONFIG_FILE}" << EOF
[Interface]
PrivateKey = ${CLIENT_PRIVATE_KEY}
Address = ${client_ip}/24
DNS = 8.8.8.8, 1.1.1.1

[Peer]
PublicKey = ${SERVER_PUBLIC_KEY}
Endpoint = YOUR_SERVER_IP:${WG_PORT}
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = 25
EOF
    
    # Add client to server configuration
    cat >> "${WG_CONFIG_FILE}" << EOF

# Client: ${client_name}
[Peer]
PublicKey = ${CLIENT_PUBLIC_KEY}
AllowedIPs = ${client_ip}/32
EOF
    
    log "Client configuration generated: ${CLIENT_CONFIG_FILE}"
    log "Client public key: ${CLIENT_PUBLIC_KEY}"
    
    # Generate QR code for mobile clients
    if command -v qrencode >/dev/null 2>&1; then
        qrencode -t ansiutf8 < "${CLIENT_CONFIG_FILE}"
        qrencode -o "${CLIENT_DIR}/${client_name}_qr.png" < "${CLIENT_CONFIG_FILE}"
        log "QR code generated: ${CLIENT_DIR}/${client_name}_qr.png"
    fi
}

# Main execution
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    case "${1:-setup}" in
        "setup")
            setup_wireguard_server
            ;;
        "client")
            generate_client_config "$2" "$3"
            ;;
        *)
            echo "Usage: $0 [setup|client] [client_name] [client_ip]"
            echo "  setup                    - Setup WireGuard server"
            echo "  client <name> <ip>       - Generate client configuration"
            exit 1
            ;;
    esac
fi
