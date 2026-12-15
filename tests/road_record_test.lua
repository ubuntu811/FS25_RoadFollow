dofile("tests/stubs.lua")
Logging = { info = function() end }
dofile("../FS25_whatAmILookingAt/scripts/WailaPathStore.lua")
if WailaPathStore.snapEnds == nil then print("road_record_test: skipped, the WAILA next door is too old to record with") os.exit(0) end          -- (the public one, on CI)

g_currentModName = "FS25_RoadFollow"
addConsoleCommand = function() end
Drivable = { CRUISECONTROL_STATE_OFF = 0 }
Lights = { TURNLIGHT_OFF = 0, TURNLIGHT_LEFT = 1, TURNLIGHT_RIGHT = 2, TURNLIGHT_HAZARD = 3 }
local driveCalls = {}
AIVehicleUtil = { driveToPoint = function(vehicle, dt, acceleration, allowed, forwards, pX, pZ, maxSpeed)
    driveCalls[#driveCalls + 1] = { pX = pX, pZ = pZ }
end }
getTerrainHeightAtWorldPos = function() return 100 end
g_terrainNode = 1
local warnings = {}
g_currentMission = {
    showBlinkingWarning = function(_, text) warnings[#warnings + 1] = text end,
    wailaPaths = WailaPathStore,
    wailaTrailTracer = { sampleDrivable = function(x, z) return math.abs((math.floor(z / 2) + 0.5) * 2) <= 3 and 2 or 0 end, hasDrivableData = function() return true end },
}
-- input: what the game was told about the R action
InputAction = { ROADFOLLOW_RECORD = "ROADFOLLOW_RECORD" }
local actionState = { active = nil, text = nil }
g_inputBinding = {
    setActionEventActive = function(_, _, active) actionState.active = active end,
    setActionEventTextVisibility = function() end,
    setActionEventText = function(_, _, text) actionState.text = text end,
}
g_i18n = { getText = function(_, name) return name end }

dofile("scripts/RoadCenterline.lua")
dofile("scripts/RoadSupervisor.lua")
dofile("scripts/RoadMeander.lua")
dofile("scripts/RoadFollow.lua")
dofile("scripts/RoadLead.lua")
dofile("scripts/RoadFieldCourse.lua")
dofile("scripts/RoadMapper.lua")

local current
getWorldTranslation = function() return current.pos[1], 100, current.pos[2] end
localDirectionToWorld = function() return current.heading[1], 0, current.heading[2] end
worldToLocal = function(_, wx, _, wz)
    local dx, dz = wx - current.pos[1], wz - current.pos[2]
    local fx, fz = current.heading[1], current.heading[2]
    return dx * -fz + dz * fx, 0, dx * fx + dz * fz
end
local drawnLines = 0
drawDebugLine = function() drawnLines = drawnLines + 1 end

local superCalls = 0
local function superFunc() superCalls = superCalls + 1 end
local function specOf(v) return v["spec_FS25_RoadFollow.roadFollow"] end

local function newVehicle(x, z)
    local v = { pos = { x, z }, heading = { 1, 0 }, speed = 30, isServer = true, movingDirection = 1 }
    v["spec_FS25_RoadFollow.roadFollow"] = {
        isActive = false, actionEvents = { ROADFOLLOW_RECORD = { actionEventId = 7 } },
        assist = { engaged = false, goodScans = 0, badMs = 0, scanMs = 0, steerGraceMs = 0, result = nil, warned = false, broken = false, sup = RoadSupervisor.new(), saturated = false, meander = RoadMeander.new(), intent = nil, intentMs = 0 },
    }
    v.spec_drivable = { cruiseControl = { state = 1, speed = 40 } }
    v.getAISteeringNode = function() return "s" end
    v.getAIDirectionNode = function() return "d" end
    v.getLastSpeed = function(self) return self.speed end
    v.getSpeedLimit = function() return 60, true end
    v.getCruiseControlMaxSpeed = function() return 50 end
    v.getCruiseControlSpeed = function(self) return self.spec_drivable.cruiseControl.speed end
    v.getName = function() return "tractor" end
    v.getRootVehicle = function(self) return self end
    v.setTurnLightState = function(self, state) self.turnState = state end
    v.setCruiseControlState = function(self, state) self.spec_drivable.cruiseControl.state = state end
    v.getIsRoadFollowActive = function() return false end
    v.scanRoadAhead = RoadFollow.scanRoadAhead
    return v
end

local function run(vehicle, ms)
    current = vehicle
    superCalls, driveCalls = 0, {}
    for _ = 1, ms / 16 do
        RoadFollow.updateVehiclePhysics(vehicle, superFunc, 0, 0, false, 16)
        RoadFollow.onUpdate(vehicle, 16, true)
    end
end

-- drives `metres` east in 1 m steps (the player drives: physics is the game's), one update per step
local function driveEast(vehicle, metres, direction)
    current = vehicle
    vehicle.movingDirection = direction or 1
    for _ = 1, metres do
        vehicle.pos[1] = vehicle.pos[1] + (direction or 1)
        RoadFollow.updateVehiclePhysics(vehicle, superFunc, 0, 0, false, 16)
        RoadFollow.onUpdate(vehicle, 16, true)
    end
    vehicle.movingDirection = 1
end

-- an older WAILA (1.2.0: a recorder of another shape): the key refuses, no script error
do
    local older = {}
    for k, value in pairs(WailaPathStore) do older[k] = value end
    older.snapEnds, older.newRecorder = nil, function() return {} end
    g_currentMission.wailaPaths = older
    local old = newVehicle(0, 0)
    run(old, 200)
    local ok = pcall(RoadFollow.actionEventRecord, old)
    check("an older WAILA: the record key says so and starts nothing", ok and specOf(old).recording == nil)
    g_currentMission.wailaPaths = WailaPathStore
end

-- driving yourself (cruise control off): the key records from the start
local v = newVehicle(0, 0)
v.spec_drivable.cruiseControl.state = 0
run(v, 200)
check("driving yourself: the record key is live, 'record this road'", actionState.active == true and actionState.text == "ROADFOLLOW_RECORD_START")
RoadFollow.actionEventRecord(v)
check("... a press starts a recording with the assist off", specOf(v).recording ~= nil)
driveEast(v, 30)
RoadFollow.actionEventRecord(v)
check("... and the second press saves it", specOf(v).recording == nil and WailaPathStore.count() == 1 and math.abs(WailaPathStore.length(WailaPathStore.getAll()[1].points) - 30) < 1e-6)
WailaPathStore.clear()

-- the assist drives: the key takes over
v = newVehicle(0, 0)
run(v, 800)
check("(the assist drives)", specOf(v).assist.engaged == true and #driveCalls > 0)
check("assist driving: the key is live too", actionState.active == true and actionState.text == "ROADFOLLOW_RECORD_START")

-- the key while the assist drives: the player has the wheel, the road is recorded
RoadFollow.actionEventRecord(v)
check("the key starts a recording", specOf(v).recording ~= nil)
run(v, 200)
check("... the assist lets go and stays off (the game's physics: cruise control only)", specOf(v).assist.engaged == false and #driveCalls == 0 and superCalls > 0)
check("... it says why", specOf(v).assist.status == "recording: you drive")
check("... the key now says 'stop and save'", actionState.active == true and actionState.text == "ROADFOLLOW_RECORD_STOP")
drawnLines = 0
driveEast(v, 60)
check("driving 60 m keeps a point every 2 m", #specOf(v).recording.recorder.points == 31)
check("the trail so far is drawn", drawnLines > 0)
driveEast(v, 8, -1)
check("reversing adds nothing", #specOf(v).recording.recorder.points == 31)
driveEast(v, 30)
RoadFollow.actionEventRecord(v)
local paths = WailaPathStore.getAll()
check("the key again: the recording is over", specOf(v).recording == nil)
check("... one path in WAILA's store: recorded, two-way, 4 m, from RoadFollow", #paths == 1 and paths[1].kind == "recorded" and paths[1].oneWay == false and paths[1].width == 4 and paths[1].source == "RoadFollow")
check("... a straight drive is stored as its two ends", #paths[1].points == 2 and paths[1].points[1][1] == 0 and paths[1].points[2][1] == 82)
check("... and the player is told", warnings[#warnings]:find("recorded road saved, 82 m") ~= nil)
run(v, 800)
check("the recording over, cruise control still on: the assist takes the wheel again", specOf(v).assist.engaged == true and #driveCalls > 0)

-- stopped in the middle, started again near the end: it carries on that road
local before = WailaPathStore.count()
local firstId = WailaPathStore.getAll()[1].id
v.pos = { 90, 3 }          -- (8 m past the end at 82, a bit to the side: moved some other things meanwhile)
run(v, 800)
RoadFollow.actionEventRecord(v)
check("starting near the end of a recorded road: it says it carries on", specOf(v).recording ~= nil and specOf(v).recording.continues ~= nil and warnings[#warnings]:find("carrying on") ~= nil)
driveEast(v, 40)
RoadFollow.actionEventRecord(v)
local carried = WailaPathStore.get(firstId)
check("... stopping: still one path with the same id, now longer", WailaPathStore.count() == before and carried ~= nil and WailaPathStore.length(carried.points) > 120 and carried.points[1][1] == 0)
check("... and the player is told", warnings[#warnings]:find("carried on") ~= nil)

-- a recording too short to keep
WailaPathStore.clear()
RoadFollow.actionEventRecord(v)
driveEast(v, 6)
RoadFollow.actionEventRecord(v)
check("6 m: dropped, nothing stored, the player is told", WailaPathStore.count() == 0 and warnings[#warnings]:find("dropped") ~= nil)

-- the ends join a stored road beside them
WailaPathStore.clear()
WailaPathStore.add({ points = { { 145, -50 }, { 145, 50 } }, kind = "spline", transient = true })      -- a crossing road 5 m past where the recording ends
v.pos = { 100, 0 }
run(v, 800)
RoadFollow.actionEventRecord(v)
driveEast(v, 40)
RoadFollow.onLeaveVehicle(v)
local recorded = nil
for _, p in ipairs(WailaPathStore.getAll()) do if p.kind == "recorded" then recorded = p end end
check("leaving the vehicle ends the recording and keeps it", specOf(v).recording == nil and recorded ~= nil)
check("the end got the crossing road's closest point added, the start (nothing near) did not", recorded ~= nil and #recorded.points == 3 and recorded.points[1][1] == 100 and recorded.points[3][1] == 145 and recorded.points[3][2] == 0)

-- no WAILA store: the key says so, nothing breaks
g_currentMission.wailaPaths = nil
v = newVehicle(0, 0)
run(v, 800)
RoadFollow.actionEventRecord(v)
check("no path store: no recording, a message", specOf(v).recording == nil and warnings[#warnings]:find("newer WAILA") ~= nil)
finish("road_record_test")
