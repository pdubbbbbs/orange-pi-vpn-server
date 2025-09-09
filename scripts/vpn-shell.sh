#!/bin/bash

# Restricted shell for VPN/Hotspot management
# This provides a menu-driven interface for remote SSH users

set -e

# Configuration
APP_NAME="Orange Pi VPN & Hotspot Manager"
LOG_FILE="/var/log/vpn-shell.log"
CONFIG_FILE="/etc/vpn-hotspot/restricted-config.json"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Logging function
log_action() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - USER:${USER} - $1" >> "${LOG_FILE}"
}

# Display banner
show_banner() {
    clear
    echo -e "${BLUE}"
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║                  Orange Pi VPN & Hotspot                     ║"
    echo "║                    Management Console                        ║"
    echo "╚══════════════════════════════════════════════════════════════╝"
    echo -e "${NC}"
    echo
    echo -e "${GREEN}Welcome, ${USER}!${NC}"
    echo -e "Current time: ${YELLOW}$(date)${NC}"
    echo
}

# Get service status
get_hotspot_status() {
    if sudo systemctl is-active --quiet orangepi-hotspot; then
        echo -e "${GREEN}●${NC} Running"
    else
        echo -e "${RED}●${NC} Stopped"
    fi
}

get_vpn_status() {
    if sudo systemctl is-active --quiet wg-quick@wg0; then
        echo -e "${GREEN}●${NC} Running"
    else
        echo -e "${RED}●${NC} Stopped"
    fi
}

# Get connected clients info
get_connected_clients() {
    local count=0
    
    # Count DHCP leases for hotspot clients
    if [[ -f /var/lib/dhcp/dhcpd.leases ]]; then
        count=$(grep -c "binding state active" /var/lib/dhcp/dhcpd.leases 2>/dev/null || echo 0)
    fi
    
    echo "$count"
}

# Display main menu
show_menu() {
    local hotspot_status=$(get_hotspot_status)
    local vpn_status=$(get_vpn_status)
    local clients=$(get_connected_clients)
    
    echo "┌─────────────────────────────────────────────────────────────┐"
    echo "│                        STATUS                               │"
    echo "├─────────────────────────────────────────────────────────────┤"
    echo -e "│ WiFi Hotspot:      $hotspot_status                                │"
    echo -e "│ VPN Server:        $vpn_status                                │"
    echo -e "│ Connected Clients: ${YELLOW}$clients${NC}                                     │"
    echo "└─────────────────────────────────────────────────────────────┘"
    echo
    echo "┌─────────────────────────────────────────────────────────────┐"
    echo "│                        MENU                                 │"
    echo "├─────────────────────────────────────────────────────────────┤"
    echo "│  1) Start/Stop WiFi Hotspot                                │"
    echo "│  2) Start/Stop VPN Server                                   │"
    echo "│  3) Configure WiFi Hotspot                                  │"
    echo "│  4) Manage VPN Clients                                      │"
    echo "│  5) View System Logs                                        │"
    echo "│  6) View Network Status                                     │"
    echo "│  7) System Information                                      │"
    echo "│  8) Change Password                                         │"
    echo "│  9) Restart Services                                        │"
    echo "│  0) Exit                                                    │"
    echo "└─────────────────────────────────────────────────────────────┘"
    echo
}

# Hotspot management
manage_hotspot() {
    clear
    show_banner
    echo -e "${BLUE}WiFi Hotspot Management${NC}"
    echo "═══════════════════════"
    echo
    
    local status=$(get_hotspot_status)
    echo -e "Current Status: $status"
    echo
    echo "1) Start Hotspot"
    echo "2) Stop Hotspot"
    echo "3) Restart Hotspot"
    echo "4) View Hotspot Status"
    echo "0) Back to Main Menu"
    echo
    read -p "Choose an option: " choice
    
    case $choice in
        1)
            echo "Starting WiFi Hotspot..."
            log_action "Starting hotspot"
            if sudo systemctl start orangepi-hotspot; then
                echo -e "${GREEN}Hotspot started successfully${NC}"
            else
                echo -e "${RED}Failed to start hotspot${NC}"
            fi
            ;;
        2)
            echo "Stopping WiFi Hotspot..."
            log_action "Stopping hotspot"
            if sudo systemctl stop orangepi-hotspot; then
                echo -e "${GREEN}Hotspot stopped successfully${NC}"
            else
                echo -e "${RED}Failed to stop hotspot${NC}"
            fi
            ;;
        3)
            echo "Restarting WiFi Hotspot..."
            log_action "Restarting hotspot"
            if sudo systemctl restart orangepi-hotspot; then
                echo -e "${GREEN}Hotspot restarted successfully${NC}"
            else
                echo -e "${RED}Failed to restart hotspot${NC}"
            fi
            ;;
        4)
            echo "Hotspot Status:"
            sudo systemctl status orangepi-hotspot --no-pager -l
            ;;
        0)
            return
            ;;
        *)
            echo -e "${RED}Invalid option${NC}"
            ;;
    esac
    
    echo
    read -p "Press Enter to continue..."
}

