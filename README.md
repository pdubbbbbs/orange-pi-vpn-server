# Orange Pi Zero VPN & Hotspot Server

A comprehensive, hardened VPN server and WiFi hotspot solution for Orange Pi Zero with both GUI and restricted SSH management interfaces.

## Features

### Core Functionality
- **WireGuard VPN Server** - Modern, fast, and secure VPN with easy client management
- **WiFi Hotspot** - Turn your Orange Pi into a WiFi access point
- **Desktop GUI** - User-friendly control panel with system tray integration
- **Restricted SSH Access** - Secure remote management without full system access
- **Security Hardening** - Comprehensive security measures and monitoring

### Security Features
- Hardened SSH configuration with restricted shell
- Fail2ban intrusion prevention
- UFW firewall with custom rules
- Certificate-based authentication
- Activity logging and monitoring
- Automated security scanning

### Management Interfaces
- **Local GUI** - Full-featured desktop application
- **SSH Console** - Menu-driven restricted shell interface
- **Command Line** - Direct script access for advanced users

## Quick Start

### Building the OS Image

1. **Prepare the build environment:**
   ```bash
   git clone <your-repo>
   cd orange-pi-vpn-project
   ```

2. **Run the build script:**
   ```bash
   sudo ./build-orange-pi-vpn.sh
   ```

3. **Flash to microSD card:**
   ```bash
   sudo dd if=build/orange-pi-vpn.img of=/dev/sdX bs=4M status=progress
   ```

### First Boot Setup

1. Insert the microSD card into your Orange Pi Zero
2. Connect via HDMI and keyboard, or SSH
3. Login with default credentials:
   - **Local User**: `vpnuser` / `vpnuser`
   - **SSH Manager**: `vpnmanager` / `SecureVPN2024!`

4. **Change default passwords immediately:**
   ```bash
   passwd  # For local user
   # SSH users can change password through the menu interface
   ```

## Usage Guide

### Local GUI Management

Launch the VPN & Hotspot Control application from the desktop:
- Monitor service status
- Start/stop services
- Configure hotspot settings
- Manage VPN clients
- View logs and system information

### Remote SSH Management

Connect via SSH to the restricted management interface:

```bash
ssh vpnmanager@<orange-pi-ip>
```

The SSH interface provides:
- Service control (start/stop/restart)
- Configuration management
- Client management
- System monitoring
- Log viewing

### Command Line Management

For advanced users with local or SSH access:

```bash
# Hotspot management
sudo hotspot-manager start|stop|status

# VPN management
sudo systemctl start|stop wg-quick@wg0
sudo setup-wireguard.sh client <name> <ip>

# View service status
sudo systemctl status orangepi-hotspot
sudo systemctl status wg-quick@wg0
```

## VPN Client Setup

### Adding Clients

**Via GUI:**
1. Open VPN & Hotspot Control
2. Go to "VPN Server" tab
3. Click "Add Client"
4. Enter client name and IP address

**Via SSH:**
1. SSH to `vpnmanager@<ip>`
2. Select "Manage VPN Clients"
3. Choose "Add New Client"
4. Follow prompts

**Via Command Line:**
```bash
sudo setup-wireguard.sh client "client-name" "10.0.0.2"
```

### Client Configuration

Client configuration files are stored in `/etc/wireguard/clients/`:
- `clientname.conf` - Configuration file
- `clientname_qr.png` - QR code for mobile devices

**Import on mobile devices:**
1. Install WireGuard app
2. Scan QR code or import configuration file
3. Activate the VPN connection

## Network Configuration

### Default Settings

- **Hotspot Network**: `192.168.4.0/24`
- **Hotspot IP**: `192.168.4.1`
- **VPN Network**: `10.0.0.0/24`
- **VPN Server**: `10.0.0.1`
- **WireGuard Port**: `51820/udp`

### WiFi Hotspot

- **Default SSID**: `OrangePi-VPN`
- **Default Password**: `OrangePiVPN2024`
- **Channel**: `7`
- **Security**: WPA2-PSK

