#!/usr/bin/env bash
set -euo pipefail

BACKUP_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/gnome-tablet-setup"
MONITORS_XML="$HOME/.config/monitors.xml"
KEYS=("output" "mapping" "area" "keep-aspect")

schema_path() {
    echo "org.gnome.desktop.peripherals.tablet:/org/gnome/desktop/peripherals/tablets/$1/"
}

dconf_path() {
    echo "/org/gnome/desktop/peripherals/tablets/$1"
}

save_backup() {
    local tablet_id="$1"
    local backup_file="$BACKUP_DIR/${tablet_id//:/_}.bak"
    mkdir -p "$BACKUP_DIR"

    if [[ -f "$backup_file" ]]; then
        echo "Existing backup found at $backup_file (keeping original state)."
        return
    fi

    local sp dp val
    sp="$(schema_path "$tablet_id")"
    dp="$(dconf_path "$tablet_id")"

    {
        echo "TABLET_ID=$tablet_id"
        for key in "${KEYS[@]}"; do
            if command -v dconf >/dev/null 2>&1; then
                val="$(dconf read "$dp/$key" 2>/dev/null || true)"
                if [[ -z "$val" ]]; then
                    echo "$key=__UNSET__"
                else
                    echo "$key=$val"
                fi
            else
                val="$(gsettings get "$sp" "$key")"
                echo "$key=$val"
            fi
        done
    } > "$backup_file"

    echo "Saved original settings to $backup_file"
}

revert_backup_file() {
    local backup_file="$1"
    local tablet_id="" key val sp

    while IFS='=' read -r key val; do
        if [[ "$key" == "TABLET_ID" ]]; then
            tablet_id="$val"
            sp="$(schema_path "$tablet_id")"
            continue
        fi
        if [[ "$val" == "__UNSET__" ]]; then
            gsettings reset "$sp" "$key"
        else
            gsettings set "$sp" "$key" "$val"
        fi
    done < "$backup_file"

    rm -f "$backup_file"
    echo "Reverted settings for tablet $tablet_id and removed backup."
}

