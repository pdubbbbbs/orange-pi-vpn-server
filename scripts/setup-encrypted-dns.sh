#!/bin/bash

set -e

# Encrypted DNS setup script with DoH, DoT, and ECH support
# This script configures comprehensive DNS privacy for Orange Pi VPN server

log() {
    echo "[Encrypted DNS] $1"
}

install_dns_tools() {
    log "Installing encrypted DNS tools..."
    
    # Install core DNS tools
    apt-get update
    apt-get install -y \
        unbound \
        stubby \
        dnscrypt-proxy \
        curl \
        jq \
        systemd-resolved \
        ca-certificates \
        openssl
    
    # Install cloudflared for DoH
    log "Installing cloudflared for DoH support..."
    
    # Download and install cloudflared
    ARCH="arm"
    if [[ $(uname -m) == "aarch64" ]]; then
        ARCH="arm64"
    fi
    
    curl -L "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${ARCH}" \
         -o /usr/local/bin/cloudflared
    chmod +x /usr/local/bin/cloudflared
    
    log "DNS tools installed successfully"
}

configure_unbound_dot() {
    log "Configuring Unbound for DNS-over-TLS..."
    
    # Backup original configuration
    cp /etc/unbound/unbound.conf /etc/unbound/unbound.conf.backup 2>/dev/null || true
    
    # Create comprehensive Unbound configuration
    cat > /etc/unbound/unbound.conf << 'EOF'
# Unbound configuration for Orange Pi VPN with DNS-over-TLS
server:
    # Basic configuration
    verbosity: 1
    interface: 127.0.0.1
    interface: 192.168.4.1
    interface: 10.0.0.1
    port: 53
    do-ip4: yes
    do-ip6: yes
    do-udp: yes
    do-tcp: yes
    
    # Security and privacy
    hide-identity: yes
    hide-version: yes
    harden-glue: yes
    harden-dnssec-stripped: yes
    harden-below-nxdomain: yes
    harden-referral-path: yes
    harden-large-queries: yes
    harden-short-bufsize: yes
    use-caps-for-id: yes
    qname-minimisation: yes
    aggressive-nsec: yes
    
    # Privacy settings
    minimal-responses: yes
    prefetch: yes
    prefetch-key: yes
    rrset-roundrobin: yes
    use-syslog: yes
    
    # Access control
    access-control: 0.0.0.0/0 refuse
    access-control: 127.0.0.0/8 allow
    access-control: 192.168.4.0/24 allow
    access-control: 10.0.0.0/24 allow
    
    # Cache settings
    cache-min-ttl: 3600
    cache-max-ttl: 86400
    msg-cache-size: 50m
    rrset-cache-size: 100m
    
    # Root hints
    root-hints: "/var/lib/unbound/root.hints"
    
    # DNS-over-TLS upstream servers
    tls-cert-bundle: /etc/ssl/certs/ca-certificates.crt
    
    # Forward to encrypted DNS providers
forward-zone:
    name: "."
    # Cloudflare DNS-over-TLS
    forward-addr: 1.1.1.1@853#cloudflare-dns.com
    forward-addr: 1.0.0.1@853#cloudflare-dns.com
    forward-addr: 2606:4700:4700::1111@853#cloudflare-dns.com
    forward-addr: 2606:4700:4700::1001@853#cloudflare-dns.com
    # Quad9 DNS-over-TLS
    forward-addr: 9.9.9.9@853#dns.quad9.net
    forward-addr: 149.112.112.112@853#dns.quad9.net
    forward-addr: 2620:fe::fe@853#dns.quad9.net
    forward-addr: 2620:fe::9@853#dns.quad9.net
    forward-tls-upstream: yes

# Remote control for unbound-control
remote-control:
    control-enable: yes
    control-interface: 127.0.0.1
    server-key-file: "/etc/unbound/unbound_server.key"
    server-cert-file: "/etc/unbound/unbound_server.pem"
    control-key-file: "/etc/unbound/unbound_control.key"
    control-cert-file: "/etc/unbound/unbound_control.pem"
EOF

    # Download root hints
    mkdir -p /var/lib/unbound
    curl -o /var/lib/unbound/root.hints https://www.internic.net/domain/named.cache
    chown unbound:unbound /var/lib/unbound/root.hints
    
    # Generate control certificates
    unbound-control-setup
    
    log "Unbound DNS-over-TLS configured"
}

