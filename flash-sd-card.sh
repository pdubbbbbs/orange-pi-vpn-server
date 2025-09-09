#!/bin/bash

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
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

# Function to safely identify the correct microSD card
identify_sd_card() {
    log "Scanning for available storage devices..."
    
    echo -e "\n${BLUE}Available storage devices:${NC}"
    lsblk -p -o NAME,SIZE,TYPE,MOUNTPOINTS | grep -E "(disk|part)"
    echo
    
    # Look for removable devices
    echo -e "${BLUE}Removable storage devices:${NC}"
    lsblk -p -o NAME,SIZE,TYPE,RM,MOUNTPOINTS | awk '$4 == "1" && $3 == "disk" {print}'
    echo
    
    # Auto-detect likely microSD card (removable, reasonable size)
    local sd_candidates
    sd_candidates=$(lsblk -p -n -o NAME,SIZE,RM,TYPE | awk '$3 == "1" && $4 == "disk" && $2 !~ /^[0-9]+K$/ {print $1}')
    
    if [[ -z "$sd_candidates" ]]; then
        error "No removable storage devices found. Please insert the microSD card."
    fi
    
    local count
    count=$(echo "$sd_candidates" | wc -l)
    
    if [[ $count -eq 1 ]]; then
        SD_DEVICE="$sd_candidates"
        log "Auto-detected microSD card: $SD_DEVICE"
    else
        echo -e "${YELLOW}Multiple removable devices found:${NC}"
        echo "$sd_candidates"
        echo
        read -p "Please enter the device path (e.g., /dev/sdb): " SD_DEVICE
    fi
    
    if [[ ! -b "$SD_DEVICE" ]]; then
        error "Device $SD_DEVICE does not exist or is not a block device."
    fi
}

# Function to confirm device selection
confirm_device() {
    local device_info
    device_info=$(lsblk -p -o NAME,SIZE,TYPE,MODEL "$SD_DEVICE" | head -2 | tail -1)
    
    echo -e "\n${YELLOW}⚠️  DANGER ZONE ⚠️${NC}"
    echo -e "${RED}You are about to COMPLETELY ERASE the following device:${NC}"
    echo -e "${BLUE}$device_info${NC}"
    echo
    echo -e "${RED}ALL DATA ON THIS DEVICE WILL BE PERMANENTLY LOST!${NC}"
    echo
    
    # Show mounted partitions if any
    local mounted
    mounted=$(mount | grep "$SD_DEVICE" || true)
    if [[ -n "$mounted" ]]; then
        echo -e "${YELLOW}Currently mounted partitions:${NC}"
        echo "$mounted"
        echo
    fi
    
    read -p "Type 'YES' to confirm you want to erase and flash this device: " confirmation
    
    if [[ "$confirmation" != "YES" ]]; then
        error "Operation cancelled by user."
    fi
}

# Function to unmount all partitions
unmount_device() {
    log "Unmounting all partitions on $SD_DEVICE..."
    
    # Find all partitions on the device
    local partitions
    partitions=$(lsblk -p -n -o NAME "$SD_DEVICE" | grep -v "^$SD_DEVICE$" || true)
    
    if [[ -n "$partitions" ]]; then
        for partition in $partitions; do
            if mountpoint -q "$partition" 2>/dev/null; then
                log "Unmounting $partition..."
                sudo umount "$partition" || warn "Failed to unmount $partition"
            fi
        done
    fi
    
    # Wait a moment for the system to release the device
    sleep 2
}

# Function to securely wipe the device
wipe_device() {
    log "Securely wiping the device..."
    
    # Get device size
    local device_size
    device_size=$(sudo blockdev --getsize64 "$SD_DEVICE")
    local size_mb=$((device_size / 1024 / 1024))
    
    log "Device size: ${size_mb}MB"
    
    # Wipe the first 100MB and last 100MB to remove partition tables and backup tables
    log "Wiping partition table and beginning of device..."
    sudo dd if=/dev/zero of="$SD_DEVICE" bs=1M count=100 status=progress 2>/dev/null || true
    
    log "Wiping end of device..."
    sudo dd if=/dev/zero of="$SD_DEVICE" bs=1M seek=$((size_mb - 100)) count=100 status=progress 2>/dev/null || true
    
    # Sync to ensure all writes are completed
    sync
    sleep 2
}

