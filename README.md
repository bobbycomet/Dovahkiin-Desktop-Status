# Dovahkiin Desktop Status – A Skyrim Conky Theme

<img width="1920" height="1080" alt="Screenshot_20260716_090750" src="https://github.com/user-attachments/assets/60e060ea-5622-4a3f-b4a8-baf286001d3b" />

If you just want to use it without the tech talk, put the files in `home/.config/conky`, the font goes in `home/.fonts`, and in the terminal, use:

```
conky -c ~/.config/conky/conky.conf &gt; /dev/null 2&gt;&amp;1 &amp; disown
```

A Skyrim-inspired Conky theme that recreates the look of Skyrim's status interface using authentic game-style artwork. Health, Magicka, Stamina, Carry Weight, and system statistics are presented inside a custom journal-style panel with animated status bars, pulsing visual effects, weather integration, and Skyrim-inspired typography.

Unlike traditional Conky themes that mix Conky's text renderer with Lua graphics, this theme renders everything—backgrounds, text, icons, bars, and effects—through a single Lua/Cairo renderer for pixel-perfect alignment across all systems.

## Fully Lua-rendered interface

Every visible element is drawn by lua/skyrim_anim.lua through Conky's lua_draw_hook_post. The conky.text section is intentionally left almost empty.

Earlier versions relied on Conky's built-in text renderer for labels while Lua drew the graphics underneath. In practice, that proved unreliable because Conky's line spacing depends on the exact font that Fontconfig resolves. If the requested font wasn't available, Cairo would silently substitute another font with different metrics, causing labels and graphics to drift out of alignment.

Rendering the entire interface from one Lua script eliminates that problem. Background artwork, icons, text, bars, and animations all share the same coordinate system, ensuring every element stays aligned regardless of font substitution or platform differences.

## Assets included

The theme includes the following resources:

