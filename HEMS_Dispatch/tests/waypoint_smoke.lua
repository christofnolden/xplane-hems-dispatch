-- Run from the release root: lua HEMS_Dispatch/tests/waypoint_smoke.lua
HEMS = {
    config = { moving_map = {} },
    geo = dofile("HEMS_Dispatch/modules/geo.lua"),
    osm = dofile("HEMS_Dispatch/modules/osm.lua"),
    log = function() end,
    rescuex = { destroy_scene = function() error("Unexpected scene destruction") end },
    ui = { show_info = function() end },
}
LATITUDE, LONGITUDE, HEADING = 50.92, 6.08, 0
get = function(path) if path:find("groundspeed", 1, true) then return 50 end return HEADING end
local map = dofile("HEMS_Dispatch/modules/movingmap.lua")
HEMS.movingmap = map
local mission = dofile("HEMS_Dispatch/modules/mission.lua")
local function up(fn, name)
    for i = 1, 100 do
        local n, v = debug.getupvalue(fn, i)
        if not n then break end
        if n == name then return v end
    end
    error("Missing upvalue " .. name)
end
local function near(a, b) assert(math.abs(a - b) < 1e-8, tostring(a).." ~= "..tostring(b)) end
local function no_waypoint() assert(not map.waypoint_target and not map.waypoint_route_start) end
local toolbar = up(map.build_window, "draw_toolbar")
local action = up(toolbar, "toolbar_action")
local canvas = up(map.build_window, "draw_map_canvas")
local click = up(canvas, "handle_custom_map_click")
local update = up(map.set_custom_waypoint, "update_nav")
local project = up(canvas, "map_point")
local cx, cy = HEMS.osm.latlon_to_world_px(50.92, 6.08, map.zoom)
local target_lat, target_lon = HEMS.osm.world_px_to_latlon(cx + 38, cy + 22, map.zoom)
local pressed, released, mx, my
imgui = {
    IsMouseClicked = function() return pressed end,
    IsMouseReleased = function() return released end,
    GetMousePos = function() return mx, my end,
    IsWindowHovered = function() return true end,
}
local function pick(angle)
    map.map_rotation_deg = angle
    map.map_rotation_cos = math.cos(math.rad(angle))
    map.map_rotation_sin = math.sin(math.rad(angle))
    mx, my = project(target_lat, target_lon, cx, cy, map.zoom, 0, 0, 800, 600)
    action("waypoint")
    assert(map.custom_pick_type == "waypoint")
    pressed, released = true, false; click(0,0,800,600,cx,cy)
    pressed, released = false, true; click(0,0,800,600,cx,cy)
    assert(not map.custom_pick_type and not HEMS.active_mission)
    near(map.waypoint_target.lat, target_lat); near(map.waypoint_target.lon, target_lon)
    assert(map.nav.target_kind == "waypoint" and map.nav.eta_seconds > 0)
end
pick(0); pick(67)
local start = map.waypoint_route_start
local old_dist = map.nav.distance_nm
LATITUDE = 50.90; update(true)
assert(map.waypoint_route_start == start and map.nav.distance_nm ~= old_dist)
assert(not map.set_custom_waypoint(0/0, 0)); assert(map.waypoint_route_start == start)
-- Drag and overlay clicks cannot replace the existing waypoint.
action("waypoint"); pressed, released = true, false; click(0,0,800,600,cx,cy)
map.custom_mouse_moved = true
pressed, released = false, true; click(0,0,800,600,cx,cy)
assert(map.waypoint_route_start == start and map.custom_pick_type == "waypoint")
mx,my=20,20; pressed,released=true,false; click(0,0,800,600,cx,cy)
pressed,released=false,true; click(0,0,800,600,cx,cy)
assert(map.waypoint_route_start == start)
-- End via existing deferred action, without touching RescueX or mission output.
HEMS.request_action = function(name) assert(name == "end_mission"); mission.end_mission(true); return true end
action("end"); no_waypoint(); assert(not map.nav.target_kind and not map.custom_pick_type)
assert(map.set_custom_waypoint(51,6)); assert(map.set_hospital_target({lat=51.1,lon=6.1,name="Test"})); no_waypoint()
assert(map.clear_hospital_target()); assert(not map.nav.target_kind)
assert(map.set_custom_waypoint(51,6)); map.base_position={lat=50.9,lon=6.1}; assert(map.toggle_direct_to_base()); no_waypoint()
assert(map.toggle_direct_to_base()); assert(not map.nav.target_kind)
HEMS.active_mission={lat=51.2,lon=6.2,name="Test mission"}
assert(map.set_custom_waypoint(51,6)); assert(HEMS.active_mission and map.nav.target_kind=="waypoint")
assert(map.set_direct_to_active_mission()); no_waypoint(); assert(map.nav.target_kind=="mission")
assert(map.set_custom_waypoint(51,6)); assert(map.clear_navigation_override()); no_waypoint(); assert(map.nav.target_kind=="mission")
-- Existing mission confirmation still controls whether the rescue scene ends.
assert(map.set_custom_waypoint(51,6)); action("end")
assert(map.dialog and map.dialog.action == "end" and HEMS.active_mission and map.waypoint_target)
local confirmed = up(up(canvas, "draw_map_dialog"), "confirm_dialog_action")
local ended = 0
HEMS.rescuex.destroy_scene = function() ended = ended + 1 end
mission.write_idle_output = function() end
confirmed("end"); no_waypoint(); assert(not HEMS.active_mission and not map.nav.target_kind and ended == 1)
-- Both mission-generation paths clear the waypoint before planning/searching.
HEMS.initialized = true
HEMS.config = dofile("HEMS_Dispatch/config.lua")
HEMS.util = dofile("HEMS_Dispatch/modules/util.lua")
HEMS.rescuex.plan_scene = function() no_waypoint(); error("TEST_STOP_AT_SCENE_PLANNING") end
local function stops_at_planning(fn, options)
    assert(map.set_custom_waypoint(51,6))
    local ok, err = pcall(fn, options)
    assert(not ok and tostring(err):find("TEST_STOP_AT_SCENE_PLANNING", 1, true), tostring(err))
    no_waypoint()
end
stops_at_planning(mission.new_mission, {})
stops_at_planning(mission.new_custom_mission, {lat=50.92,lon=6.08,mission_id="medical"})
print("PASS: exact North/Heading-Up waypoint selection, fixed route, drag/overlay exclusion, mission lifecycle and route replacement")
