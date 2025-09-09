#!/bin/bash

set -e

# Security hardening script for Orange Pi Zero VPN/Hotspot server
# This script implements various security measures

log() {
    echo "[Security] $1"
}

configure_ssh() {
    log "Configuring SSH security..."
    
    # Backup original SSH config
    cp /etc/ssh/sshd_config /etc/ssh/sshd_config.backup
    
    # Create hardened SSH configuration
    cat > /etc/ssh/sshd_config << 'EOF'
# SSH Configuration - Hardened for Orange Pi VPN Server
Port 22
Protocol 2

# Authentication
PermitRootLogin no
PubkeyAuthentication yes
PasswordAuthentication yes
PermitEmptyPasswords no
ChallengeResponseAuthentication no
UsePAM yes

# Security settings
X11Forwarding no
PrintMotd no
AcceptEnv LANG LC_*
Subsystem sftp /usr/lib/openssh/sftp-server

# Rate limiting
MaxAuthTries 3
MaxStartups 2
LoginGraceTime 60

# Client alive settings
ClientAliveInterval 300
ClientAliveCountMax 0

# Allowed users (adjust as needed)
AllowUsers vpnuser

# Disable unused authentication methods
KerberosAuthentication no
GSSAPIAuthentication no
EOF

    # Generate new SSH host keys with stronger algorithms
    log "Regenerating SSH host keys..."
    rm -f /etc/ssh/ssh_host_*
    ssh-keygen -t rsa -b 4096 -f /etc/ssh/ssh_host_rsa_key -N ""
    ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N ""
    
    # Set proper permissions
    chmod 600 /etc/ssh/ssh_host_*_key
    chmod 644 /etc/ssh/ssh_host_*_key.pub
    
    log "SSH security configured"
}

configure_fail2ban() {
    log "Configuring fail2ban..."
    
    # Create fail2ban configuration for our services
    cat > /etc/fail2ban/jail.local << 'EOF'
[DEFAULT]
bantime = 3600
findtime = 600
maxretry = 3
backend = systemd

[sshd]
enabled = true
port = ssh
logpath = %(sshd_log)s
maxretry = 3

[wireguard]
enabled = true
port = 51820
protocol = udp
filter = wireguard
logpath = /var/log/syslog
maxretry = 3

[hostapd]
enabled = true
port = 80,443
protocol = tcp
filter = hostapd
logpath = /var/log/hostapd.log
maxretry = 5
EOF

    # Create WireGuard filter
    cat > /etc/fail2ban/filter.d/wireguard.conf << 'EOF'
[Definition]
failregex = ^.*wg0: Invalid handshake initiation from <HOST>:.*$
            ^.*wg0: Packet has invalid nonce.*from <HOST>:.*$
ignoreregex =
EOF

    # Create hostapd filter
    cat > /etc/fail2ban/filter.d/hostapd.conf << 'EOF'
[Definition]
failregex = ^.*hostapd.*: STA <HOST> IEEE 802\.11: authentication failed.*$
            ^.*hostapd.*: STA <HOST> IEEE 802\.11: associated$
            ^.*hostapd.*: AP-STA-DISCONNECTED <HOST>.*$
ignoreregex =
EOF

    # Enable and start fail2ban
    systemctl enable fail2ban
    systemctl restart fail2ban
    
    log "fail2ban configured"
}

configure_firewall() {
    log "Configuring UFW firewall..."
    
    # Reset UFW to defaults
    ufw --force reset
    
    # Default policies
    ufw default deny incoming
    ufw default allow outgoing
    
    # Allow SSH
    ufw allow ssh
    
    # Allow WireGuard
    ufw allow 51820/udp
    
    # Allow DNS for hotspot clients
    ufw allow 53/tcp
    ufw allow 53/udp
    
    # Allow DHCP for hotspot
    ufw allow 67/udp
    ufw allow 68/udp
    
    # Allow HTTP/HTTPS for management interface (if needed)
    # ufw allow 80/tcp
    # ufw allow 443/tcp
    
    # Allow hotspot traffic on internal interface
    ufw allow in on wlan0
    ufw allow out on wlan0
    
    # Enable UFW
    ufw --force enable
    
    log "UFW firewall configured"
}

harden_kernel() {
    log "Applying kernel hardening..."
    
    # Create sysctl hardening configuration
    cat > /etc/sysctl.d/99-hardening.conf << 'EOF'
# Network hardening
net.ipv4.ip_forward = 1
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv4.conf.all.log_martians = 1
net.ipv4.conf.default.log_martians = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.icmp_ignore_bogus_error_responses = 1
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_max_syn_backlog = 2048
net.ipv4.tcp_synack_retries = 3

# IPv6 hardening
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv6.conf.default.accept_source_route = 0

# Memory protection
kernel.dmesg_restrict = 1
kernel.kptr_restrict = 2
kernel.yama.ptrace_scope = 1

# File system hardening
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
fs.suid_dumpable = 0
EOF

    # Apply sysctl settings
    sysctl -p /etc/sysctl.d/99-hardening.conf
    
    log "Kernel hardening applied"
}

secure_services() {
    log "Securing system services..."
    
    # Disable unnecessary services
    SERVICES_TO_DISABLE=(
        "avahi-daemon"
        "bluetooth"
        "cups"
        "nfs-common"
        "rpcbind"
    )
    
    for service in "${SERVICES_TO_DISABLE[@]}"; do
        if systemctl is-enabled "$service" >/dev/null 2>&1; then
            systemctl disable "$service"
            systemctl stop "$service" || true
            log "Disabled service: $service"
        fi
    done
    
    # Secure shared memory
    if ! grep -q "/run/shm" /etc/fstab; then
        echo "tmpfs /run/shm tmpfs defaults,noexec,nosuid,nodev 0 0" >> /etc/fstab
    fi
    
    log "System services secured"
}

