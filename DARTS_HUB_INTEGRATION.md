# Darts-Hub Integration for Raspberry Pi 5

Complete guide for integrating darts-caller and darts-wled with the Vision Pro WLED shim on a headless Raspberry Pi 5.

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────────┐
│                         RASPBERRY PI 5                                  │
│                                                                         │
│  ┌──────────────┐     ┌──────────────────────────────────────────────┐ │
│  │   Cameras    │────▶│  autodarts (detection service)               │ │
│  │   (3x USB)   │     │  - Detects dart throws                       │ │
│  └──────────────┘     │  - Sends to autodarts.io                     │ │
│                       └──────────────────┬───────────────────────────┘ │
│                                          │                              │
│                                          ▼                              │
│                       ┌──────────────────────────────────────────────┐ │
│                       │  autodarts.io (cloud)                        │ │
│                       │  - Game state management                     │ │
│                       │  - Scoring logic                             │ │
│                       └──────────────────┬───────────────────────────┘ │
│                                          │                              │
│                                          ▼                              │
│  ┌──────────────────────────────────────────────────────────────────┐  │
│  │  darts-caller                                                     │  │
│  │  - Connects to autodarts.io                                       │  │
│  │  - Voice announcements (optional)                                 │  │
│  │  - Broadcasts game events to other apps                           │  │
│  └──────────────────┬───────────────────────────────────────────────┘  │
│                     │                                                   │
│                     │ Game events (localhost:8079)                      │
│                     ▼                                                   │
│  ┌──────────────────────────────────────────────────────────────────┐  │
│  │  darts-wled                                                       │  │
│  │  - Receives game events                                           │  │
│  │  - Triggers LED effects                                           │  │
│  └──────────────────┬───────────────────────────────────────────────┘  │
│                     │                                                   │
│                     │ WLED JSON API (localhost:80)                      │
│                     ▼                                                   │
│  ┌──────────────────────────────────────────────────────────────────┐  │
│  │  wled-shim (our service)                                          │  │
│  │  - WLED-compatible API                                            │  │
│  │  - Controls GPIO LEDs via SPI                                     │  │
│  └──────────────────┬───────────────────────────────────────────────┘  │
│                     │                                                   │
│                     │ SPI (GPIO10/Pin 19)                               │
│                     ▼                                                   │
│  ┌──────────────────────────────────────────────────────────────────┐  │
│  │  WS2813 LED Strip                                                 │  │
│  │  - Visual effects for game events                                 │  │
│  └──────────────────────────────────────────────────────────────────┘  │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

## Services Overview

| Service | Port | Purpose |
|---------|------|---------|
| `autodarts.service` | 3180/3181 | Dart detection, Board Manager |
| `wled-shim.service` | 80 | WLED-compatible LED control API |
| `darts-caller.service` | 8079 | Game event broadcaster + voice |
| `darts-wled.service` | - | LED effect triggers |

## Prerequisites

Before setup, ensure:

1. **Autodarts detection service running:**
   ```bash
   sudo systemctl status autodarts
   ```

2. **WLED shim service running:**
   ```bash
   sudo systemctl status wled-shim
   curl http://localhost/json/info
   ```

3. **Board configured in autodarts.io:**
   - Open `http://<pi-ip>:3180` or `https://<pi-ip>:3181`
   - Complete board setup wizard
   - Note your Board ID from Board Manager

4. **Autodarts.io account:**
   - Email and password ready
   - 2FA disabled (required for darts-caller)

## Installation

### Option 1: Automated Script

```bash
# Download and run setup script
curl -sL https://raw.githubusercontent.com/derEremit/autodarts/main/setup/scripts/setup-darts-extensions.sh -o setup-darts-extensions.sh
chmod +x setup-darts-extensions.sh
sudo ./setup-darts-extensions.sh
```

### Option 2: Manual Installation

