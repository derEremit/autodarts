# Autodarts Raspberry Pi 5 Setup

Minimal setup for Raspberry Pi 5 with autodarts detection daemon and optional HDMI kiosk mode.

**Tested on:** Raspberry Pi 5, Raspberry Pi OS Lite (Debian Trixie), January 2026

## Requirements

- Raspberry Pi 5 (4GB+)
- MicroSD card (16GB+ recommended)
- USB cameras for dart detection
- (Optional) HDMI display for kiosk mode

## Step 1: Flash Raspberry Pi OS Lite

1. Download [Raspberry Pi Imager](https://www.raspberrypi.com/software/)

2. Insert your SD card and open Raspberry Pi Imager

3. Select:
   - **Device**: Raspberry Pi 5
   - **OS**: Raspberry Pi OS (other) → **Raspberry Pi OS Lite (64-bit)**
   - **Storage**: Your SD card

4. Click the gear icon (⚙️) for advanced options:
   - ✅ Set hostname: `autodarts`
   - ✅ Enable SSH (use password or key)
   - ✅ Set username and password
   - ✅ Configure WiFi (if not using ethernet)
   - ✅ Set locale/timezone

5. Write the image to SD card

## Step 2: First Boot

1. Insert SD card into Pi 5 and power on
2. Wait for first boot to complete (~2 minutes)
3. SSH into the Pi:
   ```bash
   ssh <username>@autodarts.local
   ```

## Step 3: Run Setup Scripts

### 3a. Main Autodarts Setup

```bash
# Download and run setup script
curl -sL https://raw.githubusercontent.com/derEremit/autodarts/main/setup/scripts/setup-autodarts.sh -o setup-autodarts.sh

# Or copy from your computer:
# scp scripts/setup-autodarts.sh <user>@autodarts.local:~/

chmod +x setup-autodarts.sh
sudo ./setup-autodarts.sh
```

The script will:
- Update the system
- Install autodarts detection engine
- Install cage + chromium for kiosk mode
- Configure HDMI hotplug detection
- Enable all services

### 3b. USB/Camera Tweaks (Recommended)

Apply optimizations for stable multi-camera operation:

```bash
curl -sL https://raw.githubusercontent.com/derEremit/autodarts/main/setup/scripts/setup-camera-tweaks.sh -o setup-camera-tweaks.sh
chmod +x setup-camera-tweaks.sh
sudo ./setup-camera-tweaks.sh
```

This script applies:
- USB autosuspend disabled (prevents camera sleep)
- USBFS memory increased to 256MB (better bandwidth)
- UVC bandwidth quirk for direct-connected cameras
- USB power-on service
- Camera FPS fix service (workaround for FPS drop bug)
- `auto_distortion=false` in autodarts config

**Reboot required after running.**

### 3c. Darts Extensions (Optional)

Install voice announcements and LED effects:

```bash
curl -sL https://raw.githubusercontent.com/derEremit/autodarts/main/setup/scripts/setup-darts-extensions.sh -o setup-darts-extensions.sh
chmod +x setup-darts-extensions.sh
sudo ./setup-darts-extensions.sh
```

## Step 4: Configure Autodarts

After setup (or reboot), configure autodarts via the web interface:

1. Open `http://<hostname>.local:3180` in a browser (e.g., `http://autodarts.local:3180`)
2. Or use the IP address directly: `http://192.168.x.x:3180`
3. Follow the autodarts setup wizard to claim your board
4. Configure your cameras

The autodarts service will show "Claim your board" status until configured.

## Usage

### Check Services

```bash
# Autodarts detection status
systemctl status autodarts

# Kiosk status (only active when HDMI connected)
systemctl status autodarts-kiosk

# View logs
journalctl -u autodarts -f
```

### Manual Kiosk Control

```bash
# Force start kiosk
sudo systemctl start autodarts-kiosk

# Force stop kiosk
sudo systemctl stop autodarts-kiosk
```

### Update Autodarts

```bash
# Re-run the official installer
bash <(curl -sL get.autodarts.io)
```

## How HDMI Kiosk Works

1. **udev rule** detects HDMI connect/disconnect events
2. **Timer** checks HDMI status every 30 seconds (backup)
3. When HDMI connected → starts `cage` (Wayland compositor) with Chromium in kiosk mode
4. When HDMI disconnected → stops kiosk, frees resources

The kiosk opens `https://play.autodarts.io` fullscreen.

## Troubleshooting

### Cameras not detected
```bash
# Check if cameras are visible
v4l2-ctl --list-devices

# Check permissions
ls -la /dev/video*

# Ensure user is in video group
groups
```

### FPS drops (cameras show ~10 FPS instead of 30)
```bash
# Verify USB tweaks applied
cat /sys/module/usbcore/parameters/autosuspend      # should be -1
cat /sys/module/usbcore/parameters/usbfs_memory_mb  # should be 256
cat /sys/module/uvcvideo/parameters/quirks          # should be 128

# Check services
systemctl status usb-power-on
systemctl status fix-autodarts-cameras

# Manual workaround: toggle FPS in config UI
# http://hostname:3180/config -> change FPS to 15, then back to 30
```

### Kiosk not starting
```bash
# Check HDMI status
cat /sys/class/drm/card*-HDMI-A-*/status

# Manual test
sudo /usr/local/bin/autodarts-hdmi-hotplug

# Check logs
journalctl -u autodarts-kiosk -e
```

### Network issues
```bash
# Check connectivity
ping autodarts.io

# Check service waiting for network
journalctl -u autodarts -e
```

## File Locations

| File | Purpose |
|------|---------|
| `/usr/local/bin/autodarts` | Detection binary |
| `/etc/systemd/system/autodarts.service` | Detection service |
| `/etc/systemd/system/autodarts-kiosk.service` | Kiosk service |
| `/usr/local/bin/autodarts-hdmi-hotplug` | HDMI detection script |
| `/etc/udev/rules.d/99-autodarts-hdmi.rules` | udev hotplug rule |
| `~/.config/autodarts/` | User configuration |
| `/etc/modprobe.d/usbcore.conf` | USB autosuspend/memory settings |
| `/etc/modprobe.d/uvcvideo.conf` | UVC bandwidth quirk |
| `/etc/systemd/system/usb-power-on.service` | USB power management |
| `/etc/systemd/system/fix-autodarts-cameras.service` | Camera FPS fix |
