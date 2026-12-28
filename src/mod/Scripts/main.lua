-- SERAPH | VEIN 0.026 Hotfix 4 / UE4SS (VEIN Stable) 4.x
local cfg=require("seraph_config")
local U=require("seraph_ue")
local R=require("seraph_rules")
local E=require("seraph_relics")
local F=require("seraph_flight")
local V=require("seraph_visuals")

local ctx
local function leave()
    if not ctx then return end
    local prev=ctx
    ctx=nil
    U.safe("restore shield",E.lower,prev)
    U.safe("restore movement",F.release,prev)
    U.safe("remove visuals",V.destroy,prev)
end

local function enter(pc,pawn,now)
    local move=pawn.CharacterMovement
    if not U.valid(move) then return end
    local level=U.safe("initial Agility",U.level,pawn) or 0
    ctx={
        pawn=pawn, pc=pc, move=move, keyWasDown={}, state=R.new(level,now),
        weapon={}, ward={}, attempts=0, nextGrant=now+1.5,
        pollAt=now+0.35, statsAt=now+3, equipAt=now, guardAt=now
    }
    V.init(ctx)
    U.log(("Character ready. Agility %d, range %d m."):format(level,ctx.state.capacity))
end

local function play(now)
    local s=ctx.state
    local dt=math.min(0.25,math.max(0,now-s.lastTime))
    s.lastTime=now
    if now>=ctx.guardAt or (s.shieldEnd>0 and now>=s.shieldEnd) then
        ctx.guardAt=now+0.15
        if s.shieldEnd>0 then E.checkShield(ctx,now) end
    end
    if now>=ctx.statsAt then
        ctx.statsAt=now+2
        local level=U.safe("Agility",U.level,ctx.pawn)
        if level and level~=s.level then
            R.level(s,level)
            U.say(ctx,"Agility "..level.."  |  Wing range "..s.capacity.." m")
        end
    end
    if now>=ctx.equipAt then
        ctx.equipAt=now+0.12
        ctx.held=U.safe("read equipment",E.equipped,ctx)
    end
    local pc,pawn=ctx.pc,ctx.pawn
    local unavailable=pawn:IsInVehicle() or pawn:IsRagdolling() or pawn:IsLayingDown()
    local active=not unavailable and not pc.bShowMouseCursor and not pc:IsMoveInputIgnored()
    local toggle=U.pressed(ctx,cfg.flyKey,active)
    if U.pressed(ctx,cfg.statusKey,active) then
        if U.down(pc,"LeftShift") or U.down(pc,"RightShift") then E.retry(ctx,now)
        else U.say(ctx,R.status(s,now)) end
    end
    U.safe("starter kit",E.start,ctx,now)
    if U.pressed(ctx,cfg.shieldKey,active) then U.safe("shield",E.shield,ctx,now) end
    if U.pressed(ctx,cfg.smiteKey,active) then U.safe("smite",E.smite,ctx,now) end
    if unavailable then
        if s.phase~="ground" then F.release(ctx) end
        if s.shieldEnd>0 then E.lower(ctx) end
    else
        F.update(ctx,now,dt,active,toggle)
    end
    U.safe("visual update",V.update,ctx,now,dt,ctx.held)
end

local idle=0
local function tick()
    if not ctx then
        if idle>0 then idle=idle-1;return end
        idle=15
        local pc,pawn=U.player()
        if not pc then return end
        enter(pc,pawn,U.game():GetTimeSeconds(pc))
        if not ctx then return end
    end
    if not U.valid(ctx.pc) or not U.valid(ctx.pawn) or not U.valid(ctx.move)
        or not U.same(ctx.pc.Pawn,ctx.pawn) or not ctx.pawn:IsAlive() then
        leave()
        return
    end
    if U.game():IsGamePaused(ctx.pc) then return end
    local now=U.game():GetTimeSeconds(ctx.pc)
    if now<ctx.state.lastTime then leave();return end
    if now>=ctx.pollAt then
        ctx.pollAt=now+0.35
        if not U.isSolo(ctx.pc,ctx.pawn) then leave();return end
    end
    play(now)
end

local busy=false
local function update()
    if busy then return end
    busy=true
    local ok,err=pcall(tick)
    if not ok then
        U.once("tick"..tostring(err),"Update interrupted. "..tostring(err))
        leave()
        idle=90
    end
    busy=false
end

U.log("Loaded. Waiting for a solo VEIN character.")
if type(LoopInGameThreadWithDelay)=="function" then
    LoopInGameThreadWithDelay(33,update)
else
    U.log("This mod requires the VEIN Stable UE4SS 4.x build.")
end