```bash
# Create directory
mkdir -p ~/darts-hub
cd ~/darts-hub

# Detect architecture
ARCH=$(uname -m)
case "${ARCH}" in
    "aarch64"|"arm64") ARCH_NAME="linux-arm64";;
    "armv7l") ARCH_NAME="linux-arm";;
    "x86_64") ARCH_NAME="linux-x64";;
esac

# Download darts-caller
CALLER_VER=$(curl -sL "https://api.github.com/repos/lbormann/darts-caller/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
curl -sL "https://github.com/lbormann/darts-caller/releases/download/${CALLER_VER}/darts-caller-${CALLER_VER}-${ARCH_NAME}.zip" -o darts-caller.zip
unzip darts-caller.zip -d darts-caller
rm darts-caller.zip

# Download darts-wled
WLED_VER=$(curl -sL "https://api.github.com/repos/lbormann/darts-wled/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
curl -sL "https://github.com/lbormann/darts-wled/releases/download/${WLED_VER}/darts-wled-${WLED_VER}-${ARCH_NAME}.zip" -o darts-wled.zip
unzip darts-wled.zip -d darts-wled
rm darts-wled.zip

# Create media directory for voice packs
mkdir -p media
```

## Configuration

### 1. Create Configuration File

```bash
cat > ~/darts-hub/config.env << 'EOF'
# Autodarts Credentials
AUTODARTS_EMAIL="your-email@example.com"
AUTODARTS_PASSWORD="your-password"
AUTODARTS_BOARD_ID="your-board-id-from-board-manager"

# WLED Endpoint (localhost = local wled-shim)
WLED_ENDPOINT="localhost"

# Caller Settings
CALLER_VOLUME="1.0"
CALL_EVERY_DART="1"

# LED Effect Settings
EFFECT_BRIGHTNESS="175"
EFFECT_DURATION="3"
IDLE_EFFECT="solid|blue"
GAME_WON_EFFECT="rainbow"
MATCH_WON_EFFECT="rainbow"
BUST_EFFECT="solid|red"
SCORE_180_EFFECT="rainbow"
SCORE_100_EFFECT="solid|green"
EOF
```

### 2. Get Your Board ID

1. Open Board Manager: `http://<pi-ip>:3180`
2. Go to Settings → Board Info
3. Copy the Board ID (UUID format)

### 3. Edit Configuration

```bash
nano ~/darts-hub/config.env
```

Fill in:
- `AUTODARTS_EMAIL`: Your autodarts.io email
- `AUTODARTS_PASSWORD`: Your password
- `AUTODARTS_BOARD_ID`: From Board Manager

## Systemd Services

### Create darts-caller Service

```bash
sudo tee /etc/systemd/system/darts-caller.service << 'EOF'
[Unit]
Description=Darts Caller - Voice announcements for autodarts
After=network-online.target autodarts.service
Wants=network-online.target

[Service]
Type=simple
User=autodarts
WorkingDirectory=/home/autodarts/darts-hub/darts-caller
EnvironmentFile=/home/autodarts/darts-hub/config.env
ExecStart=/home/autodarts/darts-hub/darts-caller/darts-caller \
    -U "${AUTODARTS_EMAIL}" \
    -P "${AUTODARTS_PASSWORD}" \
    -B "${AUTODARTS_BOARD_ID}" \
    -M "/home/autodarts/darts-hub/media" \
    -V "${CALLER_VOLUME}" \
    -E "${CALL_EVERY_DART}"
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
```

### Create darts-wled Service

```bash
sudo tee /etc/systemd/system/darts-wled.service << 'EOF'
[Unit]
Description=Darts WLED - LED control for autodarts
After=network-online.target darts-caller.service wled-shim.service
Wants=network-online.target

[Service]
Type=simple
User=autodarts
WorkingDirectory=/home/autodarts/darts-hub/darts-wled
EnvironmentFile=/home/autodarts/darts-hub/config.env
ExecStart=/home/autodarts/darts-hub/darts-wled/darts-wled \
    -WEPS "${WLED_ENDPOINT}" \
    -BRI "${EFFECT_BRIGHTNESS}" \
    -DU "${EFFECT_DURATION}" \
    -IDE "${IDLE_EFFECT}" \
    -G "${GAME_WON_EFFECT}" \
    -M "${MATCH_WON_EFFECT}" \
    -B "${BUST_EFFECT}" \
    -S180 "${SCORE_180_EFFECT}" \
    -A10 "${SCORE_100_EFFECT}" \
    -A11 "${SCORE_100_EFFECT}" \
    -A12 "${SCORE_100_EFFECT}"
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
```

