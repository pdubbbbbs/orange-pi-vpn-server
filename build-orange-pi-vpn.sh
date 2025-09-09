#!/bin/bash

set -e

# Configuration
PROJECT_DIR="$(pwd)"
BUILD_DIR="${PROJECT_DIR}/build"
SCRIPTS_DIR="${PROJECT_DIR}/scripts"
CONFIGS_DIR="${PROJECT_DIR}/configs"
GUI_DIR="${PROJECT_DIR}/gui"

# Image configuration
IMAGE_SIZE="4G"
ROOT_PASSWORD="orangepi"
USERNAME="vpnuser"
USER_PASSWORD="vpnuser"
HOSTNAME="orangepi-vpn"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log() {
    echo -e "${GREEN}[$(date '+%Y-%m-%d %H:%M:%S')] $1${NC}"
}

warn() {
    echo -e "${YELLOW}[$(date '+%Y-%m-%d %H:%M:%S')] WARNING: $1${NC}"
}

error() {
    echo -e "${RED}[$(date '+%Y-%m-%d %H:%M:%S')] ERROR: $1${NC}"
    exit 1
}

cleanup() {
    log "Cleaning up..."
    sudo umount -f "${BUILD_DIR}/rootfs"/{proc,sys,dev/pts,dev} 2>/dev/null || true
    sudo kpartx -d "${BUILD_DIR}/orange-pi-vpn.img" 2>/dev/null || true
}

trap cleanup EXIT

main() {
    log "Starting Orange Pi Zero VPN/Hotspot OS build..."
    
    # Check if running as root for some operations
    if [[ $EUID -eq 0 ]]; then
        error "This script should not be run as root. Use sudo when needed."
    fi
    
    # Create build directory
    mkdir -p "${BUILD_DIR}"
    cd "${BUILD_DIR}"
    
    # Step 1: Create base image
    create_base_image
    
    # Step 2: Setup base system
    setup_base_system
    
    # Step 3: Install and configure VPN server
    install_vpn_server
    
    # Step 4: Setup WiFi hotspot
    setup_wifi_hotspot
    
    # Step 5: Install desktop environment
    install_desktop_environment
    
    # Step 6: Create management GUI
    create_management_gui
    
    # Step 7: Apply security hardening
    apply_security_hardening
    
    # Step 8: Final system configuration
    final_system_config
    
    log "Build complete! Image available at: ${BUILD_DIR}/orange-pi-vpn.img"
    log "Flash to microSD with: sudo dd if=${BUILD_DIR}/orange-pi-vpn.img of=/dev/sdX bs=4M status=progress"
}

create_base_image() {
    log "Creating base disk image..."
    
    # Create raw disk image
    fallocate -l "${IMAGE_SIZE}" orange-pi-vpn.img
    
    # Create partition table
    parted orange-pi-vpn.img --script mklabel msdos
    parted orange-pi-vpn.img --script mkpart primary ext4 1MB 100%
    parted orange-pi-vpn.img --script set 1 boot on
    
    # Setup loop device
    sudo kpartx -av orange-pi-vpn.img
    LOOP_DEVICE=$(sudo kpartx -l orange-pi-vpn.img | head -n1 | awk '{print $1}')
    
    # Format partition
    sudo mkfs.ext4 -L rootfs "/dev/mapper/${LOOP_DEVICE}"
    
    # Mount partition
    mkdir -p rootfs
    sudo mount "/dev/mapper/${LOOP_DEVICE}" rootfs
    
    log "Base image created and mounted"
}

setup_base_system() {
    log "Setting up base Debian system..."
    
    # Bootstrap Debian system
    sudo debootstrap --arch=armhf --foreign bookworm rootfs http://deb.debian.org/debian
    
    # Copy qemu static for chroot
    sudo cp /usr/bin/qemu-arm-static rootfs/usr/bin/
    
    # Complete bootstrap
    sudo chroot rootfs /debootstrap/debootstrap --second-stage
    
    # Configure basic system
    cat << 'EOF' | sudo tee rootfs/etc/hostname > /dev/null
orangepi-vpn
EOF
    
    cat << 'EOF' | sudo tee rootfs/etc/hosts > /dev/null
127.0.0.1    localhost
127.0.1.1    orangepi-vpn
::1          localhost ip6-localhost ip6-loopback
ff02::1      ip6-allnodes
ff02::2      ip6-allrouters
EOF
    
    # Configure sources.list
    cat << 'EOF' | sudo tee rootfs/etc/apt/sources.list > /dev/null
deb http://deb.debian.org/debian bookworm main contrib non-free-firmware
deb-src http://deb.debian.org/debian bookworm main contrib non-free-firmware
deb http://deb.debian.org/debian-security/ bookworm-security main contrib non-free-firmware
deb-src http://deb.debian.org/debian-security/ bookworm-security main contrib non-free-firmware
deb http://deb.debian.org/debian bookworm-updates main contrib non-free-firmware
deb-src http://deb.debian.org/debian bookworm-updates main contrib non-free-firmware
EOF
    
    # Setup fstab
    cat << 'EOF' | sudo tee rootfs/etc/fstab > /dev/null
/dev/mmcblk0p1 / ext4 defaults,noatime 0 1
tmpfs /tmp tmpfs defaults,noatime,mode=1777 0 0
EOF
    
    log "Base system setup complete"
}

