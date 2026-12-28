-- Two movement roles. The listen host charges distance using authoritative
-- locations. Only the pilot contributes movement input. UE's own movement
-- component handles acceleration, collision, replication and correction.
local U=require("seraph_ue")
local R=require("seraph_rules")
local cfg=require("seraph_config")
local F={}
local WALK,NAV,FALL,FLY=1,2,3,5
local function ground(mode) return mode==WALK or mode==NAV end

local function sync(c)
    if c.remote then U.safe("movement replication",U.trace,c,"ForceNetUpdate",function() c.pawn:ForceNetUpdate() end) end
end
local function restore(c)
    local m=c.move
    if U.valid(m) then
        if c.oldSpeed~=nil then m.MaxFlySpeed=c.oldSpeed end
        if c.oldBrake~=nil then m.BrakingDecelerationFlying=c.oldBrake end
        if c.oldGravity~=nil then m.GravityScale=c.oldGravity end
        if c.oldAir~=nil then m.AirControl=c.oldAir end
    end
    if c.oldDamage~=nil and U.valid(c.pawn) then c.pawn.FallDamageMultiplier=c.oldDamage end
    c.oldDamage,c.oldSpeed,c.oldBrake,c.oldGravity,c.oldAir=nil,nil,nil,nil,nil
    c.state.phase="ground"
    c.state.lastPos=nil
    c.phaseAt=nil
end
function F.release(c)
    if c.state.phase=="flight" and U.valid(c.move) and c.move.MovementMode==FLY then
        U.safe("leave flight",U.trace,c,"release flight",function() c.move:SetMovementMode(FALL,0) end)
    end
    restore(c)
end

local function protect(c)
    -- Only the authoritative world owns fall damage.
    if not c.guest and c.oldDamage==nil then
        c.oldDamage=c.pawn.FallDamageMultiplier
        if c.oldDamage~=nil then c.pawn.FallDamageMultiplier=0 end
    end
end
local function fly(c,now,speed)
    local m=c.move
    protect(c)
    if c.oldSpeed==nil then c.oldSpeed=m.MaxFlySpeed end
    if c.oldBrake==nil then c.oldBrake=m.BrakingDecelerationFlying end
    m.MaxFlySpeed=100*speed
    m.BrakingDecelerationFlying=4200
    U.trace(c,"SetMovementMode flight",function() m:SetMovementMode(FLY,0) end)
    if m.MovementMode~=FLY then restore(c);return false end
    c.state.phase,c.phaseAt,c.speed="flight",now,speed
    sync(c)
    return true
end
local function descend(c,now)
    local m=c.move
    if c.state.phase=="glide" then return end
    if m.MovementMode~=FLY and m.MovementMode~=FALL then restore(c);return end
    protect(c)
    c.oldGravity,c.oldAir=m.GravityScale,m.AirControl
    m.GravityScale=0.22
    m.AirControl=0
    U.trace(c,"StopMovementImmediately",function() m:StopMovementImmediately() end)
    if m.MovementMode==FLY then
        U.trace(c,"SetMovementMode descent",function() m:SetMovementMode(FALL,0) end)
    end
    c.state.phase,c.phaseAt="glide",now
    sync(c)
end
local function steer(c,now,active)
    if c.remote or not active then return end
    local z=U.axis(c.pc,cfg.upKey,cfg.downKey)
    if z==0 and now-c.phaseAt<0.28 then z=1 end
    if z~=0 then
        c.pawn:AddMovementInput({X=0,Y=0,Z=1},z*math.min(1,cfg.verticalSpeed/c.speed),false)
    end
    -- Native VEIN movement keys still work. Contribute an equivalent unit
    -- input for versions that don't map WASD while flying. Unreal clamps
    -- combined input rather than granting speed for holding two keys.
    local f=U.axis(c.pc,cfg.forwardKey,cfg.backKey)
    local r=U.axis(c.pc,cfg.rightKey,cfg.leftKey)
    if f~=0 or r~=0 then
        local v=R.velocity(c.pc:GetControlRotation().Yaw,f,r,0)
        c.pawn:AddMovementInput({X=v.X/(cfg.speed*100),Y=v.Y/(cfg.speed*100),Z=0},1,false)
    end
end

-- Server-confirmed state on the pilot's PC. Never called for an observer.
function F.confirm(c,phase,now,speed)
    if not c.guest or c.pawn:HasAuthority() then return end
    if phase=="flight" then
        if c.state.phase=="glide" then restore(c) end
        if c.state.phase~="flight" or c.move.MovementMode~=FLY then
            fly(c,now,math.min(50,math.max(1,speed or cfg.speed)))
        end
    elseif phase=="glide" then
        descend(c,now)
    elseif phase=="ground" then
        F.release(c)
    end
end

function F.pilot(c,now,active)
    if not c.guest then return end
    local mode=c.move.MovementMode
    if c.state.phase=="flight" then
        if mode==FLY then steer(c,now,active)
        elseif now-c.phaseAt>0.45 then restore(c) end
    elseif c.state.phase=="glide" and mode~=FALL and now-c.phaseAt>0.25 then
        restore(c)
    end
end

function F.update(c,now,dt,active,toggle)
    if c.guest or not c.pawn:HasAuthority() then return end
    local s,m=c.state,c.move
    local mode=m.MovementMode
    if s.phase=="glide" then
        if mode~=FALL then restore(c) end
        return
    end
    if s.phase=="flight" and mode~=FLY then
        if mode==FALL then descend(c,now) else restore(c) end
        return
    end
    if s.phase=="ground" then
        if ground(mode) then R.grounded(s,dt) end
        if not toggle or not active or not (ground(mode) or mode==FALL) then return end
        if not R.begin(s,U.pos(c.pawn),now) then U.say(c,"Land and recharge your wings");return end
        if not fly(c,now,cfg.speed) then U.say(c,"Flight unavailable");return end
        if not c.remote then U.say(c,"Wings open  |  "..math.floor(s.charge).." m") end
        toggle=false
    end
    local down=false
    if c.remote then
        down=m:GetCurrentAcceleration().Z < -10
    elseif active then down=U.down(c.pc,cfg.downKey) end
    local event=R.travel(s,U.pos(c.pawn),down,dt)
    if toggle or event=="land" or event=="spent" then
        descend(c,now)
        if event=="spent" then U.say(c,"Range spent  |  Descending") end
        return
    end
    if event=="low" then U.say(c,"Wings  |  "..math.ceil(s.charge).." m left") end
    steer(c,now,active)
end
return F
