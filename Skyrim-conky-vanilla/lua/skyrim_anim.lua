--[[
  skyrim_anim.lua

  Fully asset-driven rewrite. Everything the widget shows is drawn by
  this script with Cairo -- conky.text is left essentially empty. That
  is a deliberate choice, not an accident: once real artwork (the card
  background, the bar texture, icons) has to line up precisely with
  text, mixing conky's native text flow with Lua-drawn graphics is
  exactly what caused the alignment bugs in earlier versions of this
  theme. Drawing everything from one script, in one coordinate system,
  means nothing can drift apart from anything else.

  Assets expected (relative to this script's ~/.config/conky/Skyrim-conky-vanilla/ install):
    images/quest_journal_card.png        -- background card/frame
    images/weapon_enchantment_charge.png -- stock bar texture
    images/arrows_selected.png           -- default icon on every stat line
    images/dragon_lair.png               -- emblem drawn below the date

  Fonts: stock installs use "Futura Condensed Light" installed
  system-wide (see README for install steps). If fontconfig can't
  find it, Cairo will silently substitute a fallback -- text will
  still render and stay correctly positioned (unlike the old
  font-flow-dependent approach), it just won't look like Futura
  Condensed until the font is actually installed where fontconfig
  can see it.

  ===== Optional "mods" =====
  This script checks, once at load time, for a handful of drop-in
  files and adapts accordingly -- add the file(s), restart conky, done.
  Nothing here needs a conky.conf or install.sh edit, and removing a
  file reverts that piece to stock on the next restart, the same way
  an uninstalled game mod just stops affecting anything.

    - Fonts: a skyrim_weather.sh tagged with a "# HUD_API_VERSION=2"
      (or higher) comment near its top -- see scripts/skyrim_weather.sh
      -- switches body/label text to "Balgruf" (Italic) and the
      title/shout text to "Dovahkiin" (Bold).

    - Bar texture: images/Tiny_Bar_2.png, if present, replaces
      weapon_enchantment_charge.png as the health/magicka/stamina/
      carryweight bar art. Its real pixel dimensions are read from the
      PNG's own header, not hardcoded, so the fill/glow math scales
      correctly no matter which of the two is actually on disk.

    - Body Temp icon + reading: images/Survival_Warm_LINELESS.png and
      images/Survival_Cold_LINELESS.png, if BOTH are present AND
      scripts/skyrim_bodytemp.sh exists, upgrade the Body Temp stat
      row from a CPU-only reading (skyrim_temp.sh) to the CPU+GPU(+RAM)
      composite (skyrim_bodytemp.sh), and swap that row's icon to the
      matching artwork once the reading crosses BODY_TEMP_HOT_C /
      BODY_TEMP_COLD_C. This is deliberately all-or-nothing: having
      only one of the two icons, or the icons but not the script,
      leaves the row exactly as stock (plain arrow, CPU-only reading)
      rather than half-applying the mod.

  IMPORTANT -- keeping conky.conf in sync:
  Since this script draws literally everything, conky.conf's window
  size (minimum_width/minimum_height, and matching maximum_width/
  maximum_height so the window doesn't wobble) needs to match what
  this script expects. WINDOW_W/TOTAL_HEIGHT are computed below and
  printed to conky's log at load time -- copy those numbers into
  conky.conf if you change any layout constant here.
--]]

require 'cairo'
math.randomseed(os.time())

local HOME = os.getenv('HOME')
-- The theme folder: where this file is (…/lua/skyrim_anim.lua), so the theme
-- works from any folder; ~/.config/conky/Skyrim-conky-vanilla when that is unknown.
local THEME_DIR = debug.getinfo(1, 'S').source:match('^@(.*)/lua/[^/]*$')
  or (HOME .. '/.config/conky/Skyrim-conky-vanilla')
local ASSET_DIR = THEME_DIR .. '/images/'
local SCRIPTS_DIR = THEME_DIR .. '/scripts'

-- ===== Mod-style script detection =======================================
-- This theme ships with a "base game" set of stat scripts and a stock
-- Futura Condensed look. Drop-in enhanced scripts (currently: a
-- skyrim_weather.sh that emits "flavor|category" instead of bare
-- flavor text) act like an optional mod: skyrim_anim.lua checks for a
-- version marker comment near the top of the script file and, if it's
-- new enough, switches to the Dovahkiin/Balgruf font pair and unlocks
-- whatever that script version enables (e.g. weather categories).
-- Nothing here requires editing conky.conf or reinstalling anything --
-- just drop the newer .sh file in place of the old one and restart
-- conky. Scripts without the marker (or missing entirely) simply read
-- as version 1, so the HUD quietly falls back to stock behavior.
--
-- Add "# HUD_API_VERSION=<n>" as a comment line near the top of any
-- script whose output format this file needs to know about, and bump
-- <n> here (MIN_ENHANCED_API) when you rely on a new one.
local MIN_ENHANCED_API = 2

local function script_api_version(filename)
  local f = io.open(SCRIPTS_DIR .. '/' .. filename, 'r')
  if not f then return 1 end
  local version = 1
  for _ = 1, 15 do  -- marker is always near the top; don't scan the whole file
    local line = f:read('*l')
    if not line then break end
    local v = line:match('^#%s*HUD_API_VERSION=(%d+)')
    if v then version = tonumber(v); break end
  end
  f:close()
  return version
end

local WEATHER_API    = script_api_version('skyrim_weather.sh')
local ENHANCED_MODE  = WEATHER_API >= MIN_ENHANCED_API

-- ===== Mod-style asset detection ========================================
-- Same idea as the script detection above, applied to images and to the
-- stat scripts whose *presence* (not a version marker) is the signal:
--   - bar texture: Tiny_Bar_2.png if present, else the stock
--     weapon_enchantment_charge.png. Real pixel dimensions are read from
--     each PNG's own header rather than hardcoded, so whichever one is
--     actually on disk gets scaled correctly.
--   - Body Temp row: if both Survival_Warm_LINELESS.png and
--     Survival_Cold_LINELESS.png are present *and* skyrim_bodytemp.sh
--     exists, the row switches from CPU-only (skyrim_temp.sh) to the
--     CPU+GPU(+RAM) composite reading and swaps in that artwork when the
--     average crosses a hot/cold threshold. Missing either piece falls
--     back to the stock arrow icon and CPU-only reading -- no half-mod
--     state where the icon changes but the number it's keyed off doesn't.
-- Everything here is read once at load time; swapping files in still
-- needs a conky restart to take effect, same as the font detection.

local function file_exists(path)
  local f = io.open(path, 'r')
  if f then f:close(); return true end
  return false
end

-- Pulls width/height straight out of a PNG's IHDR chunk (bytes 16-23),
-- no image library or cairo surface needed just to ask "how big is
-- this?". Returns nil if the file is missing or not a PNG.
local function png_dimensions(filename)
  local f = io.open(ASSET_DIR .. filename, 'rb')
  if not f then return nil end
  local header = f:read(24)
  f:close()
  if not header or #header < 24 or header:sub(1, 8) ~= '\137PNG\r\n\26\n' then
    return nil
  end
  local w = header:byte(17) * 16777216 + header:byte(18) * 65536 + header:byte(19) * 256 + header:byte(20)
  local h = header:byte(21) * 16777216 + header:byte(22) * 65536 + header:byte(23) * 256 + header:byte(24)
  return w, h
end

-- Bar texture: prefer the enhanced asset, fall back to stock, fall back
-- to the old hardcoded dimensions if somehow neither file is readable
-- (keeps the original behavior if ASSET_DIR is wrong rather than erroring).
local BARTEX_FILE, BARTEX_W, BARTEX_H = 'weapon_enchantment_charge.png', 2551, 130
do
  local w, h = png_dimensions('Tiny_Bar_2.png')
  if w then
    BARTEX_FILE, BARTEX_W, BARTEX_H = 'Tiny_Bar_2.png', w, h
  else
    w, h = png_dimensions('weapon_enchantment_charge.png')
    if w then BARTEX_W, BARTEX_H = w, h end
  end
end

-- Body Temp icon/reading upgrade -- both assets AND the composite script
-- have to be present, since the icon and the number it represents are
-- one feature, not two independently-togglable ones.
local SURV_WARM_W, SURV_WARM_H = png_dimensions('Survival_Warm_LINELESS.png')
local SURV_COLD_W, SURV_COLD_H = png_dimensions('Survival_Cold_LINELESS.png')
local BODYTEMP_SCRIPT_PRESENT  = file_exists(SCRIPTS_DIR .. '/skyrim_bodytemp.sh')
local BODY_TEMP_ICONS_ENABLED  = (SURV_WARM_W ~= nil) and (SURV_COLD_W ~= nil) and BODYTEMP_SCRIPT_PRESENT

local BODY_TEMP_SCRIPT = BODYTEMP_SCRIPT_PRESENT and 'skyrim_bodytemp.sh' or 'skyrim_temp.sh'
local BODY_TEMP_HOT_C  = 70   -- °C at/above which Survival_Warm swaps in
local BODY_TEMP_COLD_C = 35   -- °C at/below which Survival_Cold swaps in

-- ===== Tuning knobs ======================================================
local EASE_FACTOR     = 0.12  -- 0-1, how quickly bars ease toward the real value
local CRIT_THRESHOLD  = 15    -- % remaining before "critical" state kicks in

-- Body font (labels, stats, date/time) and title/accent font (header,
-- shout/critical text). Both fall back to the stock look when the
-- enhanced scripts aren't detected, so an install with only the base
-- scripts renders exactly as before.
local FONT_FAMILY        = ENHANCED_MODE and "Balgruf" or "Futura Condensed Light"
local FONT_SLANT_BASE    = ENHANCED_MODE and CAIRO_FONT_SLANT_ITALIC or CAIRO_FONT_SLANT_NORMAL
local TITLE_FONT_FAMILY  = ENHANCED_MODE and "Dovahkiin" or "Futura Condensed Light"
local TITLE_FONT_WEIGHT  = ENHANCED_MODE and CAIRO_FONT_WEIGHT_BOLD or CAIRO_FONT_WEIGHT_NORMAL
local SHOUT_FONT_FAMILY  = TITLE_FONT_FAMILY  -- "FUS RO DAH" keeps the theme font in every language

-- ===== Translations ======================================================
-- Visible text is English unless lua/skyrim_i18n.lua has a block for the
-- system language (LC_ALL / LC_MESSAGES / LANG). See that file to add one.

local function system_language()
  for _, var in ipairs({ 'LC_ALL', 'LC_MESSAGES', 'LANG' }) do
    local v = os.getenv(var)
    if v and v ~= '' then
      return (v:match('^(%a+)') or ''):lower()
    end
  end
  return 'en'
end

local LANG_CODE = system_language()
local TR = {}
do
  local ok, all = pcall(dofile, THEME_DIR .. '/lua/skyrim_i18n.lua')
  if ok and type(all) == 'table' and type(all[LANG_CODE]) == 'table' then
    TR = all[LANG_CODE]
  elseif not ok then
    print("[skyrim_anim] WARNING: could not load skyrim_i18n.lua: " .. tostring(all))
  end
end

-- English text -> text for the current language (unchanged if missing).
local function T(s)
  return (TR.strings and TR.strings[s]) or s
end

-- Futura Condensed Light (and Balgruf/Dovahkiin) are Latin-only; pick the
-- first installed fallback family that covers the language, once at load
-- time.
if TR.fonts then
  local chosen = nil
  for _, family in ipairs(TR.fonts) do
    local p = io.popen('fc-list "' .. family .. ':lang=' .. LANG_CODE .. '" family 2>/dev/null')
    local out = p and p:read('*a') or ''
    if p then p:close() end
    if out ~= '' then chosen = family break end
  end
  FONT_FAMILY       = chosen or 'sans-serif'
  TITLE_FONT_FAMILY = FONT_FAMILY
  print("[skyrim_anim] language=" .. LANG_CODE .. ", text font: " .. FONT_FAMILY)
end

-- skyrim_date.sh prints "Weekday, Month Day (Sign)" in English.
local function localize_date(s)
  if not TR.date_format then return s end
  local weekday, month, day, sign = s:match('^%s*(.-), (.-) (%d+) %((.-)%)%s*$')
  if not weekday then return s end
  local parts = {
    weekday = T(weekday),
    month   = (TR.months and TR.months[month]) or T(month),
    day     = day,
    sign    = T(sign),
  }
  return (TR.date_format:gsub('{(%a+)}', parts))
end

-- conky's ${uptime}, e.g. "3h 23m 32s".
local function localize_uptime(s)
  local units = TR.uptime_units
  if not units then return s end
  return (s:gsub('(%d+)([dhms])', function(n, u) return n .. (units[u] or u) end))
end

-- Sets `size` as the font size, shrinking it (down to 60%) only when
-- `text` would be wider than `max_w` -- long translations, long process
-- names or a wider fallback font then stay inside the card instead of
-- running into the label or off the edge.
local function fit_font_size(cr, text, size, max_w)
  cairo_set_font_size(cr, size)
  local ext = cairo_text_extents_t:create()
  cairo_text_extents(cr, text, ext)
  if max_w > 0 and ext.width > max_w then
    cairo_set_font_size(cr, math.max(size * max_w / ext.width, size * 0.6))
  end
end

local WINDOW_W        = 460   -- must match conky.conf's minimum_width/maximum_width

-- ----- Known source asset pixel dimensions -----
local CARD_W, CARD_H     = 2000, 1144
local ARROW_W, ARROW_H   = 166, 166
local DRAGON_W, DRAGON_H = 292, 421

-- Where the card artwork's header strip ends and its bottom corner
-- decorations begin, as a fraction of its total height. Tuned by eye
-- against images/quest_journal_card.png; if you swap in a different
-- background image, re-measure these two fractions against it.
local CARD_TOP_FRAC    = 0.24
local CARD_BOTTOM_FRAC = 0.78

-- ===== Layout constants (all real pixels, Cairo honors them exactly) ====
local PAD_X              = 24
local HEADER_PAD_AFTER   = 16   -- gap below the header band before content starts
local TITLE_FONT_SIZE    = 22

local ROW_HEIGHT         = 58   -- per main bar: label/value line + bar + gap
local LABEL_FONT_SIZE    = 20
local LABEL_TO_BAR_GAP   = 10
local BAR_HEIGHT         = 22

local BATTERY_ROW_HEIGHT = 58   -- space always reserved, drawn only if a battery exists

local ICON_ROW_HEIGHT    = 40   -- per icon+text stat line
local ICON_SIZE          = 22
local ICON_TEXT_GAP      = 10
local STAT_FONT_SIZE     = 22

local SECTION_GAP        = 16

local DATE_FONT_SIZE     = 30
local TIME_FONT_SIZE     = 18
local DATE_TO_TIME_GAP   = 8
local TIME_TO_MOON_GAP   = 12
local MOON_TO_DRAGON_GAP = 14
local DRAGON_WIDTH       = 90
local DRAGON_HEIGHT      = DRAGON_WIDTH * (DRAGON_H / DRAGON_W)

-- Moon phase readout, drawn with plain Cairo (no image asset needed)
local MOON_RADIUS        = 15
local MOON_FONT_SIZE     = 16
local MOON_LABEL_GAP     = 6
local MOON_ROW_HEIGHT    = (MOON_RADIUS * 2) + MOON_LABEL_GAP + MOON_FONT_SIZE

-- Header band height is derived from the card art's own aspect ratio,
-- scaled to our fixed window width -- not a constant we pick by hand.
local CARD_SCALE     = WINDOW_W / CARD_W
local HEADER_HEIGHT  = CARD_H * CARD_TOP_FRAC * CARD_SCALE
local FOOTER_HEIGHT  = CARD_H * (1 - CARD_BOTTOM_FRAC) * CARD_SCALE

local BARS = {
  { name = 'health',      label = T('Health (CPU)'),  expr = '${cpu cpu0}',                                                       color = { 0.85, 0.15, 0.15 } },
  { name = 'magicka',     label = T('Magicka (GPU)'), expr = '${execi 2 bash ' .. THEME_DIR .. '/scripts/skyrim_gpu.sh}', color = { 0.25, 0.5, 0.95 } },
  { name = 'stamina',     label = T('Stamina (RAM)'), expr = '${memperc}',                                                        color = { 0.3, 0.8, 0.35 } },
  { name = 'carryweight', label = T('Carry Weight (DISK)'),  expr = '${fs_used_perc /}',                                                color = { 0.85, 0.75, 0.2 } },
}

-- `icon` selects what draw_icon_row shows on the left of that row:
--   'arrow'   -- the default arrows_selected.png glyph (always available)
--   'weather' -- a small hand-drawn (vector, no image asset) glyph keyed
--               off the category token skyrim_weather.sh appends after
--               "|" -- same drawing approach as the moon phase readout,
--               so it works with either generation of skyrim_weather.sh
--               (falls back to a plain diamond when there's no category)
--   'temp'    -- the arrow, swapped for Survival_Warm/Cold artwork when the
--               Body Temp reading crosses BODY_TEMP_HOT_C/COLD_C -- only
--               set to 'temp' when BODY_TEMP_ICONS_ENABLED, so this is a
--               plain arrow row identical to stock when that mod isn't present.
local STAT_LINES = {
  { label = T('Weather'),       expr = '${execi 900 bash ' .. THEME_DIR .. '/scripts/skyrim_weather.sh}', suffix = '', icon = 'weather' },
  { label = T('Body Temp'),     expr = '${execi 5 bash ' .. THEME_DIR .. '/scripts/' .. BODY_TEMP_SCRIPT .. '}', suffix = '°C', icon = BODY_TEMP_ICONS_ENABLED and 'temp' or 'arrow' },
  { label = T('Playtime'),      expr = '${uptime}',                                                            suffix = '', icon = 'arrow', localize = localize_uptime },
  { label = T('Followers'),     expr = '${processes}',                                                         suffix = ' ' .. T('active'), icon = 'arrow' },
  { label = T('Current Quest'), expr = '${top name 1}',                                                        suffix = '', icon = 'arrow' },
}

local BATTERY_CAPACITY_PATH = '/sys/class/power_supply/BAT0/capacity'

-- ===== Battery Check Helper (Defined early to prevent nil reference during load) =====
local function battery_exists()
  local f = io.open(BATTERY_CAPACITY_PATH, 'r')
  if f then f:close() return true end
  return false
end

-- Determine dynamic layout height based on hardware battery status
local active_battery_height = battery_exists() and (BATTERY_ROW_HEIGHT + SECTION_GAP) or 0

-- Total window height this layout needs. Printed once at load time so
-- you can copy it into conky.conf's minimum_height/maximum_height.
local TOTAL_HEIGHT =
  HEADER_HEIGHT + HEADER_PAD_AFTER
  + (ROW_HEIGHT * #BARS) + SECTION_GAP
  + active_battery_height
  + (ICON_ROW_HEIGHT * #STAT_LINES) + SECTION_GAP
  + DATE_FONT_SIZE + DATE_TO_TIME_GAP + TIME_FONT_SIZE + TIME_TO_MOON_GAP
  + MOON_ROW_HEIGHT + MOON_TO_DRAGON_GAP
  + DRAGON_HEIGHT + 40 -- Padding for expanding "FUS RO DAH" text (trimmed from 60 to
                        -- claw back some of the height the moon row adds)
  + FOOTER_HEIGHT

print(string.format(
  "[skyrim_anim] WINDOW_W=%d TOTAL_HEIGHT=%d (must match conky.conf's minimum_width/minimum_height and maximum_width/maximum_height)",
  WINDOW_W, math.ceil(TOTAL_HEIGHT)))

-- ===== Moon phase =========================================================
-- Real-world lunar phase, relabeled as Masser (Tamriel's larger, closer
-- moon) to keep it on-theme. Not an attempt at in-lore Masser/Secunda
-- orbital mechanics -- just a normal moon-phase readout with Skyrim flavor.

local SYNODIC_MONTH     = 29.530588853              -- days between new moons
local REFERENCE_NEW_MOON = 947182440                -- 2000-01-06 18:14 UTC, a known new moon

local MOON_PHASE_NAMES = {
  "New Moon", "Waxing Crescent", "First Quarter", "Waxing Gibbous",
  "Full Moon", "Waning Gibbous", "Last Quarter", "Waning Crescent",
}

-- Returns phase_frac in [0,1) (0 = new moon, 0.5 = full moon) and a label.
local function moon_phase()
  local days_since = (os.time() - REFERENCE_NEW_MOON) / 86400
  local phase_frac = (days_since % SYNODIC_MONTH) / SYNODIC_MONTH
  if phase_frac < 0 then phase_frac = phase_frac + 1 end

  local index = math.floor(phase_frac * 8 + 0.5) % 8
  return phase_frac, MOON_PHASE_NAMES[index + 1]
end

-- Draws a lit/shadowed disc for the given phase using two overlapping
-- circle-derived paths (a half-disc plus a scaled "terminator" ellipse),
-- entirely in Cairo -- no moon image asset required.
local function draw_moon(cr, y, ww, phase_frac, phase_name)
  local cx, cy = ww / 2, y + MOON_RADIUS
  local r = MOON_RADIUS
  local light = { 0.90, 0.90, 0.82 }
  local dark   = { 0.08, 0.08, 0.13 }

  cairo_new_sub_path(cr)
  cairo_arc(cr, cx, cy, r, 0, 2 * math.pi)
  cairo_close_path(cr)
  cairo_set_source_rgba(cr, dark[1], dark[2], dark[3], 1)
  cairo_fill(cr)

  cairo_save(cr)
  cairo_new_sub_path(cr)
  cairo_arc(cr, cx, cy, r, 0, 2 * math.pi)
  cairo_close_path(cr)
  cairo_clip(cr)

  local angle = phase_frac * 2 * math.pi
  local cos_a = math.cos(angle)
  local waxing = phase_frac <= 0.5

  -- lit half (right side while waxing new->full, left side while waning full->new)
  if waxing then
    cairo_new_sub_path(cr)
    cairo_arc(cr, cx, cy, r, -math.pi / 2, math.pi / 2)
  else
    cairo_new_sub_path(cr)
    cairo_arc(cr, cx, cy, r, math.pi / 2, 3 * math.pi / 2)
  end
  cairo_close_path(cr)
  cairo_set_source_rgba(cr, light[1], light[2], light[3], 1)
  cairo_fill(cr)

  -- terminator: a squashed circle (ellipse) that either paints back over
  -- part of the lit half with shadow (crescent) or extends the lit area
  -- into the dark half (gibbous), depending on which side of the cycle
  -- we're on.
  cairo_save(cr)
  cairo_translate(cr, cx, cy)
  cairo_scale(cr, math.max(math.abs(cos_a), 0.001), 1)
  cairo_new_sub_path(cr)
  cairo_arc(cr, 0, 0, r, 0, 2 * math.pi)
  cairo_close_path(cr)
  cairo_restore(cr)

  local paint_dark = cos_a >= 0
  local col = paint_dark and dark or light
  cairo_set_source_rgba(cr, col[1], col[2], col[3], 1)
  cairo_fill(cr)

  cairo_restore(cr) -- undo disc clip

  cairo_new_sub_path(cr)
  cairo_arc(cr, cx, cy, r, 0, 2 * math.pi)
  cairo_close_path(cr)
  cairo_set_source_rgba(cr, 1, 1, 1, 0.35)
  cairo_set_line_width(cr, 1)
  cairo_stroke(cr)

  cairo_select_font_face(cr, FONT_FAMILY, FONT_SLANT_BASE, CAIRO_FONT_WEIGHT_NORMAL)
  cairo_set_font_size(cr, MOON_FONT_SIZE)
  cairo_set_source_rgba(cr, 0.85, 0.85, 0.95, 1)
  local label = T("Masser") .. ": " .. T(phase_name)
  local extents = cairo_text_extents_t:create()
  fit_font_size(cr, label, MOON_FONT_SIZE, ww - PAD_X * 2)
  cairo_text_extents(cr, label, extents)
  cairo_move_to(cr, cx - extents.width / 2, cy + r + MOON_LABEL_GAP + MOON_FONT_SIZE - 4)
  cairo_show_text(cr, label)
end

-- ===== Dragon Word Flash ==================================================
-- Occasionally flashes a random Dragon-language word alongside its
-- English gloss, drawn in the same space as (but never overlapping in
-- time with) the "FUS RO DAH" shout text below the dragon emblem.
-- Sourced from the community-compiled Dragon Language dictionary --
-- cleaned up here to short, single-sense glosses that read well as a
-- quick flash of text (citation markers, part-of-speech tags, and
-- unresolved/misspelling-only entries stripped out).
local DRAGON_WORDS = {
  { "Aak", "Guide" },
  { "Aal", "May" },
  { "Aam", "Serve" },
  { "Aan", "A/An, Slaves" },
  { "Aanne", "Slaves" },
  { "Aar", "Servant" },
  { "Aav", "Join" },
  { "Aaz", "Mercy" },
  { "Ag", "Burn" },
  { "Ah", "Hunter" },
  { "Ahmik", "Service" },
  { "Ahmul", "Husband" },
  { "Ahkrin", "Courage" },
  { "Ahraan", "Wound" },
  { "Ahrk", "And" },
  { "Ahrol", "Hill" },
  { "Ahst", "At" },
  { "Ahtiid", "Wear" },
  { "Ahzid", "Bitter" },
  { "Al", "Destroyer" },
  { "Alok", "Arise" },
  { "Alok-Dilon", "Necromancy" },
  { "Alun", "Ever" },
  { "Am", "Lion" },
  { "Amativ", "Forward, Onward" },
  { "Au", "On" },
  { "Aus", "Suffer" },
  { "Balaan", "Worthy" },
  { "Bah", "Wrath" },
  { "Bahlok", "Hunger" },
  { "Bein", "Foul" },
  { "Bex", "Open" },
  { "Beyn", "Scorn" },
  { "Bii", "Blue" },
  { "Bo", "Fly, Move" },
  { "Boaan", "Flown, Arrived" },
  { "Bodiis", "Borrow" },
  { "Bok", "Age" },
  { "Bolaav", "Grant, Granted" },
  { "Bolog", "Beg" },
  { "Bonaar", "Humble, Humbled" },
  { "Bormah", "Father" },
  { "Bovul", "Flee, Fled" },
  { "Boziik", "Bold, Boldly" },
  { "Brendon", "Specter" },
  { "Brii", "Beauty" },
  { "Briinah", "Sister" },
  { "Briinahmaar", "Sisterhood" },
  { "Brit", "Beautiful" },
  { "Brod", "Clan" },
  { "Brom", "North" },
  { "Bron", "Nord" },
  { "Bronjun", "Jarl" },
  { "Bruniik", "Savage" },
  { "Daal", "Return" },
  { "Daan", "Doom" },
  { "Daanik", "Doomed" },
  { "Daar", "This, These" },
  { "Dah", "Push" },
  { "Dahmaan", "Remember" },
  { "Dein", "Keep" },
  { "Deinmaar", "Keeper" },
  { "Denek", "Soil" },
  { "Denos", "Decline" },
  { "Dey", "False, Implausible" },
  { "Deyra", "Daedra" },
  { "Deyto", "Bury" },
  { "Dez", "Fate" },
  { "Dii", "My, Mine" },
  { "Diil", "Undead" },
  { "Diin", "Freeze" },
  { "Diiv", "Wyrm" },
  { "Diivon", "Swallow" },
  { "Dilon", "Dead" },
  { "Dilos", "Deadly" },
  { "Dinok", "Death" },
  { "Dir", "Die" },
  { "Do", "Of, About" },
  { "Dok", "Hound" },
  { "Dov", "Dragons, Dragonkind" },
  { "Dovah", "Dragon" },
  { "Dovahgolz", "Dragonstone" },
  { "Dovahkiin", "Dragonborn" },
  { "Dovahkriid", "Dragonslayer" },
  { "Draal", "Pray" },
  { "Dreh", "To do, Does" },
  { "Drem", "Peace, Patience" },
  { "Drem Yol Lok", "Greetings" },
  { "Drey", "Did" },
  { "Drog", "Lord" },
  { "Drogge", "Lords" },
  { "Drun", "Bring, Brought" },
  { "Du", "Devour" },
  { "Du'ul", "Crown" },
  { "Dukaan", "Dishonor" },
  { "Dun", "Grace" },
  { "Dur", "Curse" },
  { "Dwiin", "Steel" },
  { "Dwiirok", "Carve" },
  { "Ek", "Her" },
  { "Enook", "Each" },
  { "Ensosin", "Bewitch" },
  { "Erei", "Until" },
  { "Eruvos", "Year, Years" },
  { "Evenaar", "Extinguish" },
  { "Evgir", "Season" },
  { "Faad", "Warmth" },
  { "Faal", "The" },
  { "Faas", "Fear" },
  { "Faasnu", "Fearless" },
  { "Faaz", "Pain" },
  { "Fadonne", "Friends" },
  { "Fah", "For" },
  { "Fahdon", "Friend" },
  { "Fahlah", "Flower" },
  { "Fahliil", "Elf" },
  { "Fahluaan", "Gardener" },
  { "Faraan", "Fortune, Wealth" },
  { "Feim", "Fade" },
  { "Fel", "Feral" },
  { "Fen", "Will" },
  { "Fent", "Shall" },
  { "Fey", "Grove" },
  { "Feykro", "Forest" },
  { "Feyn", "Bane" },
  { "Fiik", "Mirror" },
  { "Filok", "Escape" },
  { "Fo", "Frost" },
  { "Fod", "When" },
  { "Fodiiz", "Hoar" },
  { "Folaas", "Wrong" },
  { "Folook", "Haunt" },
  { "Fonaar", "Charge" },
  { "Frin", "Hot, Eagerness" },
  { "Frod", "Field" },
  { "Fron", "Kin, Related" },
  { "Frul", "Ephemeral, Temporary" },
  { "Ful", "So" },
  { "Fun", "Told" },
  { "Fundein", "Unfurled, Unfurl" },
  { "Funt", "Fail" },
  { "Funta", "Failed" },
  { "Fus", "Force" },
  { "Gaaf", "Ghost" },
  { "Gaan", "Stamina" },
  { "Gaar", "Unleash, Release" },
  { "Gahrot", "Steal" },
  { "Gahvon", "Yield" },
  { "Galik", "Pine" },
  { "Gein", "One" },
  { "Gogil", "Goblin" },
  { "Gol", "Earth, Stone" },
  { "Golz", "Stone" },
  { "Golah", "Stubborn" },
  { "Golt", "Ground" },
  { "Goraan", "Young" },
  { "Govey", "Remove" },
  { "Graag", "Green" },
  { "Graan", "Rout" },
  { "Grah", "Battle" },
  { "Grahmindol", "Stratagem, Trick" },
  { "Gram", "Cloud" },
  { "Gravuun", "Autumn" },
  { "Grik", "Such" },
  { "Grind", "Meet" },
  { "Gro", "Is Bound" },
  { "Grohiik", "Wolf" },
  { "Gron", "Bind" },
  { "Gruth", "Betrayal" },
  { "Gut", "Far" },
  { "Haal", "Hand" },
  { "Haalvut", "Touch" },
  { "Haas", "Health" },
  { "Hadrim", "Mind" },
  { "Hah", "Mind, Will" },
  { "Hahkun", "Axe" },
  { "Hahnu", "Dream" },
  { "Hahvulon", "Nightmare, Nightmares" },
  { "Heim", "Forge" },
  { "Het", "Here" },
  { "Hevno", "Brutal" },
  { "Hevnoraak", "Brutality" },
  { "Heyv", "Duty" },
  { "Hi", "You" },
  { "Hin", "Your" },
  { "Hind", "Wish, Hope" },
  { "Hofka", "Steading, House" },
  { "Hokoron", "Enemy, Enemies" },
  { "Hon", "Hear" },
  { "Horvut", "Lure, Trap" },
  { "Hun", "Hero" },
  { "Hungaar", "Heroic" },
  { "Iiz", "Ice" },
  { "In", "Master" },
  { "Inhus", "Mastery" },
  { "Jer", "East" },
  { "Jiid", "Moon" },
  { "Jol", "Unsteady" },
  { "Joor", "Mortal" },
  { "Jot", "Maw" },
  { "Jud", "Queen" },
  { "Jul", "Man, Mankind" },
  { "Jun", "King, Light" },
  { "Kaal", "Champion" },
  { "Kaan", "Kyne" },
  { "Kaaz", "Cat, Khajiit" },
  { "Kah", "Pride" },
  { "Kein", "War" },
  { "Keizaal", "Skyrim" },
  { "Kel", "Elder Scroll" },
  { "Kendov", "Warrior" },
  { "Kest", "Tempest" },
  { "Key", "Horse" },
  { "Keyn", "Anvil" },
  { "Kiim", "Wife" },
  { "Kiin", "Born" },
  { "Kiir", "Child" },
  { "Kinbok", "Leader" },
  { "Kinzon", "Sharp" },
  { "Kip", "Food" },
  { "Klo", "Sand" },
  { "Klov", "Head, Brow" },
  { "Kod", "Wield" },
  { "Kodaav", "Bear" },
  { "Kogaan", "Blessing" },
  { "Kol", "Crag" },
  { "Komeyt", "Issue, Issued" },
  { "Konahrik", "Warlord" },
  { "Koor", "Summer" },
  { "Kopraan", "Body" },
  { "Koraav", "Sees, see" },
  { "Kos", "Be" },
  { "Kosil", "Inner, within" },
  { "Kotin", "Into" },
  { "Krah", "Cold" },
  { "Krasaar", "Sickness" },
  { "Kreh", "Bend" },
  { "Krein", "Sun" },
  { "Kren", "Break" },
  { "Krent", "Broken" },
  { "Krif", "Fight, Fighting" },
  { "Krii", "Kill" },
  { "Kriid", "Slayer" },
  { "Kriin", "Slay" },
  { "Kriist", "Stand" },
  { "Kril", "Brave" },
  { "Krilot", "Valiant" },
  { "Krin", "Courageous" },
  { "Kro", "Sorcerer" },
  { "Kron", "Victory, Win" },
  { "Kroniid", "Conqueror" },
  { "Krosis", "Sorrow, Apologies" },
  { "Kruziik", "Ancient" },
  { "Kul", "Son, Sons" },
  { "Kulaan", "Prince" },
  { "Kulaas", "Princess" },
  { "Laan", "Wanted, Guest" },
  { "Laar", "Water" },
  { "Laas", "Life" },
  { "Laat", "Last" },
  { "Lah", "Magicka" },
  { "Lahney", "Live" },
  { "Lahvraan", "Muster, Gather" },
  { "Lahvu", "Army" },
  { "Lein", "World" },
  { "Liiv", "Wither" },
  { "Lo", "Deceive" },
  { "Lok", "Sky" },
  { "Lon", "Fist" },
  { "Los", "Is" },
  { "Lost", "Have, Was" },
  { "Lot", "Great" },
  { "Lovaas", "Music, Song" },
  { "Luft", "Face" },
  { "Lumnaar", "Valley" },
  { "Lun", "Leech" },
  { "Luv", "Tear, Tears" },
  { "Maar", "Terror" },
  { "Mah", "Fall, Fell" },
  { "Mal", "Little" },
  { "Mey", "Fool" },
  { "Mid", "Loyal" },
  { "Midrot", "Loyalty" },
  { "Miin", "Eye, Eyes" },
  { "Miir", "Path" },
  { "Mindok", "Know, Known" },
  { "Mir", "Allegiance" },
  { "Mon", "Daughter" },
  { "Monah", "Mother" },
  { "Morah", "Concentration, Attention" },
  { "Moro", "Glory" },
  { "Morokei", "Glorious" },
  { "Motmah", "Slip" },
  { "Mu", "We" },
  { "Mul", "Strong, Strength" },
  { "Mulaag", "Strength" },
  { "Mun", "Man" },
  { "Munax", "Cruel" },
  { "Muz", "Men" },
  { "Naak", "Eat" },
  { "Naal", "By" },
  { "Naan", "Any" },
  { "Naar", "Summit" },
  { "Naas", "Tooth" },
  { "Nah", "Fury" },
  { "Nahl", "Living" },
  { "Nahlaas", "Alive" },
  { "Neh", "Never" },
  { "Ney", "Both" },
  { "Ni", "Not" },
  { "Nii", "It" },
  { "Niin", "Them" },
  { "Nikriin", "Coward" },
  { "Nil", "Void" },
  { "Nin", "Sting" },
  { "Nir", "Hunt" },
  { "Nis", "Cannot" },
  { "Nok", "Lie, Lies" },
  { "Nol", "From" },
  { "Nonvul", "Noble" },
  { "Norok", "Fierce, Fiercest" },
  { "Nos", "Strike" },
  { "Nu", "Now" },
  { "Nunon", "Only" },
  { "Nus", "Statue" },
  { "Nust", "They" },
  { "Nuz", "But" },
  { "Oblaan", "End" },
  { "Od", "Snow" },
  { "Ofan", "Give, Bestow" },
  { "Ogiim", "Orc" },
  { "Ok", "His" },
  { "Okaaz", "Sea" },
  { "Ol", "As" },
  { "Om", "Hair" },
  { "On", "Soul, Spirit" },
  { "Onik", "Wise" },
  { "Onikaan", "Wisdom" },
  { "Onikiv", "Enlightenment" },
  { "Osos", "Some" },
  { "Oth", "Orphan" },
  { "Ov", "Trust" },
  { "Paak", "Shame" },
  { "Paal", "Foe, Enemy" },
  { "Paar", "Ambition" },
  { "Paaz", "Fair" },
  { "Pah", "All" },
  { "Pahlok", "Arrogance" },
  { "Pel", "Write" },
  { "Peyt", "Rose" },
  { "Pindaar", "Plains, Plain" },
  { "Pogaan", "Many" },
  { "Pogaas", "Much" },
  { "Pook", "Stink" },
  { "Praal", "Sit, sat" },
  { "Praan", "Rest, Sit" },
  { "Prodah", "Foretell, Foretold" },
  { "Pruzah", "Good" },
  { "Pruzaan", "Best" },
  { "Qah", "Armor" },
  { "Qahnaar", "Vanquish" },
  { "Qalos", "Bow, Touch" },
  { "Qeth", "Bone" },
  { "Qiilaan", "Bow" },
  { "Qolaas", "Herald" },
  { "Qostiid", "Prophecy" },
  { "Qoth", "Tomb, Grave" },
  { "Raal", "Survive, Last" },
  { "Raan", "Animal" },
  { "Rah", "God, Gods" },
  { "Rahgol", "Rage, Anger" },
  { "Rath", "River" },
  { "Rein", "Roar" },
  { "Rek", "She" },
  { "Rel", "Dominate, Domination" },
  { "Revak", "Sacred" },
  { "Reyliik", "Race, Races" },
  { "Reyth", "Tree" },
  { "Rii", "Essence" },
  { "Riik", "Gale" },
  { "Rinik", "Very" },
  { "Ro", "Balance" },
  { "Rok", "He" },
  { "Ron", "Rain" },
  { "Ronaan", "Archer" },
  { "Ronaaz", "Arrow" },
  { "Ros", "Love" },
  { "Rot", "Word, Words" },
  { "Roth", "Vine" },
  { "Rovaan", "Wander" },
  { "Ru", "Run" },
  { "Ruth", "Rage" },
  { "Ruvaak", "Raven" },
  { "Sadon", "Gray, Lose" },
  { "Sah", "Phantom" },
  { "Sahlo", "Weak" },
  { "Sahqo", "Red" },
  { "Sahqon", "Crimson" },
  { "Sahrot", "Mighty" },
  { "Sahvot", "Faith" },
  { "Saviik", "Savior" },
  { "Shaan", "Inspire" },
  { "Shul", "Sun" },
  { "Siigonis", "Lizard, Argonian" },
  { "Siiv", "Find, Found" },
  { "Sil", "Soul" },
  { "Sinak", "Finger, Fingers" },
  { "Sinon", "Instead" },
  { "Sivaas", "Beast" },
  { "Sizaan", "Lost" },
  { "Slen", "Flesh" },
  { "Smoliin", "Passion" },
  { "So", "Sorrow" },
  { "Sod", "Deed, Deeds" },
  { "Sonaak", "Priest" },
  { "Sonaan", "Bard" },
  { "Sos", "Blood" },
  { "Sot", "White" },
  { "Sov", "Spend, Spent" },
  { "Spaan", "Shield" },
  { "Stin", "Free" },
  { "Strun", "Storm" },
  { "Strunmah", "Mountain" },
  { "Su", "Air" },
  { "Sul", "Day" },
  { "Suleyk", "Power" },
  { "Sunvaar", "Beast, Beasts" },
  { "Suvulaan", "Twilight" },
  { "Tah", "Pack" },
  { "Taazokaan", "Tamriel" },
  { "Tafiir", "Thief" },
  { "Tahrodiis", "Treacherous" },
  { "Tahrovin", "Treachery" },
  { "Tey", "Tale" },
  { "Thaarn", "Obedience" },
  { "Thur", "Overlord" },
  { "Thu'um", "Shout" },
  { "Tiid", "Time" },
  { "Tiiraz", "Sad" },
  { "Til", "There" },
  { "Tinvaak", "To Speak, To Talk" },
  { "Togaat", "Attempt" },
  { "Tol", "That" },
  { "Toor", "Inferno" },
  { "Tovit", "Search" },
  { "Tu", "Hammer" },
  { "Tum", "Down" },
  { "Tuz", "Blade" },
  { "Ufiik", "Troll" },
  { "Ul", "Eternity" },
  { "Um", "Twin" },
  { "Unahzaal", "Unending, Ceaseless" },
  { "Unslaad", "Unending, Ceaseless" },
  { "Unt", "Try" },
  { "Us", "Before" },
  { "Uth", "Order, Command" },
  { "Uv", "Or" },
  { "Vaal", "Bay" },
  { "Vah", "Spring" },
  { "Vahdin", "Maiden" },
  { "Vahlok", "Guardian" },
  { "Vahrukt", "Memory" },
  { "Vahzah", "True" },
  { "Vahzen", "Truth" },
  { "Ved", "Black" },
  { "Ven", "Wind, Current" },
  { "Vey", "Cut" },
  { "Veydo", "Grass" },
  { "Veysun", "Ship" },
  { "Vii", "Defeat" },
  { "Viik", "Defeat" },
  { "Viin", "Shine" },
  { "Viing", "Wing" },
  { "Viintaas", "Shining" },
  { "Viir", "Dying" },
  { "Vith", "Serpent" },
  { "Vobalaan", "Unworthy" },
  { "Vod", "Ago" },
  { "Vokrii", "Restore" },
  { "Vokul", "Evil" },
  { "Vokun", "Shadow" },
  { "Vol", "Horror" },
  { "Vonun", "Unseen, Invisible" },
  { "Vos", "Claw" },
  { "Voth", "With" },
  { "Vukein", "Combat" },
  { "Vu", "Dawn" },
  { "Vul", "Dark" },
  { "Vulom", "Darkness" },
  { "Vulon", "Night" },
  { "Vum", "Beard" },
  { "Vur", "Valor" },
  { "Vus", "Nirn" },
  { "Wahl", "Build, Create" },
  { "Wen", "Whose" },
  { "Werid", "Praise" },
  { "Win", "Wage" },
  { "Wix", "Trap" },
  { "Wol", "Oak" },
  { "Wuld", "Whirlwind" },
  { "Wundun", "Travel" },
  { "Wuth", "Old" },
  { "Yah", "Seek" },
  { "Yol", "Fire" },
  { "Yolos", "Flame" },
  { "Yoriik", "March" },
  { "Yuvon", "Gold, Golden" },
  { "Zaam", "Slave" },
  { "Zaan", "Shout, Yell" },
  { "Zah", "Finite" },
  { "Zahkrii", "Sword" },
  { "Zahrahmiik", "Sacrifice" },
  { "Zeim", "Through" },
  { "Zeymah", "Brother, Brothers" },
  { "Zin", "Honor" },
  { "Zind", "Triumph" },
  { "Zoor", "Legend" },
  { "Zorox", "Create" },
  { "Zu'u", "I am" },
  { "Zul", "Voice" },
  { "Zun", "Weapon" },
}

local WORD_FLASH_INTERVAL = 45   -- seconds between flashes (only counts down while not shouting)
local WORD_FLASH_DURATION = 6.0  -- how long each flash stays on screen
local last_word_flash_time = os.time()
local current_word_index   = math.random(#DRAGON_WORDS)

-- ===== Timing & Shout Animation State =====================================
local SHOUT_COOLDOWN   = 300   -- 5 minutes in seconds
local SHOUT_ACTIVE_DUR = 3.0   -- how long the text/rumble animation lasts

-- Set last_shout_time far in the past so the effect triggers IMMEDIATELY on load
local last_shout_time  = os.time() - SHOUT_COOLDOWN

-- ===== Asset loading (once, not per frame) ==============================

local function load_image(filename)
  local ok, surface = pcall(cairo_image_surface_create_from_png, ASSET_DIR .. filename)
  if not ok or surface == nil then
    print("[skyrim_anim] WARNING: failed to load " .. filename .. " -- that element will be skipped")
    return nil
  end
  return surface
end

local card_surface   = load_image('quest_journal_card.png')
local bar_surface    = load_image(BARTEX_FILE)
local arrow_surface  = load_image('arrows_selected.png')
local dragon_surface = load_image('dragon_lair.png')
local surv_warm_surface = BODY_TEMP_ICONS_ENABLED and load_image('Survival_Warm_LINELESS.png') or nil
local surv_cold_surface = BODY_TEMP_ICONS_ENABLED and load_image('Survival_Cold_LINELESS.png') or nil

-- ===== State (eased bar values) ==========================================

local state = {}
for _, b in ipairs(BARS) do
  state[b.name] = { current = 100, target = 100 }
end
local battery_state = { current = 100, target = 100 }

-- ===== Helpers ===========================================================

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function rounded_rect(cr, x, y, w, h, r)
  cairo_new_sub_path(cr)
  cairo_arc(cr, x + w - r, y + r,     r, -math.pi / 2, 0)
  cairo_arc(cr, x + w - r, y + h - r, r, 0, math.pi / 2)
  cairo_arc(cr, x + r,     y + h - r, r, math.pi / 2, math.pi)
  cairo_arc(cr, x + r,     y + r,     r, math.pi, 3 * math.pi / 2)
  cairo_close_path(cr)
end

-- The real bar texture (weapon_enchantment_charge.png) isn't a pill --
-- it's a symmetric trapezoid, full width at the top edge and tapering
-- inward toward the bottom edge. Measured directly from the asset: at
-- the bottom row the inset is ~165px out of the source's 2551px width.
-- BAR_SLANT captures that as a fraction of width so it scales cleanly
-- to whatever w/h we render the bar at.
local BAR_SLANT = 220 / 130

local function bar_shape_path(cr, x, y, w, h)
  local inset = math.min(h * BAR_SLANT, w / 2)
  cairo_new_sub_path(cr)
  cairo_move_to(cr, x, y)
  cairo_line_to(cr, x + w, y)
  cairo_line_to(cr, x + w - inset, y + h)
  cairo_line_to(cr, x + inset, y + h)
  cairo_close_path(cr)
end

-- Draws the card background using a 3-slice technique
local function draw_background(cr, ww, wh)
  if card_surface == nil then return end

  local scale = ww / CARD_W
  local top_src_h = CARD_H * CARD_TOP_FRAC
  local top_dst_h = top_src_h * scale
  local bottom_src_h = CARD_H * (1 - CARD_BOTTOM_FRAC)
  local bottom_dst_h = bottom_src_h * scale
  local mid_dst_h = wh - top_dst_h - bottom_dst_h

  -- top band
  cairo_save(cr)
  cairo_rectangle(cr, 0, 0, ww, top_dst_h)
  cairo_clip(cr)
  cairo_scale(cr, scale, scale)
  cairo_set_source_surface(cr, card_surface, 0, 0)
  cairo_paint(cr)
  cairo_restore(cr)

  -- bottom band
  cairo_save(cr)
  cairo_translate(cr, 0, wh - bottom_dst_h)
  cairo_rectangle(cr, 0, 0, ww, bottom_dst_h)
  cairo_clip(cr)
  cairo_scale(cr, scale, scale)
  cairo_set_source_surface(cr, card_surface, 0, -(CARD_H * CARD_BOTTOM_FRAC))
  cairo_paint(cr)
  cairo_restore(cr)

  -- stretched middle band
  if mid_dst_h > 0 then
    local mid_src_y = top_src_h + 6
    local mid_src_h = 30
    cairo_save(cr)
    cairo_translate(cr, 0, top_dst_h)
    cairo_rectangle(cr, 0, 0, ww, mid_dst_h)
    cairo_clip(cr)
    cairo_scale(cr, scale, mid_dst_h / mid_src_h)
    cairo_set_source_surface(cr, card_surface, 0, -mid_src_y)
    cairo_paint(cr)
    cairo_restore(cr)
  end
end

local function draw_title(cr, ww)
  cairo_select_font_face(cr, TITLE_FONT_FAMILY, CAIRO_FONT_SLANT_NORMAL, TITLE_FONT_WEIGHT)
  cairo_set_font_size(cr, TITLE_FONT_SIZE)
  cairo_set_source_rgba(cr, 1, 1, 1, 1)

  local text = "~ " .. T("Dovahkiin Status") .. " ~"
  local extents = cairo_text_extents_t:create()
  cairo_text_extents(cr, text, extents)
  cairo_move_to(cr, (ww - extents.width) / 2,
              (HEADER_HEIGHT + TITLE_FONT_SIZE) / 2 - 23)
  cairo_show_text(cr, text)
end

-- Colorizes the bar texture and handles the glowing active border. The
-- bar fill and the glow both trace the same trapezoid path as the real
-- bar texture (see bar_shape_path above) -- previously the fill was a
-- plain rectangle (or later, a rounded pill) while the glow was a
-- separate, differently-shaped outline, so neither actually matched the
-- bar art's slanted edges.
local function draw_tinted_texture(cr, x, y, full_w, h, r, g, b, alpha, glow_intensity, fill_percent)
  fill_percent = fill_percent or 1.0   -- 1.0 = full width (for track and glow)

  local draw_w = full_w * fill_percent
  if draw_w < 2 then draw_w = 2 end

  if bar_surface == nil then
    -- fallback
    bar_shape_path(cr, x, y, full_w, h)
    cairo_set_source_rgba(cr, r, g, b, alpha)
    cairo_fill(cr)
    return
  end

  -- === Create tinted full-width texture ===
  local tmp_w, tmp_h = math.ceil(full_w), math.ceil(h)
  local tmp = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, tmp_w, tmp_h)
  local tcr = cairo_create(tmp)

  cairo_save(tcr)
  cairo_scale(tcr, full_w / BARTEX_W, h / BARTEX_H)
  cairo_set_source_surface(tcr, bar_surface, 0, 0)
  cairo_paint_with_alpha(tcr, alpha)
  cairo_restore(tcr)

  cairo_set_operator(tcr, CAIRO_OPERATOR_IN)
  cairo_set_source_rgba(tcr, r, g, b, 1)
  cairo_paint(tcr)
  cairo_destroy(tcr)

  -- === Draw only the filled portion, as its own trapezoid ===
  -- Clip to a trapezoid sized to draw_w (the current fill width), not
  -- full_w -- this is what actually makes the moving fill match the
  -- glow's trapezoid rather than having a straight-cut right edge.
  cairo_save(cr)
  bar_shape_path(cr, x, y, draw_w, h)
  cairo_clip(cr)

  cairo_set_source_surface(cr, tmp, x, y)
  cairo_paint(cr)

  cairo_restore(cr)
  cairo_surface_destroy(tmp)

  -- === Glow / border (always full width) ===
  if glow_intensity and glow_intensity > 0 then
    cairo_save(cr)
    local layers = 5
    for i = layers, 1, -1 do
      local spread = i * 1.8
      local layer_alpha = glow_intensity * (1 - (i - 1) / layers) * 0.85
      bar_shape_path(cr, x - spread, y - spread, full_w + spread * 2, h + spread * 2)
      cairo_set_source_rgba(cr, r, g, b, layer_alpha)
      cairo_set_line_width(cr, 2.4)
      cairo_stroke(cr)
    end

    -- crisp rim
    bar_shape_path(cr, x, y, full_w, h)
    cairo_set_source_rgba(cr, math.min(r + 0.3, 1), math.min(g + 0.3, 1), math.min(b + 0.3, 1), math.min(glow_intensity + 0.2, 1))
    cairo_set_line_width(cr, 1.5)
    cairo_stroke(cr)
    cairo_restore(cr)
  end
end

local function draw_bar_row(cr, y, ww, label, color, current, pulse)
  local r, g, b = color[1], color[2], color[3]

  cairo_select_font_face(cr, FONT_FAMILY, FONT_SLANT_BASE, CAIRO_FONT_WEIGHT_NORMAL)
  cairo_set_font_size(cr, LABEL_FONT_SIZE)
  cairo_set_source_rgba(cr, r, g, b, 1)
  cairo_move_to(cr, PAD_X, y + LABEL_FONT_SIZE)
  cairo_show_text(cr, label .. ":")

  local value_text = string.format("%d%%", math.floor(current + 0.5))
  local extents = cairo_text_extents_t:create()
  cairo_text_extents(cr, value_text, extents)
  cairo_move_to(cr, ww - PAD_X - extents.width, y + LABEL_FONT_SIZE)
  cairo_show_text(cr, value_text)

  local bar_y = y + LABEL_FONT_SIZE + LABEL_TO_BAR_GAP
  local bar_w = ww - PAD_X * 2

  -- empty track (darkened, no glow border)
draw_tinted_texture(cr, PAD_X, bar_y, bar_w, BAR_HEIGHT, 0.25, 0.22, 0.2, 0.55, 0, 1.0)

  -- filled portion with dynamic active glow borders. Baseline raised so
  -- the glow reads clearly even at its dimmest, with a wider pulse swing
  -- for a more noticeable breathing effect. The fill's own alpha pulses
  -- too, so the bar itself brightens slightly in sync with the glow.
  local fill_percent = current / 100
  local glow_val = 0.55 + (pulse * 0.45)
  local fill_alpha = 0.85 + (pulse * 0.15)
  draw_tinted_texture(cr, PAD_X, bar_y, bar_w, BAR_HEIGHT, r, g, b, fill_alpha, glow_val, fill_percent)
end

-- Draws an image surface fit (letterboxed, aspect preserved) inside a
-- size x size square at (x, y) -- used for the Survival_Warm/Cold
-- artwork, which isn't a perfect 1:1 square like arrows_selected.png,
-- so a plain non-uniform cairo_scale would visibly stretch it.
local function draw_fit_icon(cr, x, y, size, surface, sw, sh)
  if surface == nil then return end
  local scale = math.min(size / sw, size / sh)
  local dx = x + (size - sw * scale) / 2
  local dy = y + (size - sh * scale) / 2
  cairo_save(cr)
  cairo_translate(cr, dx, dy)
  cairo_scale(cr, scale, scale)
  cairo_set_source_surface(cr, surface, 0, 0)
  cairo_paint(cr)
  cairo_restore(cr)
end

-- Small hand-drawn (vector, no image asset -- same approach as the moon
-- phase readout above) weather glyphs, colored to read clearly against
-- the dark card rather than a parchment page. `category` is the token
-- skyrim_weather.sh appends after "|" in its output; an empty/unknown
-- category (including the plain stock skyrim_weather.sh, which emits
-- no "|" at all) falls back to a plain diamond, same family as
-- arrows_selected.png. Always available -- doesn't depend on any
-- detected asset or script version, only on the category text itself.
local function draw_weather_icon(cr, cx, cy, size, category)
  local r = size / 2
  cairo_save(cr)
  cairo_translate(cr, cx, cy)

  if category == 'clear' or category == 'hot' then
    local sun = category == 'hot' and { 0.85, 0.35, 0.15 } or { 0.90, 0.75, 0.35 }
    cairo_set_source_rgba(cr, sun[1], sun[2], sun[3], 1)
    for i = 0, 7 do
      local a = i * math.pi / 4
      cairo_move_to(cr, math.cos(a) * r * 0.55, math.sin(a) * r * 0.55)
      cairo_line_to(cr, math.cos(a) * r, math.sin(a) * r)
      cairo_set_line_width(cr, 1.6)
      cairo_stroke(cr)
    end
    cairo_new_sub_path(cr)
    cairo_arc(cr, 0, 0, r * 0.5, 0, 2 * math.pi)
    cairo_fill(cr)

  elseif category == 'cloud' or category == 'overcast' then
    cairo_set_source_rgba(cr, 0.75, 0.75, 0.80, 1)
    cairo_new_sub_path(cr); cairo_arc(cr, -r*0.35, r*0.15, r*0.42, 0, 2*math.pi)
    cairo_new_sub_path(cr); cairo_arc(cr,  r*0.15, -r*0.05, r*0.5, 0, 2*math.pi)
    cairo_new_sub_path(cr); cairo_arc(cr,  r*0.5,  r*0.2, r*0.32, 0, 2*math.pi)
    cairo_fill(cr)

  elseif category == 'rain' or category == 'storm' then
    cairo_set_source_rgba(cr, 0.70, 0.70, 0.75, 1)
    cairo_new_sub_path(cr); cairo_arc(cr, -r*0.2, -r*0.1, r*0.5, 0, 2*math.pi)
    cairo_new_sub_path(cr); cairo_arc(cr,  r*0.3, -r*0.15, r*0.35, 0, 2*math.pi)
    cairo_fill(cr)
    cairo_set_source_rgba(cr, 0.35, 0.55, 0.90, 1)
    cairo_set_line_width(cr, 1.6)
    for _, dx in ipairs({-r*0.3, 0, r*0.35}) do
      cairo_move_to(cr, dx, r*0.35)
      cairo_line_to(cr, dx - r*0.12, r*0.85)
      cairo_stroke(cr)
    end
    if category == 'storm' then
      cairo_set_source_rgba(cr, 0.90, 0.80, 0.25, 1)
      cairo_move_to(cr, r*0.05, r*0.3)
      cairo_line_to(cr, -r*0.15, r*0.7)
      cairo_line_to(cr, r*0.05, r*0.7)
      cairo_line_to(cr, -r*0.1, r*1.05)
      cairo_stroke(cr)
    end

  elseif category == 'snow' or category == 'cold' then
    cairo_set_source_rgba(cr, 0.65, 0.80, 0.95, 1)
    cairo_set_line_width(cr, 1.6)
    for i = 0, 2 do
      local a = i * math.pi / 3
      cairo_move_to(cr, -math.cos(a)*r*0.8, -math.sin(a)*r*0.8)
      cairo_line_to(cr,  math.cos(a)*r*0.8,  math.sin(a)*r*0.8)
      cairo_stroke(cr)
    end

  elseif category == 'fog' then
    cairo_set_source_rgba(cr, 0.75, 0.75, 0.80, 0.9)
    cairo_set_line_width(cr, 2)
    for i, dy in ipairs({-r*0.4, 0, r*0.4}) do
      cairo_move_to(cr, -r*0.75, dy)
      cairo_line_to(cr,  r*0.75, dy)
      cairo_stroke(cr)
    end

  elseif category == 'wind' then
    cairo_set_source_rgba(cr, 0.75, 0.75, 0.80, 1)
    cairo_set_line_width(cr, 1.8)
    for i, dy in ipairs({-r*0.35, r*0, r*0.35}) do
      cairo_move_to(cr, -r*0.8, dy)
      cairo_line_to(cr, r*0.5 - (i%2)*r*0.2, dy)
      cairo_line_to(cr, r*0.7 - (i%2)*r*0.2, dy - r*0.18)
      cairo_stroke(cr)
    end

  elseif category == 'dust' then
    cairo_set_source_rgba(cr, 0.70, 0.55, 0.30, 1)
    for _, p in ipairs({{-r*0.4,-r*0.2},{r*0.1,-r*0.4},{r*0.4,r*0.1},{-r*0.1,r*0.4}}) do
      cairo_new_sub_path(cr)
      cairo_arc(cr, p[1], p[2], r*0.14, 0, 2*math.pi)
      cairo_fill(cr)
    end

  else -- unknown / mist / no-category (stock skyrim_weather.sh) fallback:
       -- a plain diamond, echoing arrows_selected.png
    cairo_set_source_rgba(cr, 0.90, 0.75, 0.35, 1)
    cairo_move_to(cr, 0, -r); cairo_line_to(cr, r, 0)
    cairo_line_to(cr, 0, r); cairo_line_to(cr, -r, 0)
    cairo_close_path(cr)
    cairo_set_line_width(cr, 1.6)
    cairo_stroke(cr)
  end

  cairo_restore(cr)
end
local function draw_icon_row(cr, y, ww, label, value_text, icon_mode, icon_extra)
  local icon_y = y + (ICON_ROW_HEIGHT - ICON_SIZE) / 2
  local drew_custom = false

  if icon_mode == 'weather' then
    draw_weather_icon(cr, PAD_X + ICON_SIZE / 2, icon_y + ICON_SIZE / 2, ICON_SIZE, icon_extra)
    drew_custom = true
  elseif icon_mode == 'temp' and icon_extra ~= nil then
    if icon_extra >= BODY_TEMP_HOT_C and surv_warm_surface ~= nil then
      draw_fit_icon(cr, PAD_X, icon_y, ICON_SIZE, surv_warm_surface, SURV_WARM_W, SURV_WARM_H)
      drew_custom = true
    elseif icon_extra <= BODY_TEMP_COLD_C and surv_cold_surface ~= nil then
      draw_fit_icon(cr, PAD_X, icon_y, ICON_SIZE, surv_cold_surface, SURV_COLD_W, SURV_COLD_H)
      drew_custom = true
    end
  end

  if not drew_custom and arrow_surface ~= nil then
    cairo_save(cr)
    cairo_translate(cr, PAD_X, icon_y)
    cairo_scale(cr, ICON_SIZE / ARROW_W, ICON_SIZE / ARROW_H)
    cairo_set_source_surface(cr, arrow_surface, 0, 0)
    cairo_paint(cr)
    cairo_restore(cr)
  end

  local text_x = PAD_X + ICON_SIZE + ICON_TEXT_GAP

  cairo_select_font_face(cr, FONT_FAMILY, FONT_SLANT_BASE, CAIRO_FONT_WEIGHT_NORMAL)
  cairo_set_font_size(cr, STAT_FONT_SIZE)
  cairo_set_source_rgba(cr, 1, 1, 1, 1)
  cairo_move_to(cr, text_x, y + (ICON_ROW_HEIGHT + STAT_FONT_SIZE) / 2 - 4)
  cairo_show_text(cr, label .. ":")

  local extents = cairo_text_extents_t:create()
  cairo_text_extents(cr, label .. ":", extents)
  local value_max_w = ww - PAD_X - (text_x + extents.width + 12)
  fit_font_size(cr, value_text, STAT_FONT_SIZE, value_max_w)
  cairo_text_extents(cr, value_text, extents)
  cairo_move_to(cr, ww - PAD_X - extents.width, y + (ICON_ROW_HEIGHT + STAT_FONT_SIZE) / 2 - 4)
  cairo_show_text(cr, value_text)
end

-- Handles displaying aligned dates, time, shaking skull, and expanding shout text
local function draw_date_and_dragon(cr, y, ww, pulse)
  cairo_select_font_face(cr, FONT_FAMILY, FONT_SLANT_BASE, CAIRO_FONT_WEIGHT_NORMAL)
  cairo_set_font_size(cr, DATE_FONT_SIZE)
  cairo_set_source_rgba(cr, 1, 1, 1, 1)

  local date_text = localize_date(conky_parse('${execi 60 bash ' .. THEME_DIR .. '/scripts/skyrim_date.sh}'))
  local extents = cairo_text_extents_t:create()
  fit_font_size(cr, date_text, DATE_FONT_SIZE, ww - PAD_X * 2)
  cairo_text_extents(cr, date_text, extents)
  cairo_move_to(cr, (ww - extents.width) / 2, y + DATE_FONT_SIZE)
  cairo_show_text(cr, date_text)

  local time_y = y + DATE_FONT_SIZE + DATE_TO_TIME_GAP
  cairo_set_font_size(cr, TIME_FONT_SIZE)
  local time_text = conky_parse('${time %H:%M:%S}')
  cairo_text_extents(cr, time_text, extents)
  cairo_move_to(cr, (ww - extents.width) / 2, time_y + TIME_FONT_SIZE)
  cairo_show_text(cr, time_text)

  local moon_y = time_y + TIME_FONT_SIZE + TIME_TO_MOON_GAP
  local phase_frac, phase_name = moon_phase()
  draw_moon(cr, moon_y, ww, phase_frac, phase_name)

  -- Determine timing bounds
  local now = os.time()
  local elapsed = now - last_shout_time
  local remaining = SHOUT_COOLDOWN - elapsed

  local shaking = false
  local shake_x, shake_y = 0, 0
  local shout_progress = 0.0

  if elapsed < SHOUT_ACTIVE_DUR then
    -- ACTIVE SHOUT (Shaking HUD)
    shaking = true
    math.randomseed(math.floor(os.clock() * 1000))
    shake_x = math.random(-4, 4)
    shake_y = math.random(-4, 4)
    shout_progress = elapsed / SHOUT_ACTIVE_DUR
  elseif remaining < 0 then
    -- Loop Time Limit Exceeded, trigger next automatic execution cycle
    last_shout_time = now
    elapsed = 0
    remaining = SHOUT_COOLDOWN
  end

  local dragon_y = moon_y + MOON_ROW_HEIGHT + MOON_TO_DRAGON_GAP
  local dragon_cx = ww / 2 + shake_x
  local dragon_cy = dragon_y + DRAGON_HEIGHT / 2 + shake_y

  -- 0. BLUE SHOUT SHOCKWAVE -- a few staggered expanding rings plus a
  -- soft radial glow, centered on the dragon and timed to the same
  -- shout_progress as the rumble/text, so it fades out right as the
  -- shout ends. Drawn before the dragon so the emblem sits on top of it.
  if shaking then
    cairo_save(cr)
    local rings = 3
    for i = 1, rings do
      -- stagger so the rings trail one another like an actual shockwave
      local ring_progress = clamp(shout_progress - (i - 1) * 0.15, 0, 1)
      if ring_progress > 0 then
        local ring_r = (DRAGON_WIDTH * 0.4) + ring_progress * (DRAGON_WIDTH * 1.4)
        local ring_alpha = (1 - ring_progress) * 0.55
        cairo_new_sub_path(cr)
        cairo_arc(cr, dragon_cx, dragon_cy, ring_r, 0, 2 * math.pi)
        cairo_set_source_rgba(cr, 0.35, 0.65, 1.0, ring_alpha)
        cairo_set_line_width(cr, 3)
        cairo_stroke(cr)
      end
    end

    local core_alpha = (1 - shout_progress) * 0.35
    local grad = cairo_pattern_create_radial(dragon_cx, dragon_cy, 2, dragon_cx, dragon_cy, DRAGON_WIDTH)
    cairo_pattern_add_color_stop_rgba(grad, 0, 0.4, 0.7, 1.0, core_alpha)
    cairo_pattern_add_color_stop_rgba(grad, 1, 0.4, 0.7, 1.0, 0)
    cairo_set_source(cr, grad)
    cairo_new_sub_path(cr)
    cairo_arc(cr, dragon_cx, dragon_cy, DRAGON_WIDTH, 0, 2 * math.pi)
    cairo_fill(cr)
    cairo_pattern_destroy(grad)
    cairo_restore(cr)
  end

  -- 1. DRAW THE DRAGON EMBLEM (Shakes when shout is active)
  if dragon_surface ~= nil then
    cairo_save(cr)
    cairo_translate(cr, (ww - DRAGON_WIDTH) / 2 + shake_x, dragon_y + shake_y)
    cairo_scale(cr, DRAGON_WIDTH / DRAGON_W, DRAGON_HEIGHT / DRAGON_H)
    cairo_set_source_surface(cr, dragon_surface, 0, 0)
    cairo_paint(cr)
    cairo_restore(cr)
  end

  -- 2. DRAW THE EXPANDING "FUS RO DAH" SHOUT TEXT BELOW -- otherwise, in
  -- that same space, occasionally flash a random Dragon word and its
  -- English gloss. These are mutually exclusive in time (the word flash
  -- only ever triggers in the "else" branch here), so it can never
  -- overlap or interrupt the shout.
  if shaking and shout_progress < 1.0 then
    cairo_save(cr)
    cairo_select_font_face(cr, SHOUT_FONT_FAMILY, CAIRO_FONT_SLANT_NORMAL, TITLE_FONT_WEIGHT)

    local font_sz = 14 + (shout_progress * 26)
    cairo_set_font_size(cr, font_sz)

    local text_alpha = 1.0 - shout_progress
    cairo_set_source_rgba(cr, 0.9, 0.9, 1.0, text_alpha)

    local shout_text = "FUS  RO  DAH !!!"
    local ext = cairo_text_extents_t:create()
    cairo_text_extents(cr, shout_text, ext)

    local text_y = dragon_y + DRAGON_HEIGHT + (shout_progress * 45) + shake_y
    cairo_move_to(cr, (ww - ext.width) / 2 + shake_x, text_y)
    cairo_show_text(cr, shout_text)

    cairo_restore(cr)
  else
    local flash_elapsed = now - last_word_flash_time
    if flash_elapsed >= WORD_FLASH_INTERVAL then
      last_word_flash_time = now
      current_word_index = math.random(#DRAGON_WORDS)
      flash_elapsed = 0
    end

    if flash_elapsed < WORD_FLASH_DURATION then
      local word = DRAGON_WORDS[current_word_index]
      local progress = flash_elapsed / WORD_FLASH_DURATION
      local flash_alpha = math.sin(progress * math.pi) -- fade in, hold, fade out

      cairo_save(cr)
      cairo_select_font_face(cr, TITLE_FONT_FAMILY, CAIRO_FONT_SLANT_NORMAL, TITLE_FONT_WEIGHT)
      cairo_set_font_size(cr, 22)
      cairo_set_source_rgba(cr, 0.85, 0.75, 0.4, flash_alpha)

      local gloss = (TR.dragon_words and TR.dragon_words[word[1]]) or word[2]
      local flash_text = word[1] .. "  --  " .. gloss
      local ext = cairo_text_extents_t:create()
      fit_font_size(cr, flash_text, 22, ww - PAD_X * 2)
      cairo_text_extents(cr, flash_text, ext)

      local text_y = dragon_y + DRAGON_HEIGHT + 24
      cairo_move_to(cr, (ww - ext.width) / 2, text_y)
      cairo_show_text(cr, flash_text)
      cairo_restore(cr)
    end
  end
end

local function draw_aura(cr, ww, wh, danger, pulse)
  local r = 0.2 + danger * 0.75
  local g = 0.8 - danger * 0.65
  local b = clamp(0.3 - danger * 0.3, 0, 1)

  local base_alpha = 0.30 + pulse * 0.25
  local layers = 4
  for i = 1, layers do
    local inset = (i - 1) * 3
    local alpha = base_alpha * (1 - (i - 1) / layers)
    rounded_rect(cr, inset, inset, ww - inset * 2, wh - inset * 2, 14)
    cairo_set_source_rgba(cr, r, g, b, alpha)
    cairo_set_line_width(cr, 2)
    cairo_stroke(cr)
  end
end

local function draw_critical_overlay(cr, ww, wh, pulse)
  local alpha = 0.10 + pulse * 0.14

  local grad = cairo_pattern_create_radial(ww / 2, wh / 2, wh * 0.15, ww / 2, wh / 2, wh * 0.8)
  cairo_pattern_add_color_stop_rgba(grad, 0, 0.6, 0, 0, 0)
  cairo_pattern_add_color_stop_rgba(grad, 1, 0.6, 0, 0, alpha)
  cairo_set_source(cr, grad)
  cairo_rectangle(cr, 0, 0, ww, wh)
  cairo_fill(cr)
  cairo_pattern_destroy(grad)

  local text = T("A resource is critically low")
  cairo_select_font_face(cr, FONT_FAMILY, FONT_SLANT_BASE, CAIRO_FONT_WEIGHT_NORMAL)
  cairo_set_font_size(cr, 14)
  cairo_set_source_rgba(cr, 1, 0.3, 0.3, 0.5 + pulse * 0.4)

  local extents = cairo_text_extents_t:create()
  cairo_text_extents(cr, text, extents)
  cairo_move_to(cr, (ww - extents.width) / 2, 16)
  cairo_show_text(cr, text)
end

-- ===== Entry point =======================================================

-- Same approach as the Parchment Edition: current conky provides
-- conky_surface() as the backend-agnostic way to get a drawing surface,
-- and no longer defines cairo_xlib_surface_create unless the separate
-- cairo_xlib module is loaded. Prefer conky_surface() when it exists;
-- fall back to the xlib path for older conky builds. Conky owns and
-- reuses the surface conky_surface() returns, so it must NOT be
-- destroyed here.
pcall(require, 'cairo_xlib')

local function get_draw_surface()
  if conky_window == nil then return nil end
  local ww, wh = conky_window.width, conky_window.height
  if ww == nil or wh == nil or ww == 0 or wh == 0 then return nil end

  if conky_surface ~= nil then
    local cs = conky_surface()
    if cs == nil then return nil end
    return cs, ww, wh, false -- false = conky owns this surface, don't destroy it
  end

  if conky_window.display == nil or cairo_xlib_surface_create == nil then return nil end
  local cs = cairo_xlib_surface_create(conky_window.display, conky_window.drawable, conky_window.visual, ww, wh)
  return cs, ww, wh, true -- true = we created it, we must destroy it
end

local function main_draw_impl()
  local cs, ww, wh, owns_surface = get_draw_surface()
  if cs == nil then return end

  local cr = cairo_create(cs)

  draw_background(cr, ww, wh)
  draw_title(cr, ww)

  local y = HEADER_HEIGHT + HEADER_PAD_AFTER
  local worst = 100
  local pulse = (math.sin(os.clock() * 5.5) + 1) / 2 -- High speed calculation for rendering glowing aura speed

  for _, bar in ipairs(BARS) do
    local s = state[bar.name]
    local raw = tonumber(conky_parse(bar.expr)) or 0
    local remaining = clamp(100 - raw, 0, 100)
    s.target = remaining
    s.current = s.current + (s.target - s.current) * EASE_FACTOR

    draw_bar_row(cr, y, ww, bar.label, bar.color, s.current, pulse)
    if s.current < worst then worst = s.current end
    y = y + ROW_HEIGHT
  end

  -- Only add spacing and draw if a battery actually exists on this hardware
  if battery_exists() then
    y = y + SECTION_GAP
    local raw = tonumber(conky_parse('${battery_percent BAT0}')) or 100
    battery_state.target = clamp(raw, 0, 100)
    battery_state.current = battery_state.current + (battery_state.target - battery_state.current) * EASE_FACTOR
    draw_bar_row(cr, y, ww, T('Potions Remaining'), { 0.75, 0.25, 0.85 }, battery_state.current, pulse)
    y = y + BATTERY_ROW_HEIGHT
  end

  -- Standard single gap before starting the stat icons list
  y = y + SECTION_GAP

  for _, line in ipairs(STAT_LINES) do
    local raw_value = conky_parse(line.expr)
    -- Safe against both script generations: the enhanced skyrim_weather.sh
    -- emits "flavor|category"; the stock one just emits "flavor". Either
    -- way, only the part before the "|" (if any) is ever shown as text;
    -- whatever follows it (empty string if there's no "|" at all) is the
    -- category token draw_weather_icon uses to pick its glyph.
    local display_value, category = raw_value:match('^([^|]*)|?(.*)$')
    display_value = display_value or raw_value
    local icon_extra = (line.icon == 'weather') and category or tonumber(display_value)
    display_value = T(display_value)
    if line.localize then
      display_value = line.localize(display_value)
    end
    draw_icon_row(cr, y, ww, line.label, display_value .. line.suffix, line.icon, icon_extra)
    y = y + ICON_ROW_HEIGHT
  end

  y = y + SECTION_GAP

  draw_date_and_dragon(cr, y, ww, pulse)

  local danger = clamp(1 - (worst / 100), 0, 1)
  draw_aura(cr, ww, wh, danger, pulse)
  if worst < CRIT_THRESHOLD then
    draw_critical_overlay(cr, ww, wh, pulse)
  end

  cairo_destroy(cr)
  if owns_surface then
    cairo_surface_destroy(cs)
  end
end

function conky_main_draw()
  local ok, err = pcall(main_draw_impl)
  if not ok then
    print("[skyrim_anim] draw error: " .. tostring(err))
  end
end
