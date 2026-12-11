#!/usr/bin/env bash
set -uo pipefail

# ================= CONFIGURATION =================
# TV display settings (VIZIO P659-G1 on HDMI-1)
TV_MODE="1920x1080@119.879"
TV_SCALE="1.0"
TV_COLOR_MODE="sdr-native"   # options: default, sdr-native, bt2100
TV_RGB_RANGE="limited"       # options: auto, full, limited

# GPU audio card and profile for VIZIO P659-G1 (hdmi-output-2)
GPU_AUDIO_CARD="alsa_card.pci-0000_01_00.1"
TV_AUDIO_PROFILE="output:hdmi-stereo-extra2"
TV_AUDIO_SINK="alsa_output.pci-0000_01_00.1.hdmi-stereo-extra2"

# Leave empty to automatically restore whichever audio device was active before.
DESKTOP_AUDIO_SINK=""

# Native (RPM Fusion) Steam:
STEAM_CMD=(steam)
# If using Flatpak Steam, comment the line above and uncomment below:
# STEAM_CMD=(flatpak run com.valvesoftware.Steam)
# =================================================

for cmd in gdctl gnome-session-inhibit pactl; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Error: '$cmd' not found." >&2
        exit 1
    fi
done

SWITCHED=0
PREV_SINK="$(pactl get-default-sink 2>/dev/null || true)"
PREV_GPU_PROFILE="$(pactl list cards 2>/dev/null \
    | awk -v card="Name: $GPU_AUDIO_CARD" '$0 ~ card, /^Card #/' \
    | sed -n 's/^[[:space:]]*Active Profile:[[:space:]]*//p' \
    | head -n1)"

switch_to_tv() {
    # Omitting --persistent applies silently with no "Keep Changes?" dialog
    gdctl set --layout-mode logical \
        --logical-monitor --primary --x 0 --y 0 --scale "$TV_SCALE" \
            --monitor HDMI-1 --mode "$TV_MODE" \
            --color-mode "$TV_COLOR_MODE" --rgb-range "$TV_RGB_RANGE"
}

restore_desktop() {
    # Restores your 3 PC monitors (and disables HDMI-1).
    # To keep HDMI-1 enabled at (7280, 0), add `\` to DP-2 and uncomment HDMI-1 below.
    gdctl set --layout-mode logical \
        --logical-monitor --primary --x 0 --y 0 --scale 1.0 \
            --monitor DP-1 --mode 3440x1440@60.001 \
        --logical-monitor --x 3440 --y 0 --scale 1.0 \
            --monitor DP-3 --mode 1920x1080@60.000 \
        --logical-monitor --x 5360 --y 0 --scale 1.0 \
            --monitor DP-2 --mode 1920x1080@60.000
        # --logical-monitor --x 7280 --y 0 --scale 1.0 \
        #     --monitor HDMI-1 --mode "$TV_MODE"
}

switch_audio() {
    local target_sink="$1"
    local card="${2:-}"
    local profile="${3:-}"

    if [[ -n "$card" && -n "$profile" ]]; then
        pactl set-card-profile "$card" "$profile" 2>/dev/null || true
    fi

    [[ -z "$target_sink" ]] && return 0

    local tries=0
    while ! pactl list short sinks 2>/dev/null | awk '{print $2}' | grep -Fxq "$target_sink"; do
        if (( tries >= 10 )); then
            echo "Warning: Audio sink '$target_sink' not found." >&2
            return 1
        fi
        sleep 0.5
        if [[ -n "$card" && -n "$profile" ]]; then
            pactl set-card-profile "$card" "$profile" 2>/dev/null || true
        fi
        ((tries++))
    done

    pactl set-default-sink "$target_sink" || return 1
    pactl set-sink-mute "$target_sink" 0 2>/dev/null || true
    while read -r stream_id; do
        [[ -n "$stream_id" ]] && pactl move-sink-input "$stream_id" "$target_sink" 2>/dev/null || true
    done < <(pactl list short sink-inputs 2>/dev/null | awk '{print $1}')
}

cleanup() {
    if [[ "$SWITCHED" -eq 1 ]]; then
        echo "Restoring desktop displays..."
        restore_desktop || true
        echo "Restoring desktop audio..."
        switch_audio "${DESKTOP_AUDIO_SINK:-$PREV_SINK}" "$GPU_AUDIO_CARD" "$PREV_GPU_PROFILE" || true
    fi
}
trap cleanup EXIT

# Close any background desktop Steam so this script owns the session until you exit Steam
if pgrep -x steam >/dev/null 2>&1; then
    echo "Closing existing Steam instance..."
    "${STEAM_CMD[@]}" -shutdown >/dev/null 2>&1 || true
    for _ in {1..15}; do
        pgrep -x steam >/dev/null 2>&1 || break
        sleep 1
    done
fi

echo "Disabling PC monitors and switching to TV (HDMI-1 @ $TV_MODE, $TV_COLOR_MODE, $TV_RGB_RANGE)..."
if ! switch_to_tv; then
    echo "Failed to switch to TV. Check supported modes/options with: gdctl show --modes | grep -A 30 HDMI-1" >&2
    exit 1
fi
SWITCHED=1

echo "Switching audio to TV ($TV_AUDIO_SINK)..."
switch_audio "$TV_AUDIO_SINK" "$GPU_AUDIO_CARD" "$TV_AUDIO_PROFILE" || true

echo "Launching Steam Big Picture Mode (use Power -> Exit Steam to restore PC monitors)..."
gnome-session-inhibit --inhibit idle:suspend --reason "Steam Big Picture" \
    "${STEAM_CMD[@]}" -bigpicture

# Wait in case Steam restarted itself or a game is still shutting down
while pgrep -x steam >/dev/null 2>&1 || pgrep -f "SteamLaunch AppId=" >/dev/null 2>&1; do
    sleep 1
done

echo "Steam exited."