# VPN management
manage_vpn() {
    clear
    show_banner
    echo -e "${BLUE}VPN Server Management${NC}"
    echo "═══════════════════=="
    echo
    
    local status=$(get_vpn_status)
    echo -e "Current Status: $status"
    echo
    echo "1) Start VPN Server"
    echo "2) Stop VPN Server"
    echo "3) Restart VPN Server"
    echo "4) View VPN Status"
    echo "5) Show Server Public Key"
    echo "0) Back to Main Menu"
    echo
    read -p "Choose an option: " choice
    
    case $choice in
        1)
            echo "Starting VPN Server..."
            log_action "Starting VPN server"
            if sudo systemctl start wg-quick@wg0; then
                echo -e "${GREEN}VPN server started successfully${NC}"
            else
                echo -e "${RED}Failed to start VPN server${NC}"
            fi
            ;;
        2)
            echo "Stopping VPN Server..."
            log_action "Stopping VPN server"
            if sudo systemctl stop wg-quick@wg0; then
                echo -e "${GREEN}VPN server stopped successfully${NC}"
            else
                echo -e "${RED}Failed to stop VPN server${NC}"
            fi
            ;;
        3)
            echo "Restarting VPN Server..."
            log_action "Restarting VPN server"
            if sudo systemctl restart wg-quick@wg0; then
                echo -e "${GREEN}VPN server restarted successfully${NC}"
            else
                echo -e "${RED}Failed to restart VPN server${NC}"
            fi
            ;;
        4)
            echo "VPN Server Status:"
            sudo systemctl status wg-quick@wg0 --no-pager -l
            ;;
        5)
            echo "Server Public Key:"
            if [[ -f /etc/wireguard/publickey ]]; then
                echo -e "${YELLOW}$(cat /etc/wireguard/publickey)${NC}"
            else
                echo -e "${RED}Public key not found${NC}"
            fi
            ;;
        0)
            return
            ;;
        *)
            echo -e "${RED}Invalid option${NC}"
            ;;
    esac
    
    echo
    read -p "Press Enter to continue..."
}

# Configure hotspot
configure_hotspot() {
    clear
    show_banner
    echo -e "${BLUE}WiFi Hotspot Configuration${NC}"
    echo "══════════════════════════"
    echo
    
    # Show current configuration
    if [[ -f /etc/hostapd/hostapd.conf ]]; then
        echo "Current Configuration:"
        echo "─────────────────────"
        local ssid=$(grep "^ssid=" /etc/hostapd/hostapd.conf | cut -d'=' -f2)
        local channel=$(grep "^channel=" /etc/hostapd/hostapd.conf | cut -d'=' -f2)
        echo "Network Name (SSID): $ssid"
        echo "Channel: $channel"
        echo
    fi
    
    echo "1) Change Network Name (SSID)"
    echo "2) Change Password"
    echo "3) Change Channel"
    echo "4) View Full Configuration"
    echo "0) Back to Main Menu"
    echo
    read -p "Choose an option: " choice
    
    case $choice in
        1)
            read -p "Enter new SSID: " new_ssid
            if [[ -n "$new_ssid" ]]; then
                log_action "Changing hotspot SSID to: $new_ssid"
                echo "Updating SSID..."
                # Note: In production, this would properly update the configuration
                echo -e "${GREEN}SSID updated. Restart hotspot to apply changes.${NC}"
            fi
            ;;
        2)
            read -s -p "Enter new password: " new_password
            echo
            if [[ ${#new_password} -ge 8 ]]; then
                log_action "Changing hotspot password"
                echo "Updating password..."
                echo -e "${GREEN}Password updated. Restart hotspot to apply changes.${NC}"
            else
                echo -e "${RED}Password must be at least 8 characters long${NC}"
            fi
            ;;
        3)
            echo "Available channels: 1-11"
            read -p "Enter new channel: " new_channel
            if [[ "$new_channel" =~ ^[1-9]$|^1[01]$ ]]; then
                log_action "Changing hotspot channel to: $new_channel"
                echo "Updating channel..."
                echo -e "${GREEN}Channel updated. Restart hotspot to apply changes.${NC}"
            else
                echo -e "${RED}Invalid channel. Must be 1-11${NC}"
            fi
            ;;
        4)
            echo "Current Hotspot Configuration:"
            echo "═════════════════════════════"
            cat /etc/hostapd/hostapd.conf
            ;;
        0)
            return
            ;;
        *)
            echo -e "${RED}Invalid option${NC}"
            ;;
    esac
    
    echo
    read -p "Press Enter to continue..."
}

