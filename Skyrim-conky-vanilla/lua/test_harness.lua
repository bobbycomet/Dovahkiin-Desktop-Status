-- Stub out conky's cairo module and runtime globals so we can execute
-- skyrim_anim.lua's logic outside of actual conky/X11, just to catch
-- Lua-level bugs (typos, nil arithmetic, bad table access, etc).

package.loaded['cairo'] = {}

local function noop() end

_G.cairo_xlib_surface_create = function() return {} end
_G.cairo_create = function() return {} end
_G.cairo_destroy = noop
_G.cairo_surface_destroy = noop
_G.cairo_new_sub_path = noop
_G.cairo_arc = noop
_G.cairo_close_path = noop
_G.cairo_set_source_rgba = noop
_G.cairo_fill = noop
_G.cairo_save = noop
_G.cairo_restore = noop
_G.cairo_clip = noop
_G.cairo_rectangle = noop
_G.cairo_set_line_width = noop
_G.cairo_move_to = noop
_G.cairo_line_to = noop
_G.cairo_stroke = noop
_G.cairo_translate = noop
_G.cairo_scale = noop
_G.cairo_set_operator = noop
_G.cairo_paint = noop
_G.cairo_paint_with_alpha = noop
_G.cairo_pattern_create_linear = function() return {} end
_G.cairo_pattern_create_radial = function() return {} end
_G.cairo_pattern_add_color_stop_rgba = noop
_G.cairo_set_source = noop
_G.cairo_set_source_surface = noop
_G.cairo_pattern_destroy = noop
_G.cairo_select_font_face = noop
_G.cairo_set_font_size = noop
_G.cairo_show_text = noop
_G.cairo_text_extents = function(cr, text, ext) ext.width = #text * 7 end
_G.CAIRO_FONT_SLANT_NORMAL = 0
_G.CAIRO_FONT_WEIGHT_BOLD = 1
_G.CAIRO_FONT_WEIGHT_NORMAL = 0
_G.CAIRO_OPERATOR_IN = 1
_G.CAIRO_OPERATOR_OVER = 2
_G.cairo_text_extents_t = { create = function() return { width = 0 } end }
_G.CAIRO_FORMAT_ARGB32 = 0
_G.cairo_image_surface_create = function() return {} end

-- Image loading: succeed for everything except one deliberately-missing
-- filename, so both the happy path and the "asset failed to load"
-- fallback path get exercised.
_G.cairo_image_surface_create_from_png = function(path)
  if path:find('missing_asset') then
    error("simulated missing file: " .. path)
  end
  return { __fake_surface = path }
end

_G.conky_window = { display = 1, drawable = 1, visual = 1, width = 460, height = 900 }

-- Simulate a few update cycles with different fake sensor readings,
-- including a "critical" low-stamina case, to exercise every code path.
local fake_values = {
  ['${cpu cpu0}'] = 20,
  ['${memperc}'] = 40,
  ['${fs_used_perc /}'] = 55,
  ['${uptime}'] = '1d 2h 3m',
  ['${processes}'] = '210',
  ['${top name 1}'] = 'firefox',
  ['${battery_percent BAT0}'] = 87,
  ['${time %H:%M:%S}'] = '13:37:00',
}
local frame = 0
_G.conky_parse = function(expr)
  if expr:find('skyrim_gpu') then return "33" end
  if expr:find('skyrim_temp') then return "57" end
  if expr:find('skyrim_net') then return "123KB/s / 45KB/s" end
  if expr:find('skyrim_date') then return "Turdas, Sun's Height 14" end
  if expr == '${memperc}' then
    frame = frame + 1
    -- push memory usage up to 90% after a few frames to trigger critical state
    if frame > 5 then return "92" end
    return "40"
  end
  return tostring(fake_values[expr] or 0)
end

dofile('lua/skyrim_anim.lua')

for i = 1, 10 do
  conky_main_draw()
end

print("SMOKE TEST OK - no Lua runtime errors across 10 simulated frames")
