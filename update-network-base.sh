#!/bin/sh

LOG_FILE="/var/log/network_base_update.log"
SERVICE_FILE="/lib/systemd/system/network-base.service"
SERVICE_NAME="network-base.service"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

exit_on_error() {
    log "ERROR: $1"
    exit 1
}

log "========== Network Base Service Update Script Started =========="

# 1️⃣ Check root privileges
if [ "$(id -u)" -ne 0 ]; then
    exit_on_error "Script must be run as root."
fi
log "Root privilege check passed."

# 2️⃣ Backup existing service file if it exists
if [ -f "$SERVICE_FILE" ]; then
    BACKUP_FILE="${SERVICE_FILE}.backup.$(date +%Y%m%d_%H%M%S)"
    log "Backing up existing service file to $BACKUP_FILE"
    cp "$SERVICE_FILE" "$BACKUP_FILE" || exit_on_error "Failed to backup service file"
    log "Backup created successfully."
fi

# 3️⃣ Create updated network-base.service file
log "Creating updated network-base.service file..."

cat > "$SERVICE_FILE" << 'EOF'
[Unit]
Description=Network Base Configuration Service
Requires=setupdevice.service
After=setupdevice.service network-online.target sys-subsystem-net-devices-wlan0.device
Requires=sys-subsystem-net-devices-wlan0.device

# Optional but helpful: ensure no conflicts with other managers
Conflicts=NetworkManager.service wpa_supplicant.service

[Service]
Type=oneshot
ExecStartPre=/bin/systemctl enable eth-carrier-monitor.service
ExecStart=/etc/networking/net-base.sh
WorkingDirectory=/etc/networking
Environment=PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
User=root
RemainAfterExit=yes

# Log to journal
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

if [ $? -ne 0 ]; then
    exit_on_error "Failed to create service file"
fi

log "Service file created successfully."

# Verify file was created and has content
if [ ! -f "$SERVICE_FILE" ]; then
    exit_on_error "Service file was not created at $SERVICE_FILE"
fi

FILE_SIZE=$(stat -c%s "$SERVICE_FILE" 2>/dev/null || stat -f%z "$SERVICE_FILE" 2>/dev/null)
if [ -z "$FILE_SIZE" ] || [ "$FILE_SIZE" -eq 0 ]; then
    exit_on_error "Service file is empty or cannot be read"
fi
log "Service file verified: $FILE_SIZE bytes written."

# 4️⃣ Set proper permissions
log "Setting permissions on service file..."
chmod 644 "$SERVICE_FILE" || exit_on_error "Failed to set permissions"
log "Permissions set successfully."

# Force sync to ensure file is written to disk
sync
log "File changes synced to disk."

# 5️⃣ Reload systemd daemon
log "Reloading systemd daemon..."
systemctl daemon-reload >> "$LOG_FILE" 2>&1
if [ $? -ne 0 ]; then
    exit_on_error "Failed to reload systemd daemon"
fi
log "Systemd daemon reloaded successfully."

# Verify service file is recognized by systemd
log "Verifying service file is recognized by systemd..."
systemctl cat "$SERVICE_NAME" >> "$LOG_FILE" 2>&1
if [ $? -eq 0 ]; then
    log "Service file successfully loaded by systemd."
else
    log "WARNING: Service file may not be properly loaded by systemd."
fi

# 6️⃣ Check if eth-carrier-monitor.service exists and enable it
log "Verifying eth-carrier-monitor.service exists..."
if systemctl list-unit-files | grep -q "eth-carrier-monitor.service"; then
    log "eth-carrier-monitor.service found."
    
    # Enable eth-carrier-monitor.service
    log "Enabling eth-carrier-monitor.service..."
    systemctl enable eth-carrier-monitor.service >> "$LOG_FILE" 2>&1
    if [ $? -eq 0 ]; then
        log "eth-carrier-monitor.service enabled successfully."
    else
        log "WARNING: Failed to enable eth-carrier-monitor.service."
    fi
    
    # Restart eth-carrier-monitor.service if it's active
    if systemctl is-active --quiet eth-carrier-monitor.service; then
        log "Restarting eth-carrier-monitor.service..."
        systemctl restart eth-carrier-monitor.service >> "$LOG_FILE" 2>&1
        if [ $? -eq 0 ]; then
            log "eth-carrier-monitor.service restarted successfully."
        else
            log "WARNING: Failed to restart eth-carrier-monitor.service."
        fi
    else
        log "eth-carrier-monitor.service is not active. Starting it..."
        systemctl start eth-carrier-monitor.service >> "$LOG_FILE" 2>&1
        if [ $? -eq 0 ]; then
            log "eth-carrier-monitor.service started successfully."
        else
            log "WARNING: Failed to start eth-carrier-monitor.service."
        fi
    fi
else
    log "WARNING: eth-carrier-monitor.service not found in system. It may not be installed yet."
fi

# 7️⃣ Restart network-base.service if it was already active
if systemctl is-active --quiet "$SERVICE_NAME"; then
    log "Restarting $SERVICE_NAME..."
    systemctl restart "$SERVICE_NAME" >> "$LOG_FILE" 2>&1
    if [ $? -ne 0 ]; then
        log "WARNING: Failed to restart $SERVICE_NAME. You may need to restart it manually."
    else
        log "$SERVICE_NAME restarted successfully."
    fi
else
    log "$SERVICE_NAME is not currently active. Skipping restart."
fi

# 8️⃣ Show service status
log "Current service status:"
systemctl status "$SERVICE_NAME" --no-pager >> "$LOG_FILE" 2>&1

log "========== Script Completed Successfully =========="
log "Note: Run 'systemctl enable network-base.service' if you want it to start on boot."
exit 0
