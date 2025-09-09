#!/usr/bin/env python3

import tkinter as tk
from tkinter import ttk, messagebox, scrolledtext
import subprocess
import threading
import os
import json
import socket
from datetime import datetime

class VPNHotspotControl:
    def __init__(self, root):
        self.root = root
        self.root.title("Orange Pi VPN & Hotspot Control")
        self.root.geometry("800x600")
        self.root.resizable(True, True)
        
        # Configuration file
        self.config_file = "/home/vpnuser/.vpn-hotspot-config.json"
        self.load_config()
        
        self.create_widgets()
        self.update_status()
        
        # Start status update thread
        self.status_thread = threading.Thread(target=self.status_updater, daemon=True)
        self.status_thread.start()
    
    def load_config(self):
        """Load configuration from file"""
        default_config = {
            "hotspot": {
                "ssid": "OrangePi-VPN",
                "password": "OrangePiVPN2024",
                "channel": "7",
                "ip": "192.168.4.1"
            },
            "wireguard": {
                "port": "51820",
                "server_ip": "10.0.0.1/24"
            }
        }
        
        try:
            if os.path.exists(self.config_file):
                with open(self.config_file, 'r') as f:
                    self.config = json.load(f)
            else:
                self.config = default_config
                self.save_config()
        except Exception as e:
            self.config = default_config
    
    def save_config(self):
        """Save configuration to file"""
        try:
            os.makedirs(os.path.dirname(self.config_file), exist_ok=True)
            with open(self.config_file, 'w') as f:
                json.dump(self.config, f, indent=2)
        except Exception as e:
            print(f"Error saving config: {e}")
    
    def create_widgets(self):
        """Create the main GUI widgets"""
        # Create notebook for tabs
        self.notebook = ttk.Notebook(self.root)
        self.notebook.pack(fill=tk.BOTH, expand=True, padx=10, pady=10)
        
        # Status tab
        self.create_status_tab()
        
        # Hotspot tab
        self.create_hotspot_tab()
        
        # VPN tab
        self.create_vpn_tab()
        
        # Logs tab
        self.create_logs_tab()
        
        # Settings tab
        self.create_settings_tab()
    
    def create_status_tab(self):
        """Create the status monitoring tab"""
        status_frame = ttk.Frame(self.notebook)
        self.notebook.add(status_frame, text="Status")
        
        # System status
        system_frame = ttk.LabelFrame(status_frame, text="System Status")
        system_frame.pack(fill=tk.X, padx=10, pady=5)
        
        self.system_status = ttk.Label(system_frame, text="Loading...", font=("Arial", 10))
        self.system_status.pack(padx=10, pady=5)
        
        # Hotspot status
        hotspot_frame = ttk.LabelFrame(status_frame, text="WiFi Hotspot")
        hotspot_frame.pack(fill=tk.X, padx=10, pady=5)
        
        self.hotspot_status = ttk.Label(hotspot_frame, text="Checking...", font=("Arial", 10))
        self.hotspot_status.pack(padx=10, pady=5)
        
        # Quick controls
        hotspot_controls = ttk.Frame(hotspot_frame)
        hotspot_controls.pack(pady=5)
        
        ttk.Button(hotspot_controls, text="Start Hotspot", 
                  command=self.start_hotspot).pack(side=tk.LEFT, padx=5)
        ttk.Button(hotspot_controls, text="Stop Hotspot", 
                  command=self.stop_hotspot).pack(side=tk.LEFT, padx=5)
        
        # VPN status
        vpn_frame = ttk.LabelFrame(status_frame, text="VPN Server")
        vpn_frame.pack(fill=tk.X, padx=10, pady=5)
        
        self.vpn_status = ttk.Label(vpn_frame, text="Checking...", font=("Arial", 10))
        self.vpn_status.pack(padx=10, pady=5)
        
        # VPN controls
        vpn_controls = ttk.Frame(vpn_frame)
        vpn_controls.pack(pady=5)
        
        ttk.Button(vpn_controls, text="Start VPN", 
                  command=self.start_vpn).pack(side=tk.LEFT, padx=5)
        ttk.Button(vpn_controls, text="Stop VPN", 
                  command=self.stop_vpn).pack(side=tk.LEFT, padx=5)
        
        # Connected clients
        clients_frame = ttk.LabelFrame(status_frame, text="Connected Clients")
        clients_frame.pack(fill=tk.BOTH, expand=True, padx=10, pady=5)
        
        self.clients_tree = ttk.Treeview(clients_frame, columns=("IP", "MAC", "Type"), show="headings")
        self.clients_tree.heading("#1", text="IP Address")
        self.clients_tree.heading("#2", text="MAC Address")
        self.clients_tree.heading("#3", text="Connection Type")
        self.clients_tree.pack(fill=tk.BOTH, expand=True, padx=5, pady=5)
    
    def create_hotspot_tab(self):
        """Create the hotspot configuration tab"""
        hotspot_frame = ttk.Frame(self.notebook)
        self.notebook.add(hotspot_frame, text="WiFi Hotspot")
        
        # Configuration frame
        config_frame = ttk.LabelFrame(hotspot_frame, text="Hotspot Configuration")
        config_frame.pack(fill=tk.X, padx=10, pady=10)
        
        # SSID
        ttk.Label(config_frame, text="Network Name (SSID):").grid(row=0, column=0, sticky=tk.W, padx=5, pady=5)
        self.ssid_var = tk.StringVar(value=self.config["hotspot"]["ssid"])
        ttk.Entry(config_frame, textvariable=self.ssid_var, width=30).grid(row=0, column=1, padx=5, pady=5)
        
        # Password
        ttk.Label(config_frame, text="Password:").grid(row=1, column=0, sticky=tk.W, padx=5, pady=5)
        self.password_var = tk.StringVar(value=self.config["hotspot"]["password"])
        ttk.Entry(config_frame, textvariable=self.password_var, width=30, show="*").grid(row=1, column=1, padx=5, pady=5)
        
        # Channel
        ttk.Label(config_frame, text="Channel:").grid(row=2, column=0, sticky=tk.W, padx=5, pady=5)
        self.channel_var = tk.StringVar(value=self.config["hotspot"]["channel"])
        channel_combo = ttk.Combobox(config_frame, textvariable=self.channel_var, 
                                   values=[str(i) for i in range(1, 12)], state="readonly", width=27)
        channel_combo.grid(row=2, column=1, padx=5, pady=5)
        
        # IP Address
        ttk.Label(config_frame, text="IP Address:").grid(row=3, column=0, sticky=tk.W, padx=5, pady=5)
        self.ip_var = tk.StringVar(value=self.config["hotspot"]["ip"])
        ttk.Entry(config_frame, textvariable=self.ip_var, width=30).grid(row=3, column=1, padx=5, pady=5)
        
        # Buttons
        button_frame = ttk.Frame(config_frame)
        button_frame.grid(row=4, column=0, columnspan=2, pady=10)
        
        ttk.Button(button_frame, text="Apply Configuration", 
                  command=self.apply_hotspot_config).pack(side=tk.LEFT, padx=5)
        ttk.Button(button_frame, text="Reset to Defaults", 
                  command=self.reset_hotspot_config).pack(side=tk.LEFT, padx=5)
    
    def create_vpn_tab(self):
        """Create the VPN management tab"""
        vpn_frame = ttk.Frame(self.notebook)
        self.notebook.add(vpn_frame, text="VPN Server")
        
        # Server configuration
        server_frame = ttk.LabelFrame(vpn_frame, text="Server Configuration")
        server_frame.pack(fill=tk.X, padx=10, pady=10)
        
        ttk.Label(server_frame, text="Server IP:").grid(row=0, column=0, sticky=tk.W, padx=5, pady=5)
        self.server_ip_var = tk.StringVar(value=self.config["wireguard"]["server_ip"])
        ttk.Entry(server_frame, textvariable=self.server_ip_var, width=30).grid(row=0, column=1, padx=5, pady=5)
        
        ttk.Label(server_frame, text="Port:").grid(row=1, column=0, sticky=tk.W, padx=5, pady=5)
        self.port_var = tk.StringVar(value=self.config["wireguard"]["port"])
        ttk.Entry(server_frame, textvariable=self.port_var, width=30).grid(row=1, column=1, padx=5, pady=5)
        
        # Client management
        clients_frame = ttk.LabelFrame(vpn_frame, text="VPN Clients")
        clients_frame.pack(fill=tk.BOTH, expand=True, padx=10, pady=10)
        
        # Client list
        self.vpn_clients_tree = ttk.Treeview(clients_frame, columns=("Name", "IP", "Status"), show="headings")
        self.vpn_clients_tree.heading("#1", text="Client Name")
        self.vpn_clients_tree.heading("#2", text="IP Address")
        self.vpn_clients_tree.heading("#3", text="Status")
        self.vpn_clients_tree.pack(fill=tk.BOTH, expand=True, padx=5, pady=5)
        
        # Client management buttons
        client_buttons = ttk.Frame(clients_frame)
        client_buttons.pack(pady=5)
        
        ttk.Button(client_buttons, text="Add Client", 
                  command=self.add_vpn_client).pack(side=tk.LEFT, padx=5)
        ttk.Button(client_buttons, text="Remove Client", 
                  command=self.remove_vpn_client).pack(side=tk.LEFT, padx=5)
        ttk.Button(client_buttons, text="Show Config", 
                  command=self.show_client_config).pack(side=tk.LEFT, padx=5)
    
    def create_logs_tab(self):
        """Create the logs viewing tab"""
        logs_frame = ttk.Frame(self.notebook)
        self.notebook.add(logs_frame, text="Logs")
        
        # Log viewer
        self.log_text = scrolledtext.ScrolledText(logs_frame, wrap=tk.WORD, height=25)
        self.log_text.pack(fill=tk.BOTH, expand=True, padx=10, pady=10)
        
        # Log controls
        log_controls = ttk.Frame(logs_frame)
        log_controls.pack(pady=5)
        
        ttk.Button(log_controls, text="Refresh Logs", 
                  command=self.refresh_logs).pack(side=tk.LEFT, padx=5)
        ttk.Button(log_controls, text="Clear Logs", 
                  command=self.clear_logs).pack(side=tk.LEFT, padx=5)
    
    def create_settings_tab(self):
        """Create the settings tab"""
        settings_frame = ttk.Frame(self.notebook)
        self.notebook.add(settings_frame, text="Settings")
        
        # Auto-start options
        autostart_frame = ttk.LabelFrame(settings_frame, text="Auto-Start Services")
        autostart_frame.pack(fill=tk.X, padx=10, pady=10)
        
        self.autostart_hotspot = tk.BooleanVar()
        ttk.Checkbutton(autostart_frame, text="Start hotspot on boot", 
                       variable=self.autostart_hotspot).pack(anchor=tk.W, padx=10, pady=5)
        
        self.autostart_vpn = tk.BooleanVar()
        ttk.Checkbutton(autostart_frame, text="Start VPN server on boot", 
                       variable=self.autostart_vpn).pack(anchor=tk.W, padx=10, pady=5)
        
        # System actions
        system_frame = ttk.LabelFrame(settings_frame, text="System Actions")
        system_frame.pack(fill=tk.X, padx=10, pady=10)
        
        system_buttons = ttk.Frame(system_frame)
        system_buttons.pack(pady=10)
        
        ttk.Button(system_buttons, text="Restart System", 
                  command=self.restart_system).pack(side=tk.LEFT, padx=5)
        ttk.Button(system_buttons, text="Shutdown", 
                  command=self.shutdown_system).pack(side=tk.LEFT, padx=5)
        ttk.Button(system_buttons, text="Update System", 
                  command=self.update_system).pack(side=tk.LEFT, padx=5)
    
    def run_command(self, command, use_sudo=False):
        """Run a system command"""
        try:
            if use_sudo:
                command = f"sudo {command}"
            result = subprocess.run(command, shell=True, capture_output=True, text=True)
            return result.returncode == 0, result.stdout, result.stderr
        except Exception as e:
            return False, "", str(e)
    
    def update_status(self):
        """Update system status display"""
        # System info
        try:
            hostname = socket.gethostname()
            uptime_result = subprocess.run(['uptime', '-p'], capture_output=True, text=True)
            uptime = uptime_result.stdout.strip() if uptime_result.returncode == 0 else "Unknown"
            
            system_info = f"Hostname: {hostname}\nUptime: {uptime}"
            self.system_status.config(text=system_info)
        except:
            self.system_status.config(text="System info unavailable")
        
        # Hotspot status
        success, stdout, stderr = self.run_command("hotspot-manager status", use_sudo=True)
        if success:
            self.hotspot_status.config(text="✅ Hotspot is running")
        else:
            self.hotspot_status.config(text="❌ Hotspot is not running")
        
        # VPN status
        success, stdout, stderr = self.run_command("systemctl is-active wg-quick@wg0")
        if success and "active" in stdout:
            self.vpn_status.config(text="✅ VPN server is running")
        else:
            self.vpn_status.config(text="❌ VPN server is not running")
    
    def status_updater(self):
        """Background thread for status updates"""
        import time
        while True:
            try:
                self.root.after(0, self.update_status)
                time.sleep(5)  # Update every 5 seconds
            except:
                break
    
    def start_hotspot(self):
        """Start the WiFi hotspot"""
        success, stdout, stderr = self.run_command("hotspot-manager start", use_sudo=True)
        if success:
            messagebox.showinfo("Success", "Hotspot started successfully")
        else:
            messagebox.showerror("Error", f"Failed to start hotspot: {stderr}")
        self.update_status()
    
    def stop_hotspot(self):
        """Stop the WiFi hotspot"""
        success, stdout, stderr = self.run_command("hotspot-manager stop", use_sudo=True)
        if success:
            messagebox.showinfo("Success", "Hotspot stopped successfully")
        else:
            messagebox.showerror("Error", f"Failed to stop hotspot: {stderr}")
        self.update_status()
    
    def start_vpn(self):
        """Start the VPN server"""
        success, stdout, stderr = self.run_command("systemctl start wg-quick@wg0", use_sudo=True)
        if success:
            messagebox.showinfo("Success", "VPN server started successfully")
        else:
            messagebox.showerror("Error", f"Failed to start VPN: {stderr}")
        self.update_status()
    
    def stop_vpn(self):
        """Stop the VPN server"""
        success, stdout, stderr = self.run_command("systemctl stop wg-quick@wg0", use_sudo=True)
        if success:
            messagebox.showinfo("Success", "VPN server stopped successfully")
        else:
            messagebox.showerror("Error", f"Failed to stop VPN: {stderr}")
        self.update_status()
    
    def apply_hotspot_config(self):
        """Apply hotspot configuration changes"""
        # Update config
        self.config["hotspot"]["ssid"] = self.ssid_var.get()
        self.config["hotspot"]["password"] = self.password_var.get()
        self.config["hotspot"]["channel"] = self.channel_var.get()
        self.config["hotspot"]["ip"] = self.ip_var.get()
        
        # Save config
        self.save_config()
        
        # Reconfigure hotspot
        command = f"setup-hotspot.sh setup '{self.config['hotspot']['ssid']}' '{self.config['hotspot']['password']}' {self.config['hotspot']['channel']} {self.config['hotspot']['ip']}"
        success, stdout, stderr = self.run_command(command, use_sudo=True)
        
        if success:
            messagebox.showinfo("Success", "Hotspot configuration applied successfully")
        else:
            messagebox.showerror("Error", f"Failed to apply configuration: {stderr}")
    
    def reset_hotspot_config(self):
        """Reset hotspot configuration to defaults"""
        self.ssid_var.set("OrangePi-VPN")
        self.password_var.set("OrangePiVPN2024")
        self.channel_var.set("7")
        self.ip_var.set("192.168.4.1")
    
    def add_vpn_client(self):
        """Add a new VPN client"""
        # Simple dialog for client addition
        dialog = ClientAddDialog(self.root)
        if dialog.result:
            name, ip = dialog.result
            command = f"setup-wireguard.sh client '{name}' '{ip}'"
            success, stdout, stderr = self.run_command(command, use_sudo=True)
            
            if success:
                messagebox.showinfo("Success", f"Client '{name}' added successfully")
                self.refresh_vpn_clients()
            else:
                messagebox.showerror("Error", f"Failed to add client: {stderr}")
    
    def remove_vpn_client(self):
        """Remove selected VPN client"""
        selection = self.vpn_clients_tree.selection()
        if not selection:
            messagebox.showwarning("Warning", "Please select a client to remove")
            return
        
        # Implementation for client removal would go here
        messagebox.showinfo("Info", "Client removal feature coming soon")
    
    def show_client_config(self):
        """Show configuration for selected client"""
        selection = self.vpn_clients_tree.selection()
        if not selection:
            messagebox.showwarning("Warning", "Please select a client")
            return
        
        # Implementation for showing client config would go here
        messagebox.showinfo("Info", "Client config display feature coming soon")
    
    def refresh_vpn_clients(self):
        """Refresh the VPN clients list"""
        # Clear existing items
        for item in self.vpn_clients_tree.get_children():
            self.vpn_clients_tree.delete(item)
        
        # This would be implemented to read actual client data
        # For now, just a placeholder
        pass
    
    def refresh_logs(self):
        """Refresh the log display"""
        try:
            # Get system logs related to our services
            commands = [
                "journalctl -u hostapd -n 50 --no-pager",
                "journalctl -u dnsmasq -n 50 --no-pager",
                "journalctl -u wg-quick@wg0 -n 50 --no-pager"
            ]
            
            logs = []
            for cmd in commands:
                success, stdout, stderr = self.run_command(cmd)
                if success:
                    logs.append(f"=== {cmd} ===\n{stdout}\n")
            
            self.log_text.delete(1.0, tk.END)
            self.log_text.insert(1.0, "\n".join(logs))
        except Exception as e:
            self.log_text.delete(1.0, tk.END)
            self.log_text.insert(1.0, f"Error loading logs: {e}")
    
    def clear_logs(self):
        """Clear the log display"""
        self.log_text.delete(1.0, tk.END)
    
    def restart_system(self):
        """Restart the system"""
        if messagebox.askyesno("Confirm", "Are you sure you want to restart the system?"):
            self.run_command("shutdown -r now", use_sudo=True)
    
    def shutdown_system(self):
        """Shutdown the system"""
        if messagebox.askyesno("Confirm", "Are you sure you want to shutdown the system?"):
            self.run_command("shutdown -h now", use_sudo=True)
    
    def update_system(self):
        """Update the system packages"""
        if messagebox.askyesno("Confirm", "Update system packages? This may take a while."):
            success, stdout, stderr = self.run_command("apt update && apt upgrade -y", use_sudo=True)
            if success:
                messagebox.showinfo("Success", "System updated successfully")
            else:
                messagebox.showerror("Error", f"Update failed: {stderr}")