install_vpn_server() {
    log "Installing and configuring VPN server..."
    
    # Install WireGuard and OpenVPN
    sudo chroot rootfs apt-get update
    sudo chroot rootfs apt-get install -y wireguard wireguard-tools openvpn easy-rsa iptables-persistent qrencode
    
    # Copy WireGuard setup script
    sudo cp "${SCRIPTS_DIR}/setup-wireguard.sh" rootfs/usr/local/bin/
    sudo chmod +x rootfs/usr/local/bin/setup-wireguard.sh
    
    # Run WireGuard setup in chroot
    sudo chroot rootfs /usr/local/bin/setup-wireguard.sh setup
    
    log "VPN server configured"
}

setup_wifi_hotspot() {
    log "Setting up WiFi hotspot..."
    
    # Install hostapd and dnsmasq
    sudo chroot rootfs apt-get install -y hostapd dnsmasq dhcpcd5
    
    # Copy hotspot setup script
    sudo cp "${SCRIPTS_DIR}/setup-hotspot.sh" rootfs/usr/local/bin/
    sudo chmod +x rootfs/usr/local/bin/setup-hotspot.sh
    
    # Run hotspot setup in chroot
    sudo chroot rootfs /usr/local/bin/setup-hotspot.sh setup
    
    log "WiFi hotspot configured"
}

install_desktop_environment() {
    log "Installing desktop environment..."
    
    # Install minimal XFCE desktop
    sudo chroot rootfs apt-get install -y xfce4 xfce4-goodies lightdm firefox-esr
    
    # Install additional GUI tools and Python for our control app
    sudo chroot rootfs apt-get install -y network-manager-gnome zenity python3 python3-tk python3-pip
    
    # Install Python dependencies
    sudo chroot rootfs pip3 install --break-system-packages requests
    
    log "Desktop environment installed"
}

create_management_gui() {
    log "Creating management GUI applications..."
    
    # Copy GUI application
    sudo cp "${GUI_DIR}/vpn-hotspot-control.py" rootfs/usr/local/bin/vpn-hotspot-control
    sudo chmod +x rootfs/usr/local/bin/vpn-hotspot-control
    
    # Create desktop entry
    sudo mkdir -p rootfs/usr/share/applications
    sudo cp "${GUI_DIR}/vpn-hotspot-control.desktop" rootfs/usr/share/applications/
    
    # Create simple icon (text-based)
    sudo mkdir -p rootfs/usr/share/icons
    cat << 'EOF' | sudo tee rootfs/usr/share/icons/vpn-hotspot-control.png > /dev/null
# This would be a real PNG icon in production
EOF
    
    # Add desktop shortcut for vpnuser
    sudo mkdir -p "rootfs/home/${USERNAME}/Desktop"
    sudo cp "${GUI_DIR}/vpn-hotspot-control.desktop" "rootfs/home/${USERNAME}/Desktop/"
    sudo chroot rootfs chown -R "${USERNAME}:${USERNAME}" "/home/${USERNAME}/Desktop"
    
    # Create autostart entry (optional)
    sudo mkdir -p "rootfs/home/${USERNAME}/.config/autostart"
    cat << 'EOF' | sudo tee "rootfs/home/${USERNAME}/.config/autostart/vpn-hotspot-control.desktop" > /dev/null
[Desktop Entry]
Type=Application
Name=VPN Hotspot Control
Exec=/usr/local/bin/vpn-hotspot-control
Hidden=false
X-GNOME-Autostart-enabled=true
EOF
    sudo chroot rootfs chown -R "${USERNAME}:${USERNAME}" "/home/${USERNAME}/.config"
    
    log "Management GUI applications created"
}

