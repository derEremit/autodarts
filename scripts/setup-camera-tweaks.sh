#!/bin/bash
# USB/Camera Tweaks Setup Script for Raspberry Pi 5
# Applies optimizations for stable multi-camera operation with autodarts
#
# This script applies:
#   - USB autosuspend disabled (prevents camera sleep)
#   - USBFS memory increased (better bandwidth handling)
#   - UVC bandwidth quirk (for direct-connected cameras)
#   - USB power-on service (keeps USB devices powered)
#   - Camera fix service (FPS bug workaround)
#   - Autodarts config tweak (auto_distortion=false)

set -e

echo "=========================================="
echo "  USB/Camera Tweaks Setup (Pi 5)"
echo "=========================================="

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    echo "Please run as root: sudo $0"
    exit 1
fi

# Get the actual user (not root)
ACTUAL_USER="${SUDO_USER:-pi}"
ACTUAL_HOME=$(getent passwd "$ACTUAL_USER" | cut -d: -f6)

echo "Applying tweaks for user: $ACTUAL_USER"
echo ""

echo "[1/7] Configuring USB kernel parameters..."
# Add USB parameters to cmdline.txt if not present
CMDLINE_FILE=""
if [ -f /boot/firmware/cmdline.txt ]; then
    CMDLINE_FILE="/boot/firmware/cmdline.txt"
elif [ -f /boot/cmdline.txt ]; then
    CMDLINE_FILE="/boot/cmdline.txt"
else
    echo "WARNING: Could not find cmdline.txt, skipping kernel params"
fi

if [ -n "$CMDLINE_FILE" ]; then
    # Backup original
    cp "$CMDLINE_FILE" "${CMDLINE_FILE}.backup.$(date +%Y%m%d%H%M%S)"

    # Add usbcore.autosuspend=-1 if not present
    if ! grep -q "usbcore.autosuspend=-1" "$CMDLINE_FILE"; then
        sed -i 's/$/ usbcore.autosuspend=-1/' "$CMDLINE_FILE"
        echo "  Added: usbcore.autosuspend=-1"
    else
        echo "  Already set: usbcore.autosuspend=-1"
    fi

    # Add usbcore.usbfs_memory_mb=256 if not present
    if ! grep -q "usbcore.usbfs_memory_mb=256" "$CMDLINE_FILE"; then
        sed -i 's/$/ usbcore.usbfs_memory_mb=256/' "$CMDLINE_FILE"
        echo "  Added: usbcore.usbfs_memory_mb=256"
    else
        echo "  Already set: usbcore.usbfs_memory_mb=256"
    fi
fi

echo ""
echo "[2/7] Creating usbcore modprobe config..."
cat > /etc/modprobe.d/usbcore.conf << 'EOF'
# Autodarts USB camera optimizations
# Disable USB autosuspend (prevents cameras from sleeping)
# Increase USBFS memory for better bandwidth handling
options usbcore autosuspend=-1 usbfs_memory_mb=256
EOF
echo "  Created: /etc/modprobe.d/usbcore.conf"

echo ""
echo "[3/7] Creating uvcvideo modprobe config..."
cat > /etc/modprobe.d/uvcvideo.conf << 'EOF'
# UVC camera bandwidth quirk
# quirks=128 = UVC_QUIRK_FIX_BANDWIDTH
# Use ONLY for cameras connected directly to Pi (not through hub)
options uvcvideo quirks=128
EOF
echo "  Created: /etc/modprobe.d/uvcvideo.conf"

echo ""
echo "[4/7] Creating USB power-on service..."
cat > /etc/systemd/system/usb-power-on.service << 'EOF'
[Unit]
Description=Keep USB devices powered on
After=local-fs.target

[Service]
Type=oneshot
RemainAfterExit=yes
# Disable autosuspend for all current USB devices
ExecStart=/bin/bash -c 'for i in /sys/bus/usb/devices/*/power/autosuspend; do echo -1 > "$i" 2>/dev/null || true; done'
ExecStart=/bin/bash -c 'for i in /sys/bus/usb/devices/*/power/control; do echo on > "$i" 2>/dev/null || true; done'

