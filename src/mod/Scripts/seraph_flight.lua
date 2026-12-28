local R=require("seraph_rules")
local U=require("seraph_ue")
local cfg=require("seraph_config")
local F={}
local WALK,NAV,FALL,FLY=1,2,3,5
local function onFoot(mode) return mode==WALK or mode==NAV end

local function restoreSpeed(ctx)
    if ctx.previousSpeed~=nil and U.valid(ctx.move) then
        ctx.move.MaxFlySpeed=ctx.previousSpeed
    end
    ctx.previousSpeed=nil
end
local function restoreFall(ctx)
    if ctx.fallDamage~=nil and U.valid(ctx.pawn) then
        ctx.pawn.FallDamageMultiplier=ctx.fallDamage
    end
    ctx.fallDamage=nil
end

function F.release(ctx)
    if ctx.state.phase=="flight" and U.valid(ctx.move) and ctx.move.MovementMode==FLY then
        ctx.move:SetMovementMode(FALL,0)
    end
    restoreSpeed(ctx)
    restoreFall(ctx)
    ctx.state.phase="ground"
end

local function glide(ctx)
    local m=ctx.move
    if m.MovementMode==FLY then
        m.Velocity={X=0,Y=0,Z=-150}
        m:SetMovementMode(FALL,0)
    end
    restoreSpeed(ctx)
    ctx.state.phase="glide"
end

local function start(ctx,now)
    local s,m=ctx.state,ctx.move
    if not onFoot(m.MovementMode) and m.MovementMode~=FALL then return end
    if not R.begin(s,U.pos(ctx.pawn),now) then
        U.say(ctx,"Land and recharge your wings")
        return
    end
    ctx.previousSpeed=m.MaxFlySpeed
    ctx.fallDamage=ctx.pawn.FallDamageMultiplier
    if ctx.fallDamage~=nil then ctx.pawn.FallDamageMultiplier=0 end
    m.MaxFlySpeed=cfg.speed*100
    m:SetMovementMode(FLY,0)
    if m.MovementMode~=FLY then
        F.release(ctx)
        U.say(ctx,"Flight unavailable in this movement state")
        return
    end
    U.say(ctx,"Wings open  |  "..math.floor(s.charge).." m")
end

function F.update(ctx,now,dt,active,toggle)
    local s,m,pc=ctx.state,ctx.move,ctx.pc
    local mode=m.MovementMode
    if s.phase=="flight" and mode~=FLY then
        restoreSpeed(ctx)
        s.phase="glide"
    end
    if s.phase=="glide" then
        if mode==FALL then
            local v=m.Velocity
            -- Do not allow horizontal coasting after spending the budget.
            m.Velocity={X=0,Y=0,Z=math.max(-390,math.min(v.Z,0))}
            return
        end
        restoreFall(ctx)
        s.phase="ground"
    end
    if s.phase=="ground" then
        if onFoot(mode) then R.grounded(s,dt) end
        if toggle and active then start(ctx,now) end
        if s.phase~="flight" then return end
        toggle=false
    end
    local vertical=active and U.axis(pc,cfg.upKey,cfg.downKey) or 0
    local result=R.travel(s,U.pos(ctx.pawn),vertical<0,dt)
    if toggle or result=="land" or result=="spent" then
        glide(ctx)
        if result=="spent" then U.say(ctx,"Range spent  |  Descending") end
        return
    end
    if result=="low" then U.say(ctx,"Wings  |  "..math.ceil(s.charge).." m left") end
    -- Lift off without forcing forward motion. Native flying physics keeps
    -- capsule collision and respects obstacles while the wings are deployed.
    if active and now-s.started<0.24 and vertical==0 then vertical=1 end
    local fwd=active and U.axis(pc,cfg.forwardKey,cfg.backKey) or 0
    local right=active and U.axis(pc,cfg.rightKey,cfg.leftKey) or 0
    if not U.nativeInput() or now-s.started<0.24 or not active then
        m.Velocity=R.velocity(pc:GetControlRotation().Yaw,fwd,right,vertical)
    end
end
return F