configure_logging() {
    log "Configuring system logging..."
    
    # Configure rsyslog for better security logging
    cat > /etc/rsyslog.d/50-security.conf << 'EOF'
# Security logging configuration
auth,authpriv.*                 /var/log/auth.log
*.*;auth,authpriv.none          -/var/log/syslog
daemon.info                     /var/log/daemon.log
kern.*                          -/var/log/kern.log
user.*                          -/var/log/user.log
mail.*                          -/var/log/mail.log

# VPN and Hotspot specific logging
local0.*                        /var/log/vpn.log
local1.*                        /var/log/hotspot.log
EOF

    # Create log rotation config
    cat > /etc/logrotate.d/security-logs << 'EOF'
/var/log/vpn.log /var/log/hotspot.log {
    daily
    rotate 30
    compress
    delaycompress
    missingok
    notifempty
    create 644 root root
}
EOF

    # Restart rsyslog
    systemctl restart rsyslog
    
    log "System logging configured"
}

setup_intrusion_detection() {
    log "Setting up basic intrusion detection..."
    
    # Install and configure rkhunter
    apt-get install -y rkhunter chkrootkit
    
    # Configure rkhunter
    cat > /etc/rkhunter.conf.local << 'EOF'
MIRRORS_MODE=0
UPDATE_MIRRORS=0
PKGMGR=DPKG
WEB_CMD="/usr/bin/curl"
SCRIPTWHITELIST=/usr/bin/egrep
SCRIPTWHITELIST=/usr/bin/fgrep
SCRIPTWHITELIST=/usr/bin/which
SCRIPTWHITELIST=/usr/bin/ldd
ALLOWHIDDENDIR=/etc/.java
ALLOWHIDDENDIR=/dev/.static
ALLOWHIDDENDIR=/dev/.udev
EOF

    # Create daily security check script
    cat > /usr/local/bin/daily-security-check.sh << 'EOF'
#!/bin/bash

LOG_FILE="/var/log/security-check.log"
DATE=$(date)

echo "=== Security Check - $DATE ===" >> $LOG_FILE

# Run rkhunter
echo "Running rkhunter..." >> $LOG_FILE
rkhunter --check --skip-keypress --report-warnings-only >> $LOG_FILE 2>&1

# Run chkrootkit
echo "Running chkrootkit..." >> $LOG_FILE
chkrootkit >> $LOG_FILE 2>&1

# Check for failed login attempts
echo "Recent failed login attempts:" >> $LOG_FILE
grep "Failed" /var/log/auth.log | tail -10 >> $LOG_FILE

# Check firewall status
echo "UFW status:" >> $LOG_FILE
ufw status >> $LOG_FILE

echo "=== End Security Check ===" >> $LOG_FILE
echo "" >> $LOG_FILE
EOF

    chmod +x /usr/local/bin/daily-security-check.sh
    
    # Add to cron
    echo "0 2 * * * root /usr/local/bin/daily-security-check.sh" >> /etc/crontab
    
    log "Intrusion detection configured"
}

create_security_certificates() {
    log "Creating security certificates..."
    
    # Create directory for certificates
    mkdir -p /etc/orange-pi-certs
    chmod 700 /etc/orange-pi-certs
    
    # Generate CA key and certificate
    openssl genrsa -out /etc/orange-pi-certs/ca-key.pem 4096
    openssl req -new -x509 -days 3650 -key /etc/orange-pi-certs/ca-key.pem \
        -out /etc/orange-pi-certs/ca-cert.pem \
        -subj "/C=US/ST=State/L=City/O=OrangePi-VPN/OU=CA/CN=OrangePi-VPN-CA"
    
    # Generate server key and certificate
    openssl genrsa -out /etc/orange-pi-certs/server-key.pem 4096
    openssl req -new -key /etc/orange-pi-certs/server-key.pem \
        -out /etc/orange-pi-certs/server.csr \
        -subj "/C=US/ST=State/L=City/O=OrangePi-VPN/OU=Server/CN=orangepi-vpn"
    openssl x509 -req -days 365 -in /etc/orange-pi-certs/server.csr \
        -CA /etc/orange-pi-certs/ca-cert.pem \
        -CAkey /etc/orange-pi-certs/ca-key.pem \
        -out /etc/orange-pi-certs/server-cert.pem \
        -CAcreateserial
    
    # Set proper permissions
    chmod 600 /etc/orange-pi-certs/*-key.pem
    chmod 644 /etc/orange-pi-certs/*-cert.pem
    
    log "Security certificates created"
}

main() {
    log "Starting security hardening process..."
    
    if [[ $EUID -ne 0 ]]; then
        echo "This script must be run as root"
        exit 1
    fi
    
    # Update system first
    apt-get update
    apt-get install -y openssl curl fail2ban ufw rkhunter chkrootkit
    
    # Apply security measures
    configure_ssh
    configure_fail2ban
    configure_firewall
    harden_kernel
    secure_services
    configure_logging
    setup_intrusion_detection
    create_security_certificates
    
    log "Security hardening completed!"
    log "Please reboot the system to ensure all changes take effect."
    log "Remember to:"
    log "1. Set up SSH key authentication and disable password auth"
    log "2. Change default passwords"
    log "3. Regularly update the system"
    log "4. Monitor logs in /var/log/"
}

# Run main function if script is executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