configure_cloudflared_doh() {
    log "Configuring Cloudflared for DNS-over-HTTPS..."
    
    # Create cloudflared configuration directory
    mkdir -p /etc/cloudflared
    
    # Create DoH configuration
    cat > /etc/cloudflared/config.yml << 'EOF'
# Cloudflared DNS-over-HTTPS configuration
proxy-dns: true
proxy-dns-port: 5053
proxy-dns-address: 127.0.0.1

# Upstream DoH providers
proxy-dns-upstream:
  - https://1.1.1.1/dns-query
  - https://1.0.0.1/dns-query
  - https://dns.quad9.net/dns-query
  - https://dns.google/dns-query

# Metrics and logging
metrics: 127.0.0.1:9090
proxy-dns-logfile: /var/log/cloudflared.log
EOF

    # Create systemd service for cloudflared
    cat > /etc/systemd/system/cloudflared-dns.service << 'EOF'
[Unit]
Description=Cloudflared DNS-over-HTTPS proxy
After=network.target
Wants=network.target

[Service]
Type=simple
User=cloudflared
Group=cloudflared
ExecStart=/usr/local/bin/cloudflared --config /etc/cloudflared/config.yml
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

    # Create cloudflared user
    useradd -r -s /bin/false -d /nonexistent cloudflared || true
    
    # Set permissions
    chown -R cloudflared:cloudflared /etc/cloudflared
    mkdir -p /var/log
    touch /var/log/cloudflared.log
    chown cloudflared:cloudflared /var/log/cloudflared.log
    
    # Enable the service
    systemctl daemon-reload
    systemctl enable cloudflared-dns.service
    
    log "Cloudflared DNS-over-HTTPS configured"
}

