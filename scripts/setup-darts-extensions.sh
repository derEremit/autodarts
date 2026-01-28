#!/bin/bash
# Darts Extensions Setup Script for Raspberry Pi 5
# Installs darts-caller and darts-wled for use with autodarts and WLED shim
#
# Prerequisites:
#   - Autodarts detection service running
#   - WLED shim service running (wled-shim.service)
#   - Python 3.x installed

set -e

echo "=========================================="
echo "  Darts Extensions Setup (Pi 5)"
echo "=========================================="

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    echo "Please run as root: sudo $0"
    exit 1
fi

# Get the actual user (not root)
ACTUAL_USER="${SUDO_USER:-pi}"
ACTUAL_HOME=$(getent passwd "$ACTUAL_USER" | cut -d: -f6)
INSTALL_DIR="$ACTUAL_HOME/darts-hub"

echo "Installing for user: $ACTUAL_USER"
echo "Install directory: $INSTALL_DIR"

# Detect architecture
ARCH=$(uname -m)
case "${ARCH}" in
    "aarch64"|"arm64")
        ARCH_NAME="linux-arm64"
        ;;
    "armv7l")
        ARCH_NAME="linux-arm"
        ;;
    "x86_64")
        ARCH_NAME="linux-x64"
        ;;
    *)
        echo "Unsupported architecture: ${ARCH}"
        exit 1
        ;;
esac
echo "Detected architecture: $ARCH_NAME"

echo ""
echo "[1/6] Installing system dependencies..."
apt-get update
apt-get install -y python3 python3-pip python3-venv curl unzip libsdl2-2.0-0 libsdl2-mixer-2.0-0

echo ""
echo "[2/6] Creating installation directory..."
mkdir -p "$INSTALL_DIR"
cd "$INSTALL_DIR"

echo ""
echo "[3/6] Downloading darts-caller..."
# Get latest release version
CALLER_VERSION=$(curl -sL "https://api.github.com/repos/lbormann/darts-caller/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
echo "Latest darts-caller version: $CALLER_VERSION"

CALLER_URL="https://github.com/lbormann/darts-caller/releases/download/${CALLER_VERSION}/darts-caller-${CALLER_VERSION}-${ARCH_NAME}.zip"
echo "Downloading from: $CALLER_URL"
curl -sL "$CALLER_URL" -o darts-caller.zip
unzip -o darts-caller.zip -d darts-caller
rm darts-caller.zip
chmod +x darts-caller/darts-caller 2>/dev/null || true

echo ""
echo "[4/6] Downloading darts-wled..."
WLED_VERSION=$(curl -sL "https://api.github.com/repos/lbormann/darts-wled/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
echo "Latest darts-wled version: $WLED_VERSION"

WLED_URL="https://github.com/lbormann/darts-wled/releases/download/${WLED_VERSION}/darts-wled-${WLED_VERSION}-${ARCH_NAME}.zip"
echo "Downloading from: $WLED_URL"
curl -sL "$WLED_URL" -o darts-wled.zip
unzip -o darts-wled.zip -d darts-wled
rm darts-wled.zip
chmod +x darts-wled/darts-wled 2>/dev/null || true

echo ""
echo "[5/6] Creating media directory for voice packs..."
mkdir -p "$INSTALL_DIR/media"

echo ""
echo "[6/6] Creating configuration template..."
cat > "$INSTALL_DIR/config.env" << 'EOF'
# Darts Extensions Configuration
# Edit these values before starting the services

# === AUTODARTS CREDENTIALS ===
# Get these from your autodarts.io account
AUTODARTS_EMAIL="your-email@example.com"
AUTODARTS_PASSWORD="your-password"
AUTODARTS_BOARD_ID="your-board-id"

# === WLED CONFIGURATION ===
# Use localhost if WLED shim runs on same Pi
# Or use IP address for external WLED device
WLED_ENDPOINT="localhost"

# === CALLER SETTINGS ===
CALLER_VOLUME="1.0"
CALL_EVERY_DART="1"

# === WLED EFFECT SETTINGS ===
EFFECT_BRIGHTNESS="175"
EFFECT_DURATION="3"

# Idle effect (when waiting for throw)
IDLE_EFFECT="solid|blue"

# Game won effect
GAME_WON_EFFECT="rainbow"

# Match won effect
MATCH_WON_EFFECT="rainbow"

# Bust effect
BUST_EFFECT="solid|red"

# Score 180 effect
SCORE_180_EFFECT="rainbow"

# Score 100+ effect
SCORE_100_EFFECT="solid|green"
EOF

# Fix ownership
chown -R "$ACTUAL_USER:$ACTUAL_USER" "$INSTALL_DIR"

echo ""
echo "[7/7] Creating systemd services..."

# darts-caller service
cat > /etc/systemd/system/darts-caller.service << EOF
[Unit]
Description=Darts Caller - Voice announcements for autodarts
After=network-online.target autodarts.service
Wants=network-online.target

[Service]
Type=simple
User=${ACTUAL_USER}
WorkingDirectory=${INSTALL_DIR}/darts-caller
EnvironmentFile=${INSTALL_DIR}/config.env
ExecStart=${INSTALL_DIR}/darts-caller/darts-caller \\
    -U "\${AUTODARTS_EMAIL}" \\
    -P "\${AUTODARTS_PASSWORD}" \\
    -B "\${AUTODARTS_BOARD_ID}" \\
    -M "${INSTALL_DIR}/media" \\
    -V "\${CALLER_VOLUME}" \\
    -E "\${CALL_EVERY_DART}"
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

# darts-wled service
cat > /etc/systemd/system/darts-wled.service << EOF
[Unit]
Description=Darts WLED - LED control for autodarts
After=network-online.target darts-caller.service wled-shim.service
Wants=network-online.target

[Service]
Type=simple
User=${ACTUAL_USER}
WorkingDirectory=${INSTALL_DIR}/darts-wled
EnvironmentFile=${INSTALL_DIR}/config.env
ExecStart=${INSTALL_DIR}/darts-wled/darts-wled \\
    -WEPS "\${WLED_ENDPOINT}" \\
    -BRI "\${EFFECT_BRIGHTNESS}" \\
    -DU "\${EFFECT_DURATION}" \\
    -IDE "\${IDLE_EFFECT}" \\
    -G "\${GAME_WON_EFFECT}" \\
    -M "\${MATCH_WON_EFFECT}" \\
    -B "\${BUST_EFFECT}" \\
    -S180 "\${SCORE_180_EFFECT}" \\
    -A10 "\${SCORE_100_EFFECT}" \\
    -A11 "\${SCORE_100_EFFECT}" \\
    -A12 "\${SCORE_100_EFFECT}"
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload

echo ""
echo "=========================================="
echo "  Setup Complete!"
echo "=========================================="
echo ""
echo "NEXT STEPS:"
echo ""
echo "1. Edit configuration file:"
echo "   nano $INSTALL_DIR/config.env"
echo ""
echo "2. Add your autodarts.io credentials:"
echo "   - AUTODARTS_EMAIL"
echo "   - AUTODARTS_PASSWORD"
echo "   - AUTODARTS_BOARD_ID (from Board Manager)"
echo ""
echo "3. Ensure WLED shim is running:"
echo "   sudo systemctl status wled-shim"
echo ""
echo "4. Enable and start services:"
echo "   sudo systemctl enable darts-caller darts-wled"
echo "   sudo systemctl start darts-caller darts-wled"
echo ""
echo "5. Check status:"
echo "   sudo systemctl status darts-caller"
echo "   sudo systemctl status darts-wled"
echo ""
echo "Files installed to: $INSTALL_DIR"
echo ""