apply_security_hardening() {
    log "Applying security hardening..."
    
    # Copy security hardening script
    sudo cp "${SCRIPTS_DIR}/security-hardening.sh" rootfs/usr/local/bin/
    sudo chmod +x rootfs/usr/local/bin/security-hardening.sh
    
    # Copy restricted SSH setup scripts
    sudo cp "${SCRIPTS_DIR}/vpn-shell.sh" rootfs/usr/local/bin/
    sudo cp "${SCRIPTS_DIR}/setup-restricted-ssh.sh" rootfs/usr/local/bin/
    sudo cp "${SCRIPTS_DIR}/setup-encrypted-dns.sh" rootfs/usr/local/bin/
    sudo chmod +x rootfs/usr/local/bin/vpn-shell.sh
    sudo chmod +x rootfs/usr/local/bin/setup-restricted-ssh.sh
    sudo chmod +x rootfs/usr/local/bin/setup-encrypted-dns.sh
    
    # Run security hardening in chroot
    sudo chroot rootfs /usr/local/bin/security-hardening.sh
    
    # Setup restricted SSH access
    sudo chroot rootfs /usr/local/bin/setup-restricted-ssh.sh vpnmanager SecureVPN2024!
    
    # Setup encrypted DNS with DoH, DoT, and ECH
    sudo chroot rootfs /usr/local/bin/setup-encrypted-dns.sh
    
    log "Security hardening applied"
}

final_system_config() {
    log "Final system configuration..."
    
    # Set root password
    echo "root:${ROOT_PASSWORD}" | sudo chroot rootfs chpasswd
    
    # Create user account
    sudo chroot rootfs useradd -m -s /bin/bash "${USERNAME}"
    echo "${USERNAME}:${USER_PASSWORD}" | sudo chroot rootfs chpasswd
    sudo chroot rootfs usermod -aG sudo "${USERNAME}"
    
    # Enable services
    sudo chroot rootfs systemctl enable ssh
    sudo chroot rootfs systemctl enable lightdm
    sudo chroot rootfs systemctl enable fail2ban
    sudo chroot rootfs systemctl enable wg-quick@wg0
    sudo chroot rootfs systemctl enable orangepi-hotspot
    
    # Create first boot script
    cat << 'EOF' | sudo tee rootfs/etc/rc.local > /dev/null
#!/bin/bash
# Orange Pi VPN/Hotspot first boot script

# Generate new SSH host keys on first boot for security
if [ ! -f /etc/ssh/.keys_generated ]; then
    echo "Generating new SSH host keys..."
    rm -f /etc/ssh/ssh_host_*
    ssh-keygen -t rsa -b 4096 -f /etc/ssh/ssh_host_rsa_key -N ""
    ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N ""
    chmod 600 /etc/ssh/ssh_host_*_key
    chmod 644 /etc/ssh/ssh_host_*_key.pub
    touch /etc/ssh/.keys_generated
    systemctl restart ssh
fi

# Initialize WireGuard server if not already done
if [ ! -f /etc/wireguard/.initialized ]; then
    echo "Initializing WireGuard server..."
    /usr/local/bin/setup-wireguard.sh setup
    touch /etc/wireguard/.initialized
fi

exit 0
EOF
    sudo chmod +x rootfs/etc/rc.local
    
    # Create welcome message
    cat << 'EOF' | sudo tee rootfs/etc/motd > /dev/null
     ____                             ____  _     _   ______  _   _ 
    / __ \                           |  _ \(_)   | | |___  / | | | |
   | |  | |_ __ __ _ _ __   __ _  ___  | |_) |_    | | |  / /  | |_| |
   | |  | | '__/ _` | '_ \ / _` |/ _ \ |  _ <| |   | | | / /   |  _  |
   | |__| | | | (_| | | | | (_| |  __/ | |_) | |  | |/ /____| | | |
    \____/|_|  \__,_|_| |_|\__, |\___| |____/|_|  |_/______|_| |_|
                            __/ |                                  
                           |___/         VPN & Hotspot Server     

Welcome to Orange Pi Zero VPN & Hotspot Server!

Default credentials:
- Username: vpnuser
- Password: vpnuser

Remote SSH Management:
- SSH Username: vpnmanager
- SSH Password: SecureVPN2024!
- SSH Command: ssh vpnmanager@<ip_address>

Management GUI: VPN & Hotspot Control (desktop icon)

Services:
- WiFi Hotspot: sudo hotspot-manager start/stop/status
- VPN Server: sudo systemctl start/stop wg-quick@wg0
- Add VPN Client: sudo setup-wireguard.sh client <name> <ip>

Security Features:
- Restricted SSH shell for remote management
- Hardened firewall with fail2ban
- Encrypted VPN with WireGuard
- Total encrypted DNS (DoH, DoT, DNSCrypt)
- Encrypted Client Hello (ECH) support
- Activity logging and monitoring

Please change default passwords and configure your services!
EOF
    
    # Clean up
    sudo chroot rootfs apt-get clean
    sudo rm rootfs/usr/bin/qemu-arm-static
    
    log "Final configuration complete"
}

# Run main function
main "$@"