`images/quest_journal_card.png` — Skyrim-style journal frame used as the widget background. The original 8000×4576 image has been resized to 2000×1144 to reduce memory usage while preserving visual quality.
`images/weapon_enchantment_charge.png` — Weapon enchantment bar texture used for Health, Magicka, Stamina, Carry Weight, and Potions Remaining.
`images/arrows_selected.png` — Arrow icon displayed beside secondary statistics.
`images/dragon_lair.png` — Dragon emblem displayed beneath the date and time.
`fonts/Futura_Condensed_Light.ttf` — Font used throughout the interface.

 Get the full UI art from the Nexus mod author SanneARBY Skyrim UI Elements PNG Resources [HERE](https://www.nexusmods.com/skyrimspecialedition/mods/82169?tab=description)

## Dependencies

* **Conky** — `conky-all` on Debian/Ubuntu-based systems. This build includes Lua and Cairo support, which this theme is now built entirely around; the plain `conky` package on some distros is built without Lua bindings, in which case `lua_load` will fail on startup.
* **lm-sensors** (optional, recommended) for Body Temp. Run `sudo sensors-detect` once after installing if you haven't already. Without it, the temperature script falls back to the generic `thermal_zone0` sysfs reading.

## Installation

1. **Extract the archive** somewhere temporary.
2. **Create the conky config directories and move things into place:**
   ```
   mkdir -p ~/.config/conky
   ```
3. **Install the Futura Condensed Light font:**
   ```
   mkdir -p ~/.local/share/fonts
   mv /path/to/extracted/fonts/Futura_Condensed_Light.ttf ~/.local/share/fonts/
   fc-cache -f
   ```
   Confirm it's actually found before relying on it:
   ```
   fc-list | grep -i "futura condensed light"
   ```
   If that prints nothing, fontconfig can't see it; double-check it landed in `/.local/share/fonts/` (or install it system-wide via `/usr/local/share/fonts/` instead) and re-run `fc-cache -f`. Cairo will silently fall back to a default font if it can't find this one; text will still render and stay correctly positioned; it just won't look like Futura Condensed until fontconfig can actually resolve it.
4. **(Optional) Install lm-sensors** for real CPU temperature readings, per the Dependencies section above.
5. Edit weather location `/home/user/.config/conky/scripts/skyrim_weather.sh`, edit this line LOCATION="City+State(ST)" 

For U.S. cities: City+State (example: Cincinnati+OH)
For other countries: City (example: London, Paris, Tokyo)
Use + instead of spaces (e.g., New+York+NY)

## Running the Theme

```
conky -c ~/.config/conky/conky.conf & disown
```

The `& disown` keeps Conky running after you close the terminal. The first time you run it, do it in a plain terminal (without `& disown`) so you can see its startup log — `lua/skyrim_anim.lua` prints a line like:

```
[skyrim_anim] WINDOW_W=460 TOTAL_HEIGHT=891 (must match conky.conf's minimum_width/minimum_height and maximum_width/maximum_height)
```

`conky.conf` already ships with matching values, so you shouldn't need to touch this unless you change a layout constant in the Lua file (see Tuning below) — but it's worth knowing this line exists and what it means.

## Autostart (Optional)

For KDE Plasma on Kubuntu:

1. Go to **System Settings**.
2. Navigate to **Startup and Shutdown → Autostart**.
3. Click **Add Application**.
4. Enter `/.config/conky/conky.conf` as the application to run (you may need to use the browse feature).
5. Click **OK**.

## How the artwork is used

**Background card** — `quest_journal_card.png` is a wide (aspect ~1.75) card frame: an ornate header strip with cut corners at the top, a plain straight-sided box in the middle, and knot-decorated corners at the bottom. Stretching that whole image to fit our tall, narrow widget would badly distort the diagonal cuts and corner knots, so it's drawn in three slices instead:
  * The **top band** (header strip) and **bottom band** (corner decorations) are each scaled uniformly, by the same factor horizontally and vertically, so their angles and knotwork never skew;
  * A thin strip from the **plain middle section** is stretched vertically only to fill whatever space is left between the top and bottom bands. That's safe because that part of the source art is just straight vertical lines over a flat fill; stretching it vertically doesn't visibly distort anything.

`CARD_TOP_FRAC` and `CARD_BOTTOM_FRAC` define the boundaries between the card's decorative header, stretchable center, and decorative footer. These values were calibrated specifically for `quest_journal_card.png`. If you replace the background artwork, these constants should be adjusted to match the new image.

**Bar texture** — `weapon_enchantment_charge.png` (Skyrim's weapon-charge bar graphic) is used for Health, Magicka, Stamina, Carry Weight, and Potions Remaining. Each bar is drawn twice: once full-width and darkened as the "empty track," then again clipped to the current value's width and tinted with that stat's color. The tinting works by drawing the texture to get its shape/alpha, then compositing a flat color through it (`CAIRO_OPERATOR_IN`) — so you see the texture's shading and edge highlights, just recolored per stat, rather than a flat color block.

**Arrow icon** — `arrows_selected.png` sits to the left of Body Temp, Playtime, Followers, Current Quest, and Recovery, drawn at its original colors (no tinting).

**Dragon emblem** — `dragon_lair.png` is centered below the date and time, scaled down (default 90px wide), preserving its aspect ratio. every 5 minutes, a Fus Ro Dah is triggered.

## Tuning knobs (top of `lua/skyrim_anim.lua`)

* `EASE_FACTOR` — how quickly a bar eases toward its real value each frame. Higher = snappier/less smooth, lower = more sluggish/dreamlike.
* `CRIT_THRESHOLD` — the % remaining below which the critical overlay kicks in (default 15).
* `FONT_FAMILY` — must exactly match what `fc-list` reports for the installed font.
* `CARD_TOP_FRAC` / `CARD_BOTTOM_FRAC` — where the background card's header and footer bands are measured to be, as fractions of its height. Only relevant if you swap the background image.
* `PAD_X`, `ROW_HEIGHT`, `LABEL_FONT_SIZE`, `BAR_HEIGHT`, `ICON_ROW_HEIGHT`, `ICON_SIZE`, `STAT_FONT_SIZE`, `DATE_FONT_SIZE`, `TIME_FONT_SIZE`, `DRAGON_WIDTH`, `SECTION_GAP`, etc. — the full layout, all real pixel values Cairo honors exactly. Safe to adjust; no font-metric guessing involved.
* **Whenever you change a layout constant**, re-run conky from a terminal and copy the new `WINDOW_W`/`TOTAL_HEIGHT` values it prints into `conky.conf`'s `minimum_width`/`maximum_width`/`minimum_height`/`maximum_height`, so the window size still matches what the script actually draws.

## Notes on the stats

* **Carry Weight** tracks disk usage on `/`. To track a different mount, change the `${fs_used_perc /}` expression in the `BARS` table in `skyrim_anim.lua`.
* **Potions Remaining** (battery) only draws if `/sys/class/power_supply/BAT0/capacity` exists — checked directly via a file read in Lua, no dependency on conky's `${if_existing}`. If your battery shows up as `BAT1` instead, change `BATTERY_CAPACITY_PATH` and the `${battery_percent BAT0}` expression to match. Its row space is always reserved in the layout, even if no battery is found, so removing/adding a battery doesn't shift anything else around.
* **Recovery** (network) auto-picks your default route's interface every couple of seconds, so it should work unmodified on Ethernet or Wi-Fi.
* The GPU, temperature, and network scripts are individually testable — run any of them directly (e.g., `bash ~/.config/conky/scripts/skyrim_gpu.sh`) to sanity-check output on your hardware before troubleshooting the Lua/conky side.

## Animated bars, aura, and critical state

* Health, Magicka, Stamina, Carry Weight, and Potions Remaining all **ease smoothly** toward their real values instead of jumping instantly.
* A pulsing **aura border** around the whole widget shifts from calm green to alarmed red based on your *worst* main stat (Potions Remaining doesn't factor into this).
* A **critical overlay**, a pulsing red vignette plus a warning line, appears the moment any of the four main stats drops below `CRIT_THRESHOLD`.
* This all runs at `update_interval = 0.05` (~20fps) for smooth motion. That only makes cheap, native conky variables (CPU%, RAM%, disk%) get read more often; the expensive stuff (GPU query, network throughput, temperature) still only actually runs on its own `execi` interval (2-60 seconds depending on the stat), so this doesn't spin up those scripts 20x/second. If conky's CPU usage bothers you at this refresh rate, increase `update_interval` to `0.1` and bump `EASE_FACTOR` slightly to compensate.

## Sanity-checking the Lua script without X11

`lua/test_harness.lua` stubs out conky's window, Cairo bindings, and image loading, then runs the actual drawing logic through several simulated frames, including one that forces a critical low-stat case, purely to catch Lua-level bugs before conky ever touches it. It doesn't render anything, so it can't confirm how things actually look, only that the code runs without errors. If you have a Lua interpreter installed:

```bash
cd ~/.config/conky   # or wherever you unpacked the archive
lua5.3 lua/test_harness.lua
```

A `SMOKE TEST OK` line (and the `WINDOW_W`/`TOTAL_HEIGHT` line above it) means the script's logic runs cleanly.
