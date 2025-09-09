#!/bin/bash

set -e

# Script to setup restricted SSH access for VPN/Hotspot management
# This creates a restricted user that can only access the management interface

log() {
    echo "[SSH Setup] $1"
}

setup_restricted_user() {
    local username="${1:-vpnmanager}"
    local password="${2:-vpnmanager123}"
    
    log "Setting up restricted user: $username"
    
    # Create user if it doesn't exist
    if ! id "$username" &>/dev/null; then
        useradd -m -s /usr/local/bin/vpn-restricted-shell "$username"
        echo "$username:$password" | chpasswd
        log "Created user: $username"
    else
        # Update shell for existing user
        usermod -s /usr/local/bin/vpn-restricted-shell "$username"
        log "Updated shell for existing user: $username"
    fi
    
    # Create user's home directory structure
    mkdir -p "/home/$username"
    chown "$username:$username" "/home/$username"
    
    # Set up sudo permissions for specific commands only
    cat > "/etc/sudoers.d/vpn-$username" << EOF
# VPN/Hotspot management permissions for $username
$username ALL=(root) NOPASSWD: /bin/systemctl start orangepi-hotspot
$username ALL=(root) NOPASSWD: /bin/systemctl stop orangepi-hotspot
$username ALL=(root) NOPASSWD: /bin/systemctl restart orangepi-hotspot
$username ALL=(root) NOPASSWD: /bin/systemctl status orangepi-hotspot
$username ALL=(root) NOPASSWD: /bin/systemctl is-active orangepi-hotspot
$username ALL=(root) NOPASSWD: /bin/systemctl start wg-quick@wg0
$username ALL=(root) NOPASSWD: /bin/systemctl stop wg-quick@wg0
$username ALL=(root) NOPASSWD: /bin/systemctl restart wg-quick@wg0
$username ALL=(root) NOPASSWD: /bin/systemctl status wg-quick@wg0
$username ALL=(root) NOPASSWD: /bin/systemctl is-active wg-quick@wg0
$username ALL=(root) NOPASSWD: /bin/systemctl restart NetworkManager
$username ALL=(root) NOPASSWD: /usr/local/bin/setup-wireguard.sh
$username ALL=(root) NOPASSWD: /usr/local/bin/hotspot-manager
$username ALL=(root) NOPASSWD: /usr/bin/journalctl
$username ALL=(root) NOPASSWD: /usr/bin/tail /var/log/auth.log
$username ALL=(root) NOPASSWD: /bin/netstat
$username ALL=(root) NOPASSWD: /sbin/ip
$username ALL=(root) NOPASSWD: /usr/bin/qrencode
EOF
    
    chmod 440 "/etc/sudoers.d/vpn-$username"
    log "Configured sudo permissions for $username"
}

create_restricted_shell() {
    log "Creating restricted shell wrapper"
    
    # Copy the VPN shell script to the system location
    cp "/tmp/vpn-shell.sh" "/usr/local/bin/vpn-shell.sh"
    chmod +x "/usr/local/bin/vpn-shell.sh"
    
    # Create the restricted shell wrapper
    cat > "/usr/local/bin/vpn-restricted-shell" << 'EOF'
#!/bin/bash

# Restricted shell wrapper for VPN/Hotspot management
# This prevents users from accessing the regular shell

# Set strict environment
export PATH="/usr/local/bin:/usr/bin:/bin"
export HOME="/home/$USER"

# Prevent common escape methods
unset SHELL
unset ENV
unset BASH_ENV
unset HISTFILE

# Clear potentially dangerous environment variables
unset LD_PRELOAD
unset LD_LIBRARY_PATH
unset PYTHONPATH

# Log the connection
echo "$(date '+%Y-%m-%d %H:%M:%S') - RESTRICTED LOGIN: $USER from $SSH_CLIENT" >> /var/log/vpn-shell.log

# Change to user's home directory
cd "$HOME" 2>/dev/null || cd /

# Disable job control
set +m

# Run the VPN management shell
exec /usr/local/bin/vpn-shell.sh
EOF
    
    chmod +x "/usr/local/bin/vpn-restricted-shell"
    
    # Add to valid shells
    if ! grep -q "/usr/local/bin/vpn-restricted-shell" /etc/shells; then
        echo "/usr/local/bin/vpn-restricted-shell" >> /etc/shells
    fi
    
    log "Created restricted shell wrapper"
}

setup_ssh_restrictions() {
    log "Configuring SSH restrictions"
    
    # Create SSH configuration for restricted users
    cat >> "/etc/ssh/sshd_config" << 'EOF'

# VPN/Hotspot Management Restrictions
Match User vpnmanager
    ForceCommand /usr/local/bin/vpn-restricted-shell
    DisallowTcpForwarding yes
    X11Forwarding no
    PermitTunnel no
    GatewayPorts no
    AllowAgentForwarding no
    PermitOpen none
    MaxAuthTries 3
    MaxSessions 1
    ClientAliveInterval 300
    ClientAliveCountMax 2
EOF
    
    # Create a group for VPN managers
    groupadd -f vpnmanagers
    usermod -a -G vpnmanagers vpnmanager 2>/dev/null || true
    
    # Additional restriction for the group
    cat >> "/etc/ssh/sshd_config" << 'EOF'

# Group-based restrictions for VPN managers
Match Group vpnmanagers
    ForceCommand /usr/local/bin/vpn-restricted-shell
    DisallowTcpForwarding yes
    X11Forwarding no
    PermitTunnel no
    GatewayPorts no
    AllowAgentForwarding no
    PermitOpen none
EOF
    
    log "SSH restrictions configured"
}