class ClientAddDialog:
    def __init__(self, parent):
        self.result = None
        
        # Create dialog window
        self.dialog = tk.Toplevel(parent)
        self.dialog.title("Add VPN Client")
        self.dialog.geometry("300x150")
        self.dialog.transient(parent)
        self.dialog.grab_set()
        
        # Center the dialog
        self.dialog.geometry("+%d+%d" % (parent.winfo_rootx()+50, parent.winfo_rooty()+50))
        
        # Create widgets
        ttk.Label(self.dialog, text="Client Name:").grid(row=0, column=0, padx=10, pady=10, sticky=tk.W)
        self.name_var = tk.StringVar()
        ttk.Entry(self.dialog, textvariable=self.name_var, width=20).grid(row=0, column=1, padx=10, pady=10)
        
        ttk.Label(self.dialog, text="IP Address:").grid(row=1, column=0, padx=10, pady=10, sticky=tk.W)
        self.ip_var = tk.StringVar(value="10.0.0.2")
        ttk.Entry(self.dialog, textvariable=self.ip_var, width=20).grid(row=1, column=1, padx=10, pady=10)
        
        # Buttons
        button_frame = ttk.Frame(self.dialog)
        button_frame.grid(row=2, column=0, columnspan=2, pady=10)
        
        ttk.Button(button_frame, text="Add", command=self.add_client).pack(side=tk.LEFT, padx=5)
        ttk.Button(button_frame, text="Cancel", command=self.dialog.destroy).pack(side=tk.LEFT, padx=5)
        
        # Wait for dialog to close
        self.dialog.wait_window()
    
    def add_client(self):
        name = self.name_var.get().strip()
        ip = self.ip_var.get().strip()
        
        if not name or not ip:
            messagebox.showwarning("Warning", "Please fill in all fields")
            return
        
        self.result = (name, ip)
        self.dialog.destroy()

def main():
    root = tk.Tk()
    app = VPNHotspotControl(root)
    root.mainloop()

if __name__ == "__main__":
    main()