revert_interactive() {
    if [[ ! -d "$BACKUP_DIR" ]] || ! compgen -G "$BACKUP_DIR/*.bak" >/dev/null; then
        echo "No saved backups found in $BACKUP_DIR."
        exit 1
    fi

    mapfile -t backups < <(ls -1 "$BACKUP_DIR"/*.bak)
    if [[ ${#backups[@]} -eq 1 ]]; then
        revert_backup_file "${backups[0]}"
        exit 0
    fi

    echo "Select a tablet backup to revert:"
    for i in "${!backups[@]}"; do
        local tid
        tid="$(head -n 1 "${backups[$i]}" | cut -d'=' -f2)"
        echo "  $((i + 1))) $tid (${backups[$i]})"
    done
    read -rp "Choice [1-${#backups[@]}]: " choice
    if ! [[ "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#backups[@]} )); then
        echo "Invalid selection."
        exit 1
    fi
    revert_backup_file "${backups[$((choice - 1))]}"
    exit 0
}

if [[ "${1:-}" == "--revert" || "${1:-}" == "-r" ]]; then
    revert_interactive
fi

# 1) List tablet devices from /proc/bus/input/devices
mapfile -t tablets < <(
    awk '
    BEGIN { RS=""; IGNORECASE=1 }
    /N: Name=.*(tablet|stylus|pen|wacom|drawing)/ {
        vendor=""; product=""; name=""
        if (match($0, /Vendor=([0-9a-fA-F]+)/, m)) vendor=tolower(m[1])
        if (match($0, /Product=([0-9a-fA-F]+)/, m)) product=tolower(m[1])
        if (match($0, /N: Name="([^"]+)"/, m)) name=m[1]
        if (vendor != "" && product != "") {
            id = vendor ":" product
            if (!(id in seen)) {
                seen[id] = 1
                print id "\t" name
            }
        }
    }
    ' /proc/bus/input/devices
)

if [[ ${#tablets[@]} -eq 0 ]]; then
    echo "No tablet/stylus devices found in /proc/bus/input/devices."
    echo "Make sure your drawing_tablet server is running and try again."
    exit 1
fi

echo "=== Select Tablet Device ==="
for i in "${!tablets[@]}"; do
    IFS=$'\t' read -r tid tname <<< "${tablets[$i]}"
    echo "  $((i + 1))) $tname [$tid]"
done

read -rp "Select tablet [1-${#tablets[@]}]: " t_choice
if ! [[ "$t_choice" =~ ^[0-9]+$ ]] || (( t_choice < 1 || t_choice > ${#tablets[@]} )); then
    echo "Invalid selection."
    exit 1
fi
IFS=$'\t' read -r TABLET_ID TABLET_NAME <<< "${tablets[$((t_choice - 1))]}"

# 2) List monitors from ~/.config/monitors.xml
if [[ ! -f "$MONITORS_XML" ]]; then
    echo "Could not find $MONITORS_XML. Adjust your display layout once in GNOME Settings to generate it."
    exit 1
fi

mapfile -t monitors < <(
    python3 - "$MONITORS_XML" <<'PY'
import sys, xml.etree.ElementTree as ET
tree = ET.parse(sys.argv[1])
seen = set()
for spec in tree.findall(".//monitorspec"):
    conn = (spec.findtext("connector") or "").strip()
    vend = (spec.findtext("vendor") or "").strip()
    prod = (spec.findtext("product") or "").strip()
    ser  = (spec.findtext("serial") or "").strip()
    key = (vend, prod, ser)
    if vend and key not in seen:
        seen.add(key)
        print(f"{conn}\t{vend}\t{prod}\t{ser}")
PY
)

if [[ ${#monitors[@]} -eq 0 ]]; then
    echo "No monitors found in $MONITORS_XML."
    exit 1
fi

echo ""
echo "=== Select Target Monitor ==="
for i in "${!monitors[@]}"; do
    IFS=$'\t' read -r mconn mvend mprod mser <<< "${monitors[$i]}"
    echo "  $((i + 1))) $mconn — $mvend | $mprod | $mser"
done

read -rp "Select monitor [1-${#monitors[@]}]: " m_choice
if ! [[ "$m_choice" =~ ^[0-9]+$ ]] || (( m_choice < 1 || m_choice > ${#monitors[@]} )); then
    echo "Invalid selection."
    exit 1
fi
IFS=$'\t' read -r MON_CONN MON_VENDOR MON_PRODUCT MON_SERIAL <<< "${monitors[$((m_choice - 1))]}"

# 5) Back up current settings before modifying anything
echo ""
save_backup "$TABLET_ID"

# 3) Apply monitor mapping, absolute mode, and 1:1 pen alignment defaults
SP="$(schema_path "$TABLET_ID")"
KEEP_ASPECT="false"
gsettings set "$SP" output "['$MON_VENDOR', '$MON_PRODUCT', '$MON_SERIAL']"
gsettings set "$SP" mapping 'absolute'
gsettings set "$SP" area "[0.0, 0.0, 0.0, 0.0]"
gsettings set "$SP" keep-aspect "$KEEP_ASPECT"
echo "Mapped '$TABLET_NAME' ($TABLET_ID) -> $MON_CONN ($MON_VENDOR $MON_PRODUCT)"
echo "Applied 1:1 alignment defaults: mapping=absolute, area=[0.0, 0.0, 0.0, 0.0], keep-aspect=false"

# 4) Optional deadzone scaling (for screenless use) & aspect-ratio toggle
echo ""
echo "=== Optional Deadzone Scaling ==="
echo "  0     = full tablet, 1:1 pen alignment (default — best for mirrored screen)"
echo "  1-45  = deadzone % trimmed per edge (best for screenless mode)"
echo "  a     = toggle keep-aspect (currently: $KEEP_ASPECT)"
echo "  r     = revert all changes"
echo "  q     = finish (or press Enter)"

while true; do
    read -rp "Deadzone % [0-45, a=aspect, r=revert, q=quit]: " pct
    case "$pct" in
        q|Q|"")
            echo "Done. Run '$0 --revert' anytime to restore your original settings."
            break
            ;;
        r|R)
            revert_backup_file "$BACKUP_DIR/${TABLET_ID//:/_}.bak"
            break
            ;;
        a|A)
            if [[ "$KEEP_ASPECT" == "true" ]]; then
                KEEP_ASPECT="false"
            else
                KEEP_ASPECT="true"
            fi
            gsettings set "$SP" keep-aspect "$KEEP_ASPECT"
            echo "Set keep-aspect=$KEEP_ASPECT."
            ;;
        *)
            if ! [[ "$pct" =~ ^[0-9]+([.][0-9]+)?$ ]] || ! LC_ALL=C awk -v p="$pct" 'BEGIN { exit !(p >= 0 && p <= 45) }'; then
                echo "Please enter a number between 0 and 45, 'a', 'r', or 'q'."
                continue
            fi
            margin="$(LC_ALL=C awk -v p="$pct" 'BEGIN { printf "%.4f", p / 100 }')"
            gsettings set "$SP" area "[$margin, $margin, $margin, $margin]"
            if LC_ALL=C awk -v p="$pct" 'BEGIN { exit !(p == 0) }'; then
                KEEP_ASPECT="false"
                gsettings set "$SP" keep-aspect false
            fi
            echo "Applied area=[$margin, $margin, $margin, $margin], keep-aspect=$KEEP_ASPECT."
            ;;
    esac
done