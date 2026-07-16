#!/bin/bash
# skyrim_temp.sh
# Prints CPU temperature in whole degrees Celsius. Tries lm-sensors
# first (works on both Intel "Package id 0" and AMD "Tctl"/"Tdie"
# labels), then falls back to the generic thermal_zone sysfs node.

if command -v sensors &>/dev/null; then
  temp="$(sensors 2>/dev/null \
    | grep -m1 -E 'Package id 0|Tctl|Tdie|CPU Temperature' \
    | grep -oE '[0-9]+\.[0-9]+' \
    | head -n1)"
  if [[ -n "$temp" ]]; then
    printf "%.0f\n" "$temp"
    exit 0
  fi
fi

if [[ -f /sys/class/thermal/thermal_zone0/temp ]]; then
  raw="$(cat /sys/class/thermal/thermal_zone0/temp)"
  echo $((raw / 1000))
  exit 0
fi

echo "N/A"