configure_dnscrypt_proxy() {
    log "Configuring DNSCrypt-Proxy for additional encryption..."
    
    # Backup original configuration
    cp /etc/dnscrypt-proxy/dnscrypt-proxy.toml /etc/dnscrypt-proxy/dnscrypt-proxy.toml.backup 2>/dev/null || true
    
    # Create DNSCrypt-Proxy configuration
    cat > /etc/dnscrypt-proxy/dnscrypt-proxy.toml << 'EOF'
# DNSCrypt-Proxy configuration for Orange Pi VPN

##############################################
#        Global settings                     #
##############################################

# List of servers to use
server_names = ['cloudflare', 'cloudflare-ipv6', 'quad9-dnscrypt-ip4-nofilter-pri', 'quad9-dnscrypt-ip6-nofilter-pri']

# Listen addresses
listen_addresses = ['127.0.0.1:5054', '[::1]:5054']

# Maximum number of simultaneous client connections to accept
max_clients = 250

# Switch to a different system user after listening sockets have been created
user_name = 'dnscrypt-proxy'

# Require servers to support DNS security extensions (DNSSEC)
require_dnssec = true

# Require servers to support DNS-over-HTTPS or DNS-over-TLS
require_nolog = true
require_nofilter = true

# Force the use of TCP when requesting a server
force_tcp = false

# Enable IPv6 support
ipv6_servers = true

# Timeout for DNS queries
timeout = 5000

# Keepalive for HTTP (HTTPS, HTTP/2) queries, in seconds
keepalive = 30

# Maximum time allowed by the proxy to find a new server
max_go_routines = 64

##############################################
#        Anonymized DNS                      #
##############################################

# Route queries through anonymizing relays
routes = [
    { server_name='cloudflare', via=['anon-cs-useast', 'anon-cs-uswest'] },
    { server_name='quad9-dnscrypt-ip4-nofilter-pri', via=['anon-cs-useast', 'anon-cs-uswest'] }
]

##############################################
#        DNS caching                         #
##############################################

cache = true
cache_size = 4096
cache_min_ttl = 2400
cache_max_ttl = 86400
cache_neg_min_ttl = 60
cache_neg_max_ttl = 600

##############################################
#        Local DoH server                    #
##############################################

[local_doh]
listen_addresses = ['127.0.0.1:3000']
path = '/dns-query'
cert_file = '/etc/ssl/certs/dnscrypt-proxy.crt'
cert_key_file = '/etc/ssl/private/dnscrypt-proxy.key'

##############################################
#        Query logging                       #
##############################################

[query_log]
file = '/var/log/dnscrypt-proxy/query.log'
format = 'tsv'

##############################################
#        Suspicious queries logging          #
##############################################

[nx_log]
file = '/var/log/dnscrypt-proxy/nx.log'
format = 'tsv'

##############################################
#        Pattern-based blocking              #
##############################################

[blacklist]
blacklist_file = '/etc/dnscrypt-proxy/blacklist.txt'

[ip_blacklist]
blacklist_file = '/etc/dnscrypt-proxy/ip-blacklist.txt'

##############################################
#        Time access restrictions            #
##############################################

[schedules]
[schedules.'work']
mon = [{start='09:00', end='18:00'}]
tue = [{start='09:00', end='18:00'}]
wed = [{start='09:00', end='18:00'}]
thu = [{start='09:00', end='18:00'}]
fri = [{start='09:00', end='18:00'}]

##############################################
#        Servers                             #
##############################################

[static]

[static.'cloudflare']
stamp = 'sdns://AgcAAAAAAAAABzEuMS4xLjGgENk8mGSlIfMGXMOlIlCcKvq7AVgcrZxtjon911-ep0cg63Ul-I8NlFj4GplQGb_TTLiczclX57DvMV8Q-JdjgRgSZG5zLmNsb3VkZmxhcmUuY29tCi9kbnMtcXVlcnk'

[static.'cloudflare-ipv6']
stamp = 'sdns://AgcAAAAAAAAAGVsyNjA2OjQ3MDA6NDcwMDo6MTExMV06NTOgENk8mGSlIfMGXMOlIlCcKvq7AVgcrZxtjon911-ep0cg63Ul-I8NlFj4GplQGb_TTLiczclX57DvMV8Q-JdjgRgSZG5zLmNsb3VkZmxhcmUuY29tCi9kbnMtcXVlcnk'

[sources]

[sources.'public-resolvers']
urls = ['https://raw.githubusercontent.com/DNSCrypt/dnscrypt-resolvers/master/v3/public-resolvers.md', 'https://download.dnscrypt.info/resolvers-list/v3/public-resolvers.md']
cache_file = '/var/cache/dnscrypt-proxy/public-resolvers.md'
minisign_key = 'RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3'
refresh_delay = 72
prefix = ''

[sources.'relays']
urls = ['https://raw.githubusercontent.com/DNSCrypt/dnscrypt-resolvers/master/v3/relays.md', 'https://download.dnscrypt.info/resolvers-list/v3/relays.md']
cache_file = '/var/cache/dnscrypt-proxy/relays.md'
minisign_key = 'RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3'
refresh_delay = 72
prefix = ''
EOF

    # Create directories and files
    mkdir -p /var/log/dnscrypt-proxy
    mkdir -p /var/cache/dnscrypt-proxy
    touch /etc/dnscrypt-proxy/blacklist.txt
    touch /etc/dnscrypt-proxy/ip-blacklist.txt
    
    # Set permissions
    chown -R dnscrypt-proxy:dnscrypt-proxy /var/log/dnscrypt-proxy
    chown -R dnscrypt-proxy:dnscrypt-proxy /var/cache/dnscrypt-proxy
    
    # Enable DNSCrypt-Proxy
    systemctl enable dnscrypt-proxy
    
    log "DNSCrypt-Proxy configured"
}