## Security Considerations

### Default Passwords
⚠️ **CRITICAL**: Change all default passwords immediately after first boot:
- Local user: `vpnuser`
- SSH manager: `vpnmanager`
- WiFi hotspot: `OrangePiVPN2024`

### SSH Security
- Restricted shell prevents system access
- Failed login attempts trigger IP blocking
- Session timeouts after 10 minutes inactivity
- All actions are logged

### Firewall Rules
- Only necessary ports are open
- VPN traffic is properly NAT'd
- Hotspot clients are isolated
- SSH access is rate-limited

### Regular Maintenance
- Monitor logs in `/var/log/`
- Update system packages regularly
- Review security scan reports
- Rotate certificates annually

## Troubleshooting

### Common Issues

**Services won't start:**
```bash
# Check service status
sudo systemctl status orangepi-hotspot
sudo systemctl status wg-quick@wg0

# Check logs
sudo journalctl -u orangepi-hotspot -f
sudo journalctl -u wg-quick@wg0 -f
```

**WiFi hotspot not visible:**
- Verify wlan0 interface is available
- Check channel conflicts with nearby networks
- Ensure hostapd configuration is correct

**VPN clients can't connect:**
- Verify server public key matches client config
- Check firewall allows port 51820/udp
- Ensure server endpoint IP is correct

**SSH access denied:**
- Check if IP is blocked by fail2ban: `sudo fail2ban-client status`
- Verify user exists: `id vpnmanager`
- Check SSH service: `sudo systemctl status ssh`

### Log Locations

- **VPN Server**: `sudo journalctl -u wg-quick@wg0`
- **WiFi Hotspot**: `sudo journalctl -u orangepi-hotspot`
- **SSH Management**: `/var/log/vpn-shell.log`
- **Authentication**: `/var/log/auth.log`
- **Security Scans**: `/var/log/security-check.log`

### Recovery

**Reset to defaults:**
```bash
# Stop services
sudo systemctl stop orangepi-hotspot wg-quick@wg0

# Reconfigure hotspot
sudo setup-hotspot.sh setup

# Regenerate VPN keys
sudo setup-wireguard.sh setup

# Restart services
sudo systemctl start orangepi-hotspot wg-quick@wg0
```

## Advanced Configuration

### Custom Network Ranges

Edit configuration files:
- Hotspot: `/etc/hostapd/hostapd.conf`
- VPN: `/etc/wireguard/wg0.conf`
- DHCP: `/etc/dnsmasq.conf`

### Additional Security

- Set up certificate-based SSH authentication
- Configure custom fail2ban rules
- Implement additional monitoring
- Set up automated backups

### Performance Tuning

- Adjust WiFi channel based on environment
- Configure QoS for VPN traffic
- Optimize kernel parameters
- Monitor CPU temperature

## File Structure

```
orange-pi-vpn-project/
├── build-orange-pi-vpn.sh     # Main build script
├── scripts/
│   ├── setup-wireguard.sh     # WireGuard VPN setup
│   ├── setup-hotspot.sh       # WiFi hotspot setup
│   ├── security-hardening.sh  # Security configuration
│   ├── vpn-shell.sh           # Restricted SSH interface
│   └── setup-restricted-ssh.sh # SSH restriction setup
├── gui/
│   ├── vpn-hotspot-control.py # GUI application
│   └── vpn-hotspot-control.desktop # Desktop entry
├── configs/                   # Configuration templates
└── build/                     # Build output directory
```

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test thoroughly
5. Submit a pull request

## License

This project is licensed under the MIT License - see LICENSE file for details.

## Support

- Check the troubleshooting section
- Review log files for errors
- Join the community discussions
- Report issues on GitHub

---

**⚠️ Security Notice**: This creates a network service that could be exposed to the internet. Always:
- Change default passwords
- Keep system updated
- Monitor logs regularly
- Follow security best practices
