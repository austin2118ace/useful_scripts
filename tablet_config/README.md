# GNOME Wayland Virtual Tablet Monitor Mapper (`tablet-setup.sh`)

## Why This Exists

Tools like [`lemonxah/drawing_tablet`](https://github.com/lemonxah/drawing_tablet) and **Weylus** turn an Android tablet (e.g., a Samsung Galaxy Tab with S Pen) into a drawing tablet on Linux by creating a virtual `uinput` stylus device.

On **GNOME Wayland** with multiple monitors, this runs into two common issues:
1. By default, GNOME maps the virtual tablet across **all monitors combined** instead of just the single monitor you're drawing on.
2. Because GNOME's **Settings → Wacom Tablet** panel only displays devices recognized by `libwacom`, virtual `uinput` tablets don't appear in the GUI at all.

`tablet-setup.sh` solves this by letting you pick your virtual tablet and target monitor interactively, applying the required GNOME `gsettings` rules, optionally adjusting active-area scaling, and backing up your original settings so everything can be reverted cleanly.

---

## Key Features

- **Device & monitor selection:** Detects active tablet/stylus devices from `/proc/bus/input/devices` and monitors from `~/.config/monitors.xml`.
- **Single-monitor locking & 1:1 alignment:** Restricts stylus input to one display with full-surface, 1:1 pen-to-cursor tracking (ideal when mirroring your screen onto the tablet).
- **Optional deadzone scaling:** Lets you shrink the active drawing area by a percentage per edge for less hand travel (useful in screenless mode) and toggle aspect-ratio locking.
- **Safe backup & revert:** Saves your original GNOME tablet settings before making changes so you can restore everything at any time with `--revert`.

---

## Quick Usage

```bash
chmod +x tablet-setup.sh

# Start your virtual tablet server first, then run:
./tablet-setup.sh

# Restore your original GNOME settings at any time:
./tablet-setup.sh --revert
```

---

## What Each `gsettings` Command Does

All commands target GNOME's per-device tablet schema:

```text
org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/<VENDOR:PRODUCT>/
```

Where `<VENDOR:PRODUCT>` is the 4-digit lowercase hex ID from `/proc/bus/input/devices` (for example, `056a:0302`).

### 1. Restrict input to a single monitor (`output`)
```bash
gsettings set org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/VENDOR:PRODUCT/ \
  output "['MONITOR_VENDOR', 'MONITOR_PRODUCT', 'MONITOR_SERIAL']"
```
Binds the tablet to one specific display instead of spanning the entire multi-monitor desktop. The three strings come from the `<vendor>`, `<product>`, and `<serial>` fields in `~/.config/monitors.xml`.

### 2. Use absolute positioning (`mapping`)
```bash
gsettings set org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/VENDOR:PRODUCT/ \
  mapping 'absolute'
```
Maps each point on the tablet surface to the corresponding point on the target monitor (rather than `relative`, which behaves like a mouse/trackpad).

### 3. Configure the active drawing area / deadzone (`area`)
```bash
# Full tablet surface (1:1 alignment for mirrored screens)
gsettings set org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/VENDOR:PRODUCT/ \
  area "[0.0, 0.0, 0.0, 0.0]"

# Example: 15% deadzone trimmed from each edge (center 70% active)
gsettings set org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/VENDOR:PRODUCT/ \
  area "[0.15, 0.15, 0.15, 0.15]"
```
Defines dead-zone margins as `[left, right, top, bottom]` fractions (`0.0` to `1.0`).
- Use `[0.0, 0.0, 0.0, 0.0]` when **mirroring** your screen onto the tablet so the cursor stays directly under the pen tip.
- Use non-zero values (e.g., `0.15` or `0.25`) in **screenless** mode to reduce hand movement across the tablet.

### 4. Control aspect-ratio cropping (`keep-aspect`)
```bash
gsettings set org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/VENDOR:PRODUCT/ \
  keep-aspect false
```
Controls whether GNOME crops the tablet's input area to match the monitor's aspect ratio.
- **`false` (default in this script):** Prevents vertical cursor offsets caused by mismatches between GNOME's aspect cropping and the tablet app's video letterboxing (e.g., a 16:9 monitor on a 16:10 tablet).
- **`true`:** Useful in screenless mode if you want circles drawn on the tablet to stay strictly proportional on a monitor with a different aspect ratio.

### 5. Revert to GNOME defaults (`reset`)
```bash
gsettings reset org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/VENDOR:PRODUCT/ output
gsettings reset org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/VENDOR:PRODUCT/ mapping
gsettings reset org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/VENDOR:PRODUCT/ area
gsettings reset org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/VENDOR:PRODUCT/ keep-aspect
```
Clears the custom overrides and returns the device to GNOME's default behavior.


##

Gemini Neon was utilized in the development of this script and documentation. All content was reviewed and mistakes are my own :)