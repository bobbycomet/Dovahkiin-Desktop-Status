#!/bin/bash
# skyrim_weather.sh - Enhanced for your Conky

# ================== CONFIGURE YOUR LOCATION HERE ==================
# For U.S. cities:      City+State     (example: Cincinnati+OH)
# For other countries:  City           (example: London, Paris, Tokyo)
# Use + instead of spaces (e.g., New+York+NY)

LOCATION="Your+Location"     # ← CHANGE THIS TO YOUR LOCATION
# ================================================================
raw_weather=$(curl -fsS --max-time 3 "wttr.in/${LOCATION}?format=%C" \
    | tr '[:upper:]' '[:lower:]' \
    | xargs)

if [[ -z "$raw_weather" ]]; then
    echo "Alduin's Mist"
    exit 0
fi

case "$raw_weather" in
    *clear*|*sunny*)
        echo "Clear Skies"
        ;;
    *partly*cloudy*|*mostly*cloudy*|*mostly*sunny*)
        echo "Whiterun Skies"
        ;;
    *overcast*)
        echo "Overcast Plains"
        ;;
    *cloud*)
        echo "Cloud District"
        ;;
    *mist*|*fog*|*haze*)
        echo "Alduin's Mist"
        ;;
    *freezing*fog*)
        echo "Frozen Veil"
        ;;
    *wind*|*breez*|*gale*)
        echo "Kyne's Breath"
        ;;
    *light*rain*|*drizzle*)
        echo "Light Tears of Mara"
        ;;
    *patchy*rain*|*shower*)
        echo "Passing Showers"
        ;;
    *rain*)
        echo "Tears of Mara"
        ;;
    *heavy*rain*)
        echo "Mara's Sorrow"
        ;;
    *thunder*|*storm*)
        echo "Thundering Thuum"
        ;;
    *blizzard*|*heavy*snow*)
        echo "Breath of the World-Eater"
        ;;
    *snow*|*sleet*|*ice*)
        echo "Winterhold Snow"
        ;;
    *frost*)
        echo "Frostfall"
        ;;
    *smoke*|*ash*)
        echo "Solstheim Ashfall"
        ;;
    *dust*|*sand*)
        echo "Red Mountain Winds"
        ;;
    *hot*)
        echo "Redguard Sun"
        ;;
    *cold*)
        echo "The Pale"
        ;;
    *)
        echo "Skyrim Mists"
        ;;
esac