### Enable and Start Services

```bash
sudo systemctl daemon-reload
sudo systemctl enable darts-caller darts-wled
sudo systemctl start darts-caller darts-wled
```

## Verification

### Check All Services

```bash
# All autodarts-related services
sudo systemctl status autodarts
sudo systemctl status wled-shim
sudo systemctl status darts-caller
sudo systemctl status darts-wled
```

### Test WLED Shim

```bash
# Should return device info
curl http://localhost/json/info

# Test LED effect
curl -X POST http://localhost/json/state \
  -H "Content-Type: application/json" \
  -d '{"seg":{"fx":9}}'
```

### View Logs

```bash
# darts-caller logs
sudo journalctl -u darts-caller -f

# darts-wled logs
sudo journalctl -u darts-wled -f

# All logs combined
sudo journalctl -u autodarts -u wled-shim -u darts-caller -u darts-wled -f
```

## LED Effect Configuration

### Available Effects (WLED Shim)

| ID | Name | Example Usage |
|----|------|---------------|
| 0 | Solid | `"solid\|red"` or `"solid\|#FF0000"` |
| 1 | Blink | `"blink"` |
| 9 | Rainbow | `"rainbow"` |
| 10 | Scan | `"scan"` |
| 20 | Sparkle | `"sparkle"` |
| 23 | Strobe | `"strobe"` |
| 28 | Chase | `"chase"` |
| 42 | Fire Flicker | `"fire flicker"` |

### Color Names

Supported color names: `red`, `green`, `blue`, `white`, `yellow`, `cyan`, `magenta`, `orange`, `purple`, `pink`, `lightgoldenrodyellow`, etc.

Or use hex: `#FF0000` for red, `#00FF00` for green, etc.

### Event Triggers

| Flag | Event | Example |
|------|-------|---------|
| `-IDE` | Idle (waiting) | `-IDE "solid\|blue"` |
| `-G` | Game won | `-G "rainbow"` |
| `-M` | Match won | `-M "rainbow"` |
| `-B` | Bust | `-B "solid\|red"` |
| `-S180` | Score 180 | `-S180 "rainbow"` |
| `-S{n}` | Score n | `-S100 "solid\|green"` |
| `-A{n}` | Score area | `-A12 "solid\|green"` (140-180) |
| `-DS{n}` | Single dart n | `-DS20 "blink"` |

### Score Areas

| Area | Score Range |
|------|-------------|
| A1 | 0-9 |
| A2 | 10-19 |
| A3 | 20-29 |
| A4 | 30-39 |
| A5 | 40-49 |
| A6 | 50-59 |
| A7 | 60-79 |
| A8 | 80-99 |
| A9 | 100-119 |
| A10 | 120-139 |
| A11 | 140-159 |
| A12 | 160-180 |

## Troubleshooting

### darts-caller won't connect

1. Check credentials in `config.env`
2. Ensure 2FA is disabled on autodarts.io account
3. Verify Board ID is correct
4. Check network connectivity: `ping autodarts.io`

### darts-wled not triggering effects

1. Verify darts-caller is running and connected
2. Check WLED endpoint: `curl http://localhost/json`
3. Verify wled-shim service is running
4. Check logs: `journalctl -u darts-wled -e`

### LEDs not responding

1. Test WLED shim directly:
   ```bash
   curl -X POST http://localhost/json/state \
     -H "Content-Type: application/json" \
     -d '{"on":true,"seg":{"col":[[255,0,0]]}}'
   ```
2. Check GPIO wiring (Pin 19 for data)
3. Verify power to LED strip

### Services won't start

1. Check configuration file exists: `ls -la ~/darts-hub/config.env`
2. Verify executable permissions: `ls -la ~/darts-hub/*/`
3. Check service file syntax: `systemctl cat darts-caller`
4. Check logs: `journalctl -u darts-caller -e`

## File Locations

| File | Path |
|------|------|
| darts-caller binary | `~/darts-hub/darts-caller/darts-caller` |
| darts-wled binary | `~/darts-hub/darts-wled/darts-wled` |
| Configuration | `~/darts-hub/config.env` |
| Voice packs | `~/darts-hub/media/` |
| darts-caller service | `/etc/systemd/system/darts-caller.service` |
| darts-wled service | `/etc/systemd/system/darts-wled.service` |

