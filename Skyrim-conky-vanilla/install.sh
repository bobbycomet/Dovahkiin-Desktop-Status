#!/bin/bash
# install.sh
# One-time setup helper for this theme version: installs all three
# fonts it uses -- the stock Futura Condensed Light plus the enhanced
# Balgruf Italic and Dovahkiin Bold pair -- for fontconfig, and drops a
# commented-out location.conf template in ~/.conky/ (the weather script
# only reads it if it exists -- leaving LOCATION blank, or not creating
# the file at all, means skyrim_weather.sh falls back to IP-based
# auto-location).
#
# Expects all three .ttf files sitting in a fonts/ folder next to this
# script (Futura_Condensed_Light.ttf, plus whatever Balgruf/Dovahkiin
# files you have) -- every .ttf in that folder gets installed, stock
# and enhanced alike, since skyrim_anim.lua decides at load time which
# one to actually use.
#
# This does NOT copy the theme itself into ~/.config/conky/ -- copy (or
# symlink) this whole folder's contents there yourself, e.g.:
#   mkdir -p ~/.config/conky
#   cp -r lua scripts images ~/.config/conky/
#   cp conky.conf ~/.config/conky/
set -e

FONTS_SRC="$(dirname "$0")/fonts"
if [[ ! -d "$FONTS_SRC" ]] || [[ -z "$(ls -A "$FONTS_SRC"/*.ttf 2>/dev/null)" ]]; then
  echo "No .ttf files found in $FONTS_SRC -- expected Futura_Condensed_Light.ttf" >&2
  echo "plus the Balgruf/Dovahkiin files there before running this script." >&2
  exit 1
fi

echo "Installing fonts (Futura Condensed Light, Balgruf Italic, Dovahkiin Bold)..."
mkdir -p "$HOME/.local/share/fonts"
cp "$FONTS_SRC/"*.ttf "$HOME/.local/share/fonts/"
fc-cache -f "$HOME/.local/share/fonts" >/dev/null
echo "Fonts installed. Verify with: fc-list | grep -i -E 'futura condensed|balgruf|dovahkiin'"

echo
mkdir -p "$HOME/.conky"
LOC_CONF="$HOME/.conky/location.conf"
if [[ -f "$LOC_CONF" ]]; then
  echo "$LOC_CONF already exists -- leaving it alone."
else
  cat > "$LOC_CONF" << 'EOF'
# ~/.conky/location.conf
# Used by skyrim_weather.sh. Uncomment and set LOCATION to a city (or
# City+State for the US, with + instead of spaces) to pin your weather
# location, e.g.:
#   LOCATION="Henderson+KY"
#   LOCATION="London"
#
# Leave LOCATION unset/blank (or delete this file) to fall back to
# wttr.in's own IP-based auto-location -- no manual setup required.
LOCATION=""
EOF
  echo "Created $LOC_CONF (edit it to set your location, or leave it blank for IP auto-detect)."
fi

echo
echo "Done. Reload conky (or run 'conky -c ~/.config/conky/conky.conf' from a"
echo "terminal) to see the new TOTAL_HEIGHT it logs, and confirm it still"
echo "matches conky.conf's minimum_height/maximum_height." 