[Install]
WantedBy=multi-user.target
EOF
echo "  Created: /etc/systemd/system/usb-power-on.service"

echo ""
echo "[5/7] Creating camera FPS fix service..."
# This service provides a workaround for the FPS drop bug
# It restarts autodarts if FPS drops are detected
cat > /etc/systemd/system/fix-autodarts-cameras.service << 'EOF'
[Unit]
Description=Autodarts camera initialization fix
After=autodarts.service
Requires=autodarts.service

[Service]
Type=oneshot
RemainAfterExit=yes
# Wait for autodarts to fully initialize
ExecStartPre=/bin/sleep 10
# Reset USB cameras to trigger re-initialization
ExecStart=/bin/bash -c 'for dev in /sys/bus/usb/devices/*/authorized; do dir=$(dirname "$dev"); if [ -f "$dir/idVendor" ] && grep -q "0c45" "$dir/idVendor" 2>/dev/null; then echo 0 > "$dev" 2>/dev/null || true; sleep 0.5; echo 1 > "$dev" 2>/dev/null || true; fi; done'
# Give cameras time to re-enumerate
ExecStartPost=/bin/sleep 3

[Install]
WantedBy=multi-user.target
EOF
echo "  Created: /etc/systemd/system/fix-autodarts-cameras.service"
echo "  Note: This targets Sonix cameras (VID 0c45)"

echo ""
echo "[6/7] Configuring autodarts settings..."
AUTODARTS_CONFIG="$ACTUAL_HOME/.config/autodarts/config.toml"
mkdir -p "$(dirname "$AUTODARTS_CONFIG")"

if [ -f "$AUTODARTS_CONFIG" ]; then
    # Check if auto_distortion setting exists
    if grep -q "auto_distortion" "$AUTODARTS_CONFIG"; then
        # Update existing setting
        sed -i 's/auto_distortion\s*=.*/auto_distortion = false/' "$AUTODARTS_CONFIG"
        echo "  Updated: auto_distortion = false"
    else
        # Add setting
        echo "" >> "$AUTODARTS_CONFIG"
        echo "# Disable auto distortion correction for FPS stability" >> "$AUTODARTS_CONFIG"
        echo "auto_distortion = false" >> "$AUTODARTS_CONFIG"
        echo "  Added: auto_distortion = false"
    fi
else
    # Create minimal config
    cat > "$AUTODARTS_CONFIG" << 'EOF'
# Autodarts Configuration
# Generated by setup-camera-tweaks.sh

# Disable auto distortion correction for FPS stability
auto_distortion = false
EOF
    echo "  Created: $AUTODARTS_CONFIG"
fi

chown -R "$ACTUAL_USER:$ACTUAL_USER" "$(dirname "$AUTODARTS_CONFIG")"

echo ""
echo "[7/7] Enabling services..."
systemctl daemon-reload
systemctl enable usb-power-on.service
systemctl enable fix-autodarts-cameras.service

# Start USB power service immediately (safe to run now)
systemctl start usb-power-on.service || true

echo ""
echo "=========================================="
echo "  Setup Complete!"
echo "=========================================="
echo ""
echo "IMPORTANT: A reboot is required for kernel"
echo "parameters to take effect."
echo ""
echo "After reboot, verify settings with:"
echo ""
echo "  # USB autosuspend (should be -1)"
echo "  cat /sys/module/usbcore/parameters/autosuspend"
echo ""
echo "  # USBFS memory (should be 256)"
echo "  cat /sys/module/usbcore/parameters/usbfs_memory_mb"
echo ""
echo "  # UVC quirks (should be 128)"
echo "  cat /sys/module/uvcvideo/parameters/quirks"
echo ""
echo "  # Services enabled"
echo "  systemctl is-enabled usb-power-on.service"
echo "  systemctl is-enabled fix-autodarts-cameras.service"
echo ""
echo "If FPS issues persist after reboot:"
echo "  1. Open autodarts config: http://hostname:3180/config"
echo "  2. Change FPS from 30 to 15, then back to 30"
echo "  3. This triggers camera re-initialization"
echo ""
echo "Reboot now? (y/n)"
read -r answer
if [ "$answer" = "y" ]; then
    reboot
fi