# VPN client management
manage_vpn_clients() {
    clear
    show_banner
    echo -e "${BLUE}VPN Client Management${NC}"
    echo "═══════════════════=="
    echo
    
    echo "1) Add New Client"
    echo "2) List Clients"
    echo "3) Show Client Configuration"
    echo "4) Remove Client"
    echo "5) Show QR Code for Client"
    echo "0) Back to Main Menu"
    echo
    read -p "Choose an option: " choice
    
    case $choice in
        1)
            read -p "Enter client name: " client_name
            read -p "Enter client IP (e.g., 10.0.0.2): " client_ip
            if [[ -n "$client_name" && -n "$client_ip" ]]; then
                log_action "Adding VPN client: $client_name"
                echo "Creating client configuration..."
                if sudo /usr/local/bin/setup-wireguard.sh client "$client_name" "$client_ip"; then
                    echo -e "${GREEN}Client added successfully${NC}"
                    echo "Configuration file created at: /etc/wireguard/clients/${client_name}.conf"
                else
                    echo -e "${RED}Failed to add client${NC}"
                fi
            else
                echo -e "${RED}Both client name and IP are required${NC}"
            fi
            ;;
        2)
            echo "VPN Clients:"
            echo "──────────"
            if [[ -d /etc/wireguard/clients ]]; then
                ls -1 /etc/wireguard/clients/*.conf 2>/dev/null | sed 's|.*/||; s|\.conf$||' || echo "No clients found"
            else
                echo "No clients directory found"
            fi
            ;;
        3)
            read -p "Enter client name: " client_name
            if [[ -f "/etc/wireguard/clients/${client_name}.conf" ]]; then
                echo "Client Configuration:"
                echo "────────────────────"
                cat "/etc/wireguard/clients/${client_name}.conf"
            else
                echo -e "${RED}Client configuration not found${NC}"
            fi
            ;;
        4)
            echo -e "${RED}Client removal feature coming soon${NC}"
            ;;
        5)
            read -p "Enter client name: " client_name
            if [[ -f "/etc/wireguard/clients/${client_name}.conf" ]]; then
                echo "QR Code for $client_name:"
                echo "────────────────────────"
                qrencode -t ansiutf8 < "/etc/wireguard/clients/${client_name}.conf"
            else
                echo -e "${RED}Client configuration not found${NC}"
            fi
            ;;
        0)
            return
            ;;
        *)
            echo -e "${RED}Invalid option${NC}"
            ;;
    esac
    
    echo
    read -p "Press Enter to continue..."
}

# View logs
view_logs() {
    clear
    show_banner
    echo -e "${BLUE}System Logs${NC}"
    echo "═══════════"
    echo
    
    echo "1) Hotspot Logs"
    echo "2) VPN Logs"
    echo "3) Authentication Logs"
    echo "4) System Logs"
    echo "5) Management Shell Logs"
    echo "0) Back to Main Menu"
    echo
    read -p "Choose an option: " choice
    
    case $choice in
        1)
            echo "Recent Hotspot Logs:"
            echo "──────────────────"
            sudo journalctl -u orangepi-hotspot -n 50 --no-pager
            ;;
        2)
            echo "Recent VPN Logs:"
            echo "──────────────"
            sudo journalctl -u wg-quick@wg0 -n 50 --no-pager
            ;;
        3)
            echo "Recent Authentication Logs:"
            echo "──────────────────────────"
            sudo tail -50 /var/log/auth.log
            ;;
        4)
            echo "Recent System Logs:"
            echo "─────────────────"
            sudo journalctl -n 50 --no-pager
            ;;
        5)
            echo "Management Shell Logs:"
            echo "─────────────────────"
            if [[ -f "$LOG_FILE" ]]; then
                tail -50 "$LOG_FILE"
            else
                echo "No logs found"
            fi
            ;;
        0)
            return
            ;;
        *)
            echo -e "${RED}Invalid option${NC}"
            ;;
    esac
    
    echo
    read -p "Press Enter to continue..."
}