## Complete Service Chain

Start order (dependencies):
```
1. network-online.target
2. autodarts.service (detection)
3. wled-shim.service (LED API)
4. darts-caller.service (game events)
5. darts-wled.service (LED triggers)
```

Stop in reverse order when shutting down.

---

## Known Issues & Solutions (Lessons Learned)

### 1. WebSocket 404 Error

**Problem:** darts-wled fails to connect with `WS-Error ws://localhost/ws failed: Handshake status 404`

**Cause:** Uvicorn (wled-shim) needs websockets library for WebSocket support.

**Solution:**
```bash
sudo apt install python3-websockets
sudo systemctl restart wled-shim
```

### 2. Rainbow Effect Not Working

**Problem:** Match-won/game-won triggers but LEDs don't show rainbow.

**Cause:** darts-wled sends `fx: 2` for rainbow, but wled-shim only had rainbow at `fx: 9`.

**Solution:** wled-shim must handle both effect IDs:
```python
elif self.fx in (2, 9):  # Rainbow - handle both IDs
```

### 3. Effect Names Case Sensitivity

**Problem:** Effects don't trigger, logs show effect parsing errors.

**Cause:** darts-wled expects lowercase effect names (`solid`, `rainbow`), not capitalized.

**Solution:** wled-shim must return lowercase effect names in `/json/eff`:
```json
["solid", "blink", "rainbow", "scan", "sparkle", "strobe", "chase", "fire flicker"]
```

### 4. Color Names Not Recognized

**Problem:** Logs show `KeyError: 'gold'` or similar color errors.

**Cause:** Some color names aren't in darts-wled's color dictionary.

**Solution:** Use standard CSS color names or hex values:
- `orange` instead of `gold`
- `#FFA500` for explicit orange
- `green`, `red`, `blue` work reliably

### 5. Camera FPS Drops with LEDs

**Problem:** autodarts cameras drop from 30fps to ~11fps when LEDs are active.

**Causes:**
- LED brightness affecting camera exposure
- Color changes being detected as board activity
- USB bandwidth (cameras are USB 2.0)

**Solutions:**
- Lower LED brightness: `-BRI 80` instead of `-BRI 175`
- Avoid strobe/fast-flashing effects
- Ensure cameras are on separate USB controllers

### 6. False Takeout Events

**Problem:** Takeout triggers when LEDs change color (especially rainbow).

**Cause:** Camera detects LED color changes as board activity.

**Solutions:**
- Lower brightness significantly
- Use slower, less dramatic effects
- Consider LED placement (not pointing at board)

### 7. Effects Interrupted by Takeout

**Problem:** Match-won rainbow plays for only 1-2 seconds before takeout interrupts.

**Cause:** User pulls darts quickly, `-DU 3` (3 second duration) expires.

**Solutions:**
- Increase duration: `-DU 5` or `-DU 10`
- Accept this as normal behavior (takeout is legitimate event)

---

## Recommended Configuration

Based on testing, this configuration provides good balance:

```bash
#!/bin/bash
# /home/autodarts/darts-hub/darts-wled/start-wled.sh

exec /home/autodarts/darts-hub/darts-wled/darts-wled \
    -WEPS localhost \
    -BRI 80 \                 # Low brightness for camera stability
    -DU 5 \                   # 5 second effect duration
    -IDE 'solid|green' \      # Green = ready to throw
    -TOE 'solid|orange' \     # Orange = pulling darts
    -HFO 100 \                # High finish threshold
    -HF 'chase|orange' \      # High finish effect
    -G rainbow \              # Game won
    -M rainbow \              # Match won
    -B 'solid|red' \          # Bust
    -S180 rainbow \           # 180!
    -S140 'chase|green' \     # 140+
    -S100 'solid|green' \     # Ton
    -OFF 1                    # Turn off after game ends
```

Make executable and use in systemd service:
```bash
chmod +x /home/autodarts/darts-hub/darts-wled/start-wled.sh
```

Service file:
```ini
[Service]
ExecStart=/home/autodarts/darts-hub/darts-wled/start-wled.sh
```