create_log_files() {
    log "Setting up log files"
    
    # Create log file with proper permissions
    touch /var/log/vpn-shell.log
    chown root:adm /var/log/vpn-shell.log
    chmod 640 /var/log/vpn-shell.log
    
    # Create logrotate configuration
    cat > "/etc/logrotate.d/vpn-shell" << 'EOF'
/var/log/vpn-shell.log {
    daily
    rotate 30
    compress
    delaycompress
    missingok
    notifempty
    create 640 root adm
}
EOF
    
    log "Log files configured"
}

setup_fail2ban_protection() {
    log "Setting up fail2ban protection for VPN management"
    
    # Create fail2ban jail for VPN shell abuse
    cat > "/etc/fail2ban/jail.d/vpn-shell.conf" << 'EOF'
[vpn-shell]
enabled = true
port = ssh
protocol = tcp
filter = vpn-shell
logpath = /var/log/vpn-shell.log
maxretry = 5
bantime = 3600
findtime = 600
action = iptables[name=vpn-shell, port=ssh, protocol=tcp]
EOF
    
    # Create filter for VPN shell abuse
    cat > "/etc/fail2ban/filter.d/vpn-shell.conf" << 'EOF'
[Definition]
failregex = ^.* - USER:<HOST> - .*invalid.*$
            ^.* - USER:<HOST> - .*failed.*$
            ^.* - USER:<HOST> - .*error.*$
ignoreregex =
EOF
    
    # Restart fail2ban to apply changes
    systemctl restart fail2ban
    
    log "Fail2ban protection configured"
}

create_documentation() {
    log "Creating documentation"
    
    # Create usage documentation
    cat > "/home/vpnmanager/README.txt" << 'EOF'
Orange Pi VPN & Hotspot Management
==================================

Welcome to the restricted SSH management interface!

This account provides access to VPN and WiFi hotspot management
functions without full system access.

Available Functions:
- Start/Stop WiFi Hotspot
- Start/Stop VPN Server  
- Configure WiFi Hotspot settings
- Manage VPN clients
- View system logs
- Monitor network status
- Basic system information

Security Features:
- Restricted shell environment
- Limited sudo permissions
- Command logging
- Session monitoring
- Fail2ban protection

Important Notes:
- All actions are logged
- Sessions timeout after 10 minutes of inactivity
- Maximum 1 concurrent session per user
- Repeated failed attempts will result in IP blocking

For support, contact your system administrator.
EOF
    
    chown vpnmanager:vpnmanager "/home/vpnmanager/README.txt"
    
    log "Documentation created"
}

test_restricted_access() {
    log "Testing restricted access setup"
    
    # Test if user can execute restricted commands
    if su -c "sudo systemctl is-active orangepi-hotspot" vpnmanager >/dev/null 2>&1; then
        log "✓ Service status check works"
    else
        log "✗ Service status check failed"
    fi
    
    # Test if shell restriction works
    if ! su -c "ls /" vpnmanager >/dev/null 2>&1; then
        log "✓ Shell restriction is working"
    else
        log "⚠ Shell restriction may not be fully effective"
    fi
    
    log "Testing complete"
}

cleanup_temp_files() {
    log "Cleaning up temporary files"
    rm -f "/tmp/vpn-shell.sh"
}

main() {
    local username="${1:-vpnmanager}"
    local password="${2:-vpnmanager123}"
    
    log "Setting up restricted SSH access for VPN/Hotspot management"
    
    if [[ $EUID -ne 0 ]]; then
        echo "This script must be run as root"
        exit 1
    fi
    
    # Copy the VPN shell script to temp location for processing
    if [[ -f "vpn-shell.sh" ]]; then
        cp "vpn-shell.sh" "/tmp/vpn-shell.sh"
    else
        echo "Error: vpn-shell.sh not found in current directory"
        exit 1
    fi
    
    # Execute setup steps
    setup_restricted_user "$username" "$password"
    create_restricted_shell
    setup_ssh_restrictions
    create_log_files
    setup_fail2ban_protection
    create_documentation
    test_restricted_access
    cleanup_temp_files
    
    # Restart SSH to apply configurations
    log "Restarting SSH service"
    systemctl restart sshd
    
    log "Setup complete!"
    echo
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║              Restricted SSH Access Configured               ║"
    echo "╚══════════════════════════════════════════════════════════════╝"
    echo
    echo "Username: $username"
    echo "Password: $password"
    echo
    echo "SSH Connection: ssh $username@$(hostname -I | awk '{print $1}')"
    echo
    echo "Security Features:"
    echo "- Restricted shell environment"  
    echo "- Limited command access"
    echo "- Activity logging in /var/log/vpn-shell.log"
    echo "- Fail2ban protection enabled"
    echo "- Session timeout: 10 minutes"
    echo
    echo "⚠️  IMPORTANT: Change the default password!"
    echo "⚠️  Monitor logs regularly for security"
}

# Run main function if script is executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