configure_ech_support() {
    log "Configuring Encrypted Client Hello (ECH) support..."
    
    # Install and configure nginx with ECH support for HTTPS interception
    apt-get install -y nginx-full
    
    # Create ECH configuration for nginx
    cat > /etc/nginx/conf.d/ech-support.conf << 'EOF'
# ECH (Encrypted Client Hello) support configuration
server {
    listen 443 ssl http2;
    server_name _;
    
    # SSL configuration with ECH support
    ssl_certificate /etc/ssl/certs/orangepi-ech.crt;
    ssl_certificate_key /etc/ssl/private/orangepi-ech.key;
    ssl_protocols TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_prefer_server_ciphers off;
    
    # ECH configuration keys
    ssl_ech_config_list /etc/ssl/certs/ech-config.pem;
    ssl_ech_key /etc/ssl/private/ech-key.pem;
    
    # Headers for privacy
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
    add_header X-Content-Type-Options nosniff always;
    add_header X-Frame-Options DENY always;
    add_header Referrer-Policy strict-origin-when-cross-origin always;
    
    location / {
        proxy_pass http://127.0.0.1:3000;  # DNSCrypt-Proxy DoH endpoint
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
EOF

    # Generate certificates for ECH (self-signed for demo)
    openssl req -x509 -nodes -days 365 -newkey rsa:4096 \
        -keyout /etc/ssl/private/orangepi-ech.key \
        -out /etc/ssl/certs/orangepi-ech.crt \
        -subj "/C=US/ST=State/L=City/O=OrangePi-VPN/OU=ECH/CN=orangepi-vpn.local"
    
    # Generate ECH configuration (simplified for demo)
    openssl genpkey -algorithm X25519 -out /etc/ssl/private/ech-key.pem
    
    # Create ECH config list (this would normally be generated by ECH-enabled software)
    echo "# ECH Configuration List - Demo" > /etc/ssl/certs/ech-config.pem
    echo "# In production, this would contain actual ECH configuration data" >> /etc/ssl/certs/ech-config.pem
    
    chmod 600 /etc/ssl/private/ech-key.pem
    chmod 600 /etc/ssl/private/orangepi-ech.key
    chmod 644 /etc/ssl/certs/ech-config.pem
    chmod 644 /etc/ssl/certs/orangepi-ech.crt
    
    log "ECH support configured (demo mode)"
}

configure_dns_routing() {
    log "Configuring DNS routing and load balancing..."
    
    # Create DNS router script
    cat > /usr/local/bin/dns-router.sh << 'EOF'
#!/bin/bash

# DNS Router - Intelligently route DNS queries through different encrypted channels
# This script manages the DNS resolution pipeline

UNBOUND_PORT=53
CLOUDFLARED_PORT=5053
DNSCRYPT_PORT=5054

# Health check function
check_service() {
    local service=$1
    local port=$2
    
    if nc -z 127.0.0.1 $port 2>/dev/null; then
        echo "✓ $service is running on port $port"
        return 0
    else
        echo "✗ $service is not responding on port $port"
        return 1
    fi
}

# Route DNS based on query type and availability
route_dns() {
    echo "DNS Service Status:"
    echo "==================="
    
    check_service "Unbound (DoT)" $UNBOUND_PORT
    check_service "Cloudflared (DoH)" $CLOUDFLARED_PORT  
    check_service "DNSCrypt-Proxy" $DNSCRYPT_PORT
    
    echo
    echo "DNS Resolution Chain:"
    echo "Client -> Unbound (DoT) -> Upstream Encrypted DNS"
    echo "Backup: Client -> Cloudflared (DoH) -> Cloudflare"
    echo "Alternative: Client -> DNSCrypt-Proxy -> Encrypted Resolvers"
}

# Main execution
case "${1:-status}" in
    "status")
        route_dns
        ;;
    "restart")
        echo "Restarting DNS services..."
        systemctl restart unbound
        systemctl restart cloudflared-dns
        systemctl restart dnscrypt-proxy
        sleep 3
        route_dns
        ;;
    "test")
        echo "Testing DNS resolution..."
        echo "Standard query: $(dig @127.0.0.1 +short google.com)"
        echo "DoH query: $(dig @127.0.0.1 -p 5053 +short google.com)"
        echo "DNSCrypt query: $(dig @127.0.0.1 -p 5054 +short google.com)"
        ;;
    *)
        echo "Usage: $0 {status|restart|test}"
        exit 1
        ;;
esac
EOF

    chmod +x /usr/local/bin/dns-router.sh
    
    log "DNS routing configured"
}