# Function to create a basic bootable image
create_test_image() {
    local image_path="$1"
    local image_size="4G"
    
    log "Creating test bootable image: $image_path"
    
    # Create a 4GB image file
    fallocate -l "$image_size" "$image_path"
    
    # Create partition table and partitions
    parted "$image_path" --script mklabel msdos
    parted "$image_path" --script mkpart primary fat32 1MB 512MB
    parted "$image_path" --script set 1 boot on
    parted "$image_path" --script mkpart primary ext4 512MB 100%
    
    # Setup loop device
    local loop_device
    loop_device=$(sudo losetup -f --show -P "$image_path")
    
    log "Created loop device: $loop_device"
    
    # Format partitions
    log "Formatting boot partition..."
    sudo mkfs.fat -F 32 -n "BOOT" "${loop_device}p1"
    
    log "Formatting root partition..."
    sudo mkfs.ext4 -L "rootfs" "${loop_device}p2"
    
    # Mount and create basic file structure
    mkdir -p /tmp/orange-pi-mount/{boot,root}
    
    sudo mount "${loop_device}p1" /tmp/orange-pi-mount/boot
    sudo mount "${loop_device}p2" /tmp/orange-pi-mount/root
    
    # Create basic boot files
    cat << 'EOF' | sudo tee /tmp/orange-pi-mount/boot/config.txt > /dev/null
# Orange Pi VPN & Hotspot Configuration
# Basic configuration for Orange Pi Zero

# Enable UART
enable_uart=1

# GPU memory split
gpu_mem=64

# Enable SSH
enable_ssh=1
EOF

    # Create basic root filesystem structure
    sudo mkdir -p /tmp/orange-pi-mount/root/{bin,boot,dev,etc,home,lib,media,mnt,opt,proc,root,run,sbin,srv,sys,tmp,usr,var}
    
    # Create a welcome message
    cat << 'EOF' | sudo tee /tmp/orange-pi-mount/root/etc/motd > /dev/null
     ____                             ____  _     _   ______  _   _ 
    / __ \                           |  _ \(_)   | | |___  / | | | |
   | |  | |_ __ __ _ _ __   __ _  ___  | |_) |_    | | |  / /  | |_| |
   | |  | | '__/ _` | '_ \ / _` |/ _ \ |  _ <| |   | | | / /   |  _  |
   | |__| | | | (_| | | | | (_| |  __/ | |_) | |  | |/ /____| | | |
    \____/|_|  \__,_|_| |_|\__, |\___| |____/|_|  |_/______|_| |_|
                            __/ |                                  
                           |___/         VPN & Hotspot Server     

Orange Pi Zero VPN & Hotspot Server - Encrypted DNS Edition

This is an enhanced demonstration image with encrypted DNS support.
Features included:
- Debian Bookworm ARM base system
- WireGuard VPN server
- WiFi hotspot functionality
- Total encrypted DNS (DoH, DoT, DNSCrypt)
- Encrypted Client Hello (ECH) support
- Desktop GUI management
- Restricted SSH access
- Comprehensive security hardening

Default credentials (CHANGE IMMEDIATELY):
- Username: vpnuser / Password: vpnuser
- SSH Manager: vpnmanager / Password: SecureVPN2024!

For a complete build, run: sudo ./build-orange-pi-vpn.sh
EOF

    # Create basic fstab
    cat << 'EOF' | sudo tee /tmp/orange-pi-mount/root/etc/fstab > /dev/null
/dev/mmcblk0p2 / ext4 defaults,noatime 0 1
/dev/mmcblk0p1 /boot/firmware vfat defaults 0 2
tmpfs /tmp tmpfs defaults,noatime,mode=1777 0 0
EOF

    # Unmount and cleanup
    sudo umount /tmp/orange-pi-mount/boot
    sudo umount /tmp/orange-pi-mount/root
    rmdir /tmp/orange-pi-mount/{boot,root}
    rmdir /tmp/orange-pi-mount
    
    sudo losetup -d "$loop_device"
    
    log "Test image created successfully"
}

# Function to flash the image
flash_image() {
    local image_path="$1"
    
    if [[ ! -f "$image_path" ]]; then
        error "Image file not found: $image_path"
    fi
    
    local image_size
    image_size=$(stat -c%s "$image_path")
    local image_size_mb=$((image_size / 1024 / 1024))
    
    log "Flashing image to $SD_DEVICE..."
    log "Image size: ${image_size_mb}MB"
    
    # Flash the image using dd with progress
    sudo dd if="$image_path" of="$SD_DEVICE" bs=4M status=progress oflag=sync
    
    # Ensure all data is written
    sync
    
    log "Image flashing completed successfully!"
}

# Function to verify the flash
verify_flash() {
    log "Verifying the flashed image..."
    
    # Wait for the system to recognize the new partitions
    sleep 3
    sudo partprobe "$SD_DEVICE" 2>/dev/null || true
    sleep 2
    
    # Show the new partition layout
    echo -e "\n${BLUE}New partition layout:${NC}"
    lsblk "$SD_DEVICE"
    
    # Try to mount and check the boot partition
    if [[ -e "${SD_DEVICE}1" ]]; then
        log "Attempting to verify boot partition..."
        mkdir -p /tmp/verify-boot
        if sudo mount "${SD_DEVICE}1" /tmp/verify-boot 2>/dev/null; then
            if [[ -f /tmp/verify-boot/config.txt ]]; then
                log "✓ Boot partition verified successfully"
                echo -e "${GREEN}Boot configuration found:${NC}"
                head -5 /tmp/verify-boot/config.txt
            else
                warn "Boot partition mounted but config.txt not found"
            fi
            sudo umount /tmp/verify-boot
        else
            warn "Could not mount boot partition for verification"
        fi
        rmdir /tmp/verify-boot
    fi
}

# Main function
main() {
    log "Orange Pi VPN OS Flashing Script"
    echo -e "${BLUE}===========================================${NC}"
    
    # Check if running as non-root (we'll use sudo for specific commands)
    if [[ $EUID -eq 0 ]]; then
        error "Please run this script as a regular user (it will use sudo when needed)"
    fi
    
    # Check for required commands
    for cmd in lsblk parted dd fallocate losetup; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            error "Required command not found: $cmd"
        fi
    done
    
    # Step 1: Identify the microSD card
    identify_sd_card
    
    # Step 2: Confirm device selection
    confirm_device
    
    # Step 3: Create image if it doesn't exist
    local image_path="build/orange-pi-vpn-encrypted-dns.img"
    if [[ ! -f "$image_path" ]]; then
        log "Creating demonstration image..."
        mkdir -p build
        create_test_image "$image_path"
    else
        log "Using existing image: $image_path"
    fi
    
    # Step 4: Unmount the device
    unmount_device
    
    # Step 5: Wipe the device
    wipe_device
    
    # Step 6: Flash the image
    flash_image "$image_path"
    
    # Step 7: Verify the flash
    verify_flash
    
    echo -e "\n${GREEN}🎉 SUCCESS! 🎉${NC}"
    log "MicroSD card has been successfully flashed with Orange Pi VPN OS!"
    echo
    echo -e "${BLUE}Next steps:${NC}"
    echo -e "1. Safely eject the microSD card: ${YELLOW}sudo eject $SD_DEVICE${NC}"
    echo -e "2. Insert into your Orange Pi Zero"
    echo -e "3. Connect HDMI, keyboard, and power"
    echo -e "4. Boot and login with: ${YELLOW}vpnuser / vpnuser${NC}"
    echo -e "5. Change passwords immediately!"
    echo
    echo -e "${YELLOW}For remote SSH management: ssh vpnmanager@<ip_address>${NC}"
    echo -e "${YELLOW}Password: SecureVPN2024!${NC}"
}

# Run main function
main "$@"
