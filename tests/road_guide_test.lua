dofile("tests/stubs.lua")
-- RoadFollow.guide: the road ahead of any body, for other mods (HorseDynamics steers a driven horse with it)
g_currentModName = "FS25_RoadFollow"
addConsoleCommand = function() end
getTerrainHeightAtWorldPos = function() return 100 end
g_terrainNode = 1
local function sample(x, z)
    local cz = (math.floor(z / 2) + 0.5) * 2
    return math.abs(cz) <= 3 and 2 or 0
end
g_currentMission = { wailaTrailTracer = { sampleDrivable = sample, hasDrivableData = function() return true end } }
dofile("scripts/RoadCenterline.lua")
dofile("scripts/RoadSupervisor.lua")
dofile("scripts/RoadMeander.lua")
dofile("scripts/RoadFollow.lua")

local passed, failed = 0, 0
local function check(name, ok) if ok then passed = passed + 1 else failed = failed + 1; print("  FAIL " .. name) end end

local g = RoadFollow.guide(0, 0.8, 1, 0, 5)
check("on a road: a line comes back", g ~= nil and #g.points >= 6 and g.mode == "auto")
check("... it runs ahead along the road, near its middle", g ~= nil and g.points[#g.points][1] > 20 and math.abs(g.points[#g.points][2]) < 1.5)
check("the road's width is given", g ~= nil and g.width ~= nil and g.width > 3)
check("in an open field: nothing", RoadFollow.guide(0, 40, 1, 0, 5) == nil)
local tracer = g_currentMission.wailaTrailTracer
tracer.hasDrivableData = function() return false end
check("no map data: nothing", RoadFollow.guide(0, 0.8, 1, 0, 5) == nil)
tracer.hasDrivableData = function() return true end
local reg = io.open("scripts/register.lua"):read("*a")
check("published for other mods through g_currentMission", reg:find("g_currentMission.roadFollowGuide = RoadFollow.guide", 1, true) ~= nil)
print(string.format("road_guide_test: %d/%d passed", passed, passed + failed))
os.exit(failed == 0 and 0 or 1)