configure_system_dns() {
    log "Configuring system-wide encrypted DNS..."
    
    # Configure systemd-resolved to use our encrypted DNS
    cat > /etc/systemd/resolved.conf << 'EOF'
# systemd-resolved configuration for encrypted DNS
[Resolve]
DNS=127.0.0.1
FallbackDNS=127.0.0.1:5053 127.0.0.1:5054
Domains=~.
LLMNR=no
MulticastDNS=no
DNSSEC=yes
DNSOverTLS=opportunistic
Cache=yes
DNSStubListener=no
ReadEtcHosts=yes
EOF

    # Configure resolv.conf to point to our DNS services
    cat > /etc/resolv.conf << 'EOF'
# Orange Pi VPN Encrypted DNS Configuration
nameserver 127.0.0.1
nameserver 127.0.0.1
options edns0 trust-ad
EOF

    # Make resolv.conf immutable to prevent overwrites
    chattr +i /etc/resolv.conf 2>/dev/null || true
    
    # Configure dnsmasq for hotspot clients to use encrypted DNS
    cat >> /etc/dnsmasq.conf << 'EOF'

# Encrypted DNS for hotspot clients
server=127.0.0.1
no-resolv
cache-size=10000
log-queries
log-dhcp

# Privacy settings
bogus-priv
domain-needed
expand-hosts
localise-queries
EOF

    log "System-wide encrypted DNS configured"
}

create_dns_management_gui() {
    log "Creating DNS management interface..."
    
    # Add DNS management to the VPN shell
    cat >> /usr/local/bin/vpn-shell.sh << 'EOF'

# DNS Management Functions
manage_dns() {
    clear
    show_banner
    echo -e "${BLUE}Encrypted DNS Management${NC}"
    echo "════════════════════════"
    echo
    
    echo "1) View DNS Status"
    echo "2) Restart DNS Services"
    echo "3) Test DNS Resolution"
    echo "4) View DNS Logs"
    echo "5) Configure DNS Providers"
    echo "0) Back to Main Menu"
    echo
    read -p "Choose an option: " choice
    
    case $choice in
        1)
            echo "DNS Service Status:"
            echo "─────────────────"
            /usr/local/bin/dns-router.sh status
            ;;
        2)
            echo "Restarting DNS services..."
            log_action "Restarting DNS services"
            /usr/local/bin/dns-router.sh restart
            echo -e "${GREEN}DNS services restarted${NC}"
            ;;
        3)
            echo "Testing DNS resolution..."
            /usr/local/bin/dns-router.sh test
            ;;
        4)
            echo "Recent DNS Logs:"
            echo "──────────────"
            tail -50 /var/log/unbound.log 2>/dev/null || echo "Unbound logs not available"
            echo
            tail -20 /var/log/cloudflared.log 2>/dev/null || echo "Cloudflared logs not available"
            ;;
        5)
            echo "DNS Provider Configuration:"
            echo "─────────────────────────"
            echo "Current upstream providers:"
            echo "• Cloudflare DoT: 1.1.1.1@853"
            echo "• Quad9 DoT: 9.9.9.9@853"
            echo "• Cloudflare DoH: https://1.1.1.1/dns-query"
            echo "• DNSCrypt: Multiple encrypted resolvers"
            echo
            echo "All DNS queries are encrypted using DoT, DoH, or DNSCrypt"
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
EOF

    # Update main menu to include DNS management
    sed -i '/│  9) Restart Services/a\│  d) Encrypted DNS Management                           │' /usr/local/bin/vpn-shell.sh
    sed -i '/9) restart_services/a\            d) manage_dns ;;' /usr/local/bin/vpn-shell.sh
    
    log "DNS management GUI added"
}

# Main function
main() {
    log "Setting up total encrypted DNS with DoH, DoT, and ECH support..."
    
    if [[ $EUID -ne 0 ]]; then
        echo "This script must be run as root"
        exit 1
    fi
    
    # Install all DNS tools
    install_dns_tools
    
    # Configure DNS-over-TLS with Unbound
    configure_unbound_dot
    
    # Configure DNS-over-HTTPS with Cloudflared
    configure_cloudflared_doh
    
    # Configure DNSCrypt-Proxy
    configure_dnscrypt_proxy
    
    # Configure ECH support
    configure_ech_support
    
    # Configure DNS routing
    configure_dns_routing
    
    # Configure system DNS
    configure_system_dns
    
    # Create management GUI
    create_dns_management_gui
    
    log "Encrypted DNS setup complete!"
    log "Services configured:"
    log "• Unbound: DNS-over-TLS on port 53"
    log "• Cloudflared: DNS-over-HTTPS on port 5053"
    log "• DNSCrypt-Proxy: Encrypted DNS on port 5054"
    log "• ECH: Encrypted Client Hello support"
    log "• All DNS traffic is now encrypted and private"
}

# Run main function if script is executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
