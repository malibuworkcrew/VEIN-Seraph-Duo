-- All times in world seconds, distances in metres. No frame-count timers.
local cfg = require("seraph_config")
local R = {}
local floor, min, max = math.floor, math.min, math.max

function R.range(level)
    return cfg.baseRange + cfg.metresPerLevel * max(0, floor(level))
end

function R.new(level, now)
    return { level=level, capacity=R.range(level), charge=R.range(level),
        shots=cfg.phaserShots, phaserReady=0, bladeReady=0, switchReady=0,
        phase="ground", lastTime=now, shieldEnd=0, shieldReady=0, smiteReady=0 }
end

function R.level(s, level)
    local cap=R.range(level)
    s.charge=min(cap, max(0, s.charge + cap - s.capacity))
    s.level, s.capacity=level,cap
end

function R.distance(a,b)
    local x,y,z=a.X-b.X, a.Y-b.Y, a.Z-b.Z
    return math.sqrt(x*x+y*y+z*z)/100
end

function R.begin(s, pos, now)
    if s.phase~="ground" or s.charge<min(5,s.capacity) then return false end
    s.phase, s.lastPos, s.started="flight",pos,now
    s.stalled, s.warned=0,false
    return true
end

function R.travel(s, pos, down, dt)
    assert(s.phase=="flight")
    local moved=R.distance(pos,s.lastPos)
    s.charge=max(0,s.charge-moved)
    local blocked=down and math.abs(s.lastPos.Z-pos.Z)<0.5
    s.stalled=blocked and (s.stalled+dt) or 0
    s.lastPos=pos
    if s.charge==0 then return "spent" end
    if s.stalled>0.28 then return "land" end
    if not s.warned and s.charge<=min(20,s.capacity*0.25) then
        s.warned=true
        return "low"
    end
end

function R.grounded(s,dt)
    s.phase, s.lastPos="ground",nil
    s.charge=min(s.capacity,s.charge+dt*s.capacity/cfg.rechargeSeconds)
end

function R.velocity(yaw,fwd,right,up)
    local a=math.rad(yaw)
    local k=100*cfg.speed/max(1,math.sqrt(fwd*fwd+right*right+up*up))
    return { X=k*(math.cos(a)*fwd-math.sin(a)*right),
             Y=k*(math.sin(a)*fwd+math.cos(a)*right),
             Z=k*up*cfg.verticalSpeed/cfg.speed }
end

function R.status(s,now)
    local function cd(t)
        if t<=now then return "ready" end
        if t-now<1 then return ("%.1fs"):format(math.ceil((t-now)*10)/10) end
        return math.ceil(t-now).."s"
    end
    local guard=s.shieldEnd>now and "active" or cd(s.shieldReady)
    return ("Agility %d  |  %.1f/%.1f m  |  Shield %s  |  Smite %s  |  Phaser %d/%d"):format(
        s.level,s.charge,s.capacity,guard,cd(s.smiteReady),s.shots,cfg.phaserShots)
end
return R