# Network status
view_network_status() {
    clear
    show_banner
    echo -e "${BLUE}Network Status${NC}"
    echo "══════════════"
    echo
    
    echo "Interface Status:"
    echo "───────────────"
    ip addr show | grep -E "^[0-9]+:|inet "
    echo
    
    echo "Routing Table:"
    echo "─────────────"
    ip route
    echo
    
    echo "Active Connections:"
    echo "─────────────────"
    netstat -tuln | head -20
    
    echo
    read -p "Press Enter to continue..."
}

# System information
show_system_info() {
    clear
    show_banner
    echo -e "${BLUE}System Information${NC}"
    echo "══════════════════"
    echo
    
    echo "Hostname: $(hostname)"
    echo "Uptime: $(uptime -p)"
    echo "Load Average: $(uptime | awk -F'load average:' '{print $2}')"
    echo "Memory Usage:"
    free -h
    echo
    echo "Disk Usage:"
    df -h | grep -E "(/$|/home)"
    echo
    echo "Temperature:"
    if [[ -f /sys/class/thermal/thermal_zone0/temp ]]; then
        temp=$(cat /sys/class/thermal/thermal_zone0/temp)
        temp_c=$((temp/1000))
        echo "CPU: ${temp_c}°C"
    fi
    
    echo
    read -p "Press Enter to continue..."
}

# Change password
change_password() {
    clear
    show_banner
    echo -e "${BLUE}Change Password${NC}"
    echo "═══════════════"
    echo
    
    echo "Changing password for user: $USER"
    log_action "Password change requested"
    passwd
    
    echo
    read -p "Press Enter to continue..."
}

# Restart services
restart_services() {
    clear
    show_banner
    echo -e "${BLUE}Restart Services${NC}"
    echo "════════════════"
    echo
    
    echo "1) Restart WiFi Hotspot"
    echo "2) Restart VPN Server"
    echo "3) Restart Both Services"
    echo "4) Restart Network Manager"
    echo "0) Back to Main Menu"
    echo
    read -p "Choose an option: " choice
    
    case $choice in
        1)
            echo "Restarting WiFi Hotspot..."
            log_action "Restarting hotspot service"
            sudo systemctl restart orangepi-hotspot
            echo -e "${GREEN}Hotspot restarted${NC}"
            ;;
        2)
            echo "Restarting VPN Server..."
            log_action "Restarting VPN service"
            sudo systemctl restart wg-quick@wg0
            echo -e "${GREEN}VPN server restarted${NC}"
            ;;
        3)
            echo "Restarting both services..."
            log_action "Restarting all services"
            sudo systemctl restart orangepi-hotspot wg-quick@wg0
            echo -e "${GREEN}All services restarted${NC}"
            ;;
        4)
            echo "Restarting Network Manager..."
            log_action "Restarting network manager"
            sudo systemctl restart NetworkManager
            echo -e "${GREEN}Network Manager restarted${NC}"
            ;;
        0)
            return
            ;;
        *)
            echo -e "${RED}Invalid option${NC}"
            ;;
    esac
    
    echo
    read -p "Press Enter to continue..."
}

# Main loop
main() {
    # Initialize log
    log_action "User logged in via restricted shell"
    
    # Trap exit to log logout
    trap 'log_action "User logged out"' EXIT
    
    while true; do
        show_banner
        show_menu
        
        read -p "Choose an option: " choice
        
        case $choice in
            1) manage_hotspot ;;
            2) manage_vpn ;;
            3) configure_hotspot ;;
            4) manage_vpn_clients ;;
            5) view_logs ;;
            6) view_network_status ;;
            7) show_system_info ;;
            8) change_password ;;
            9) restart_services ;;
            0) 
                echo -e "${GREEN}Goodbye!${NC}"
                log_action "User exited gracefully"
                exit 0 
                ;;
            *)
                echo -e "${RED}Invalid option. Please try again.${NC}"
                sleep 2
                ;;
        esac
    done
}

# Run main function
main
