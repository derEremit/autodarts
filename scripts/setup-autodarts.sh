#!/bin/bash
# Autodarts Raspberry Pi Setup Script
# Run this after first boot on Raspberry Pi OS Lite

set -e

echo "=========================================="
echo "  Autodarts Raspberry Pi Setup"
echo "=========================================="

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    echo "Please run as root: sudo $0"
    exit 1
fi

# Get the actual user (not root)
ACTUAL_USER="${SUDO_USER:-pi}"
ACTUAL_HOME=$(getent passwd "$ACTUAL_USER" | cut -d: -f6)

echo "[1/7] Updating system..."
apt-get update
apt-get upgrade -y

echo "[2/7] Installing dependencies..."
apt-get install -y \
    curl \
    cage \
    chromium \
    fonts-liberation \
    libinput-tools \
    udev

echo "[3/7] Installing autodarts..."
ARCH=$(uname -m)
case "${ARCH}" in
    "aarch64"|"arm64") ARCH="arm64";;
    "armv7l") ARCH="armv7l";;
    *) echo "Unsupported architecture: ${ARCH}" && exit 1;;
esac

VERSION=$(curl -sL "https://get.autodarts.io/detection/latest/linux/${ARCH}/RELEASES.json" | \
    grep -o '"currentVersion":"v[0-9]\+\.[0-9]\+\.[0-9]\+"' | \
    grep -o '[0-9]\+\.[0-9]\+\.[0-9]\+')

echo "Installing autodarts v${VERSION} for ${ARCH}..."
curl -sL "https://get.autodarts.io/detection/latest/linux/${ARCH}/autodarts${VERSION}.linux-${ARCH}.tar.gz" | \
    tar -xz -C /usr/local/bin
chmod +x /usr/local/bin/autodarts

echo "[4/7] Adding user to video group..."
usermod -aG video "$ACTUAL_USER"

echo "[5/7] Installing systemd services..."

# Get user UID for XDG_RUNTIME_DIR
USER_UID=$(id -u "$ACTUAL_USER")

# Autodarts detection service
cat > /etc/systemd/system/autodarts.service << EOF
[Unit]
Description=Autodarts Detection Service
Wants=network-online.target
After=network-online.target

[Service]
Type=simple
User=${ACTUAL_USER}
ExecStartPre=/bin/sh -c 'until ping -c1 autodarts.io >/dev/null 2>&1; do sleep 2; done'
ExecStart=/usr/local/bin/autodarts
Restart=on-failure
RestartSec=5
KillSignal=SIGINT

[Install]
WantedBy=multi-user.target
EOF

# Kiosk service (only starts when triggered)
cat > /etc/systemd/system/autodarts-kiosk.service << EOF
[Unit]
Description=Autodarts Kiosk Browser
After=graphical.target

[Service]
Type=simple
User=${ACTUAL_USER}
Environment=WLR_LIBINPUT_NO_DEVICES=1
Environment=XDG_RUNTIME_DIR=/run/user/${USER_UID}
ExecStart=/usr/bin/cage -s -- /usr/bin/chromium \\
    --kiosk \\
    --noerrdialogs \\
    --disable-infobars \\
    --disable-session-crashed-bubble \\
    --disable-restore-session-state \\
    --no-first-run \\
    --start-fullscreen \\
    --autoplay-policy=no-user-gesture-required \\
    https://play.autodarts.io
Restart=on-failure
RestartSec=3

[Install]
WantedBy=graphical.target
EOF

echo "[6/7] Setting up HDMI hotplug detection..."

# HDMI hotplug script
cat > /usr/local/bin/autodarts-hdmi-hotplug << 'EOF'
#!/bin/bash
# HDMI hotplug handler for autodarts kiosk

# Find HDMI connector (Pi 5 uses card1, Pi 4 uses card0/card1)
HDMI_STATUS="disconnected"
for path in /sys/class/drm/card*-HDMI-A-*/status; do
    if [ -f "$path" ]; then
        status=$(cat "$path" 2>/dev/null)
        if [ "$status" = "connected" ]; then
            HDMI_STATUS="connected"
            break
        fi
    fi
done

if [ "$HDMI_STATUS" = "connected" ]; then
    # Start kiosk if not running
    if ! systemctl is-active --quiet autodarts-kiosk.service; then
        systemctl start autodarts-kiosk.service
    fi
else
    # Stop kiosk if running
    if systemctl is-active --quiet autodarts-kiosk.service; then
        systemctl stop autodarts-kiosk.service
    fi
fi
EOF
chmod +x /usr/local/bin/autodarts-hdmi-hotplug

# udev rule for HDMI hotplug
cat > /etc/udev/rules.d/99-autodarts-hdmi.rules << 'EOF'
# HDMI hotplug detection for autodarts kiosk
SUBSYSTEM=="drm", ACTION=="change", RUN+="/usr/local/bin/autodarts-hdmi-hotplug"
EOF

# Systemd timer to check HDMI status periodically (backup for udev)
cat > /etc/systemd/system/autodarts-hdmi-check.service << 'EOF'
[Unit]
Description=Check HDMI connection for autodarts kiosk

[Service]
Type=oneshot
ExecStart=/usr/local/bin/autodarts-hdmi-hotplug
EOF

cat > /etc/systemd/system/autodarts-hdmi-check.timer << 'EOF'
[Unit]
Description=Periodic HDMI check for autodarts kiosk

[Timer]
OnBootSec=10
OnUnitActiveSec=30

[Install]
WantedBy=timers.target
EOF

echo "[7/8] Configuring boot for HDMI hotplug..."
# Add kernel parameter for better HDMI hotplug (Pi 5)
if ! grep -q "vc4.force_hotplug=1" /boot/firmware/cmdline.txt 2>/dev/null; then
    sed -i 's/$/ vc4.force_hotplug=1/' /boot/firmware/cmdline.txt 2>/dev/null || \
    sed -i 's/$/ vc4.force_hotplug=1/' /boot/cmdline.txt 2>/dev/null || true
fi

echo "[8/8] Enabling services..."
systemctl daemon-reload
systemctl enable autodarts.service
systemctl enable autodarts-hdmi-check.timer
udevadm control --reload-rules

# Create config directory
mkdir -p "$ACTUAL_HOME/.config/autodarts"
chown -R "$ACTUAL_USER:$ACTUAL_USER" "$ACTUAL_HOME/.config/autodarts"

echo ""
echo "=========================================="
echo "  Setup Complete!"
echo "=========================================="
echo ""
echo "Autodarts will start automatically on boot."
echo "Kiosk mode will activate when HDMI is connected."
echo ""
echo "Configuration: ~/.config/autodarts/"
echo ""
echo "Useful commands:"
echo "  systemctl status autodarts        - Check detection service"
echo "  systemctl status autodarts-kiosk  - Check kiosk service"
echo "  journalctl -u autodarts -f        - View autodarts logs"
echo ""
echo "Reboot now? (y/n)"
read -r answer
if [ "$answer" = "y" ]; then
    reboot
fi
