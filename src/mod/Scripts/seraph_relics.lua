local U=require("seraph_ue")
local R=require("seraph_rules")
local cfg=require("seraph_config")
local E={}
local relics={
    {key="weapon", title="Avenging Crucifix", path="/Game/Vein/Items/Weapons/Melee/Crafted/BP_Melee_MorningStar"},
    {key="ward", title="Holy Shield", path="/Game/Vein/Items/Junk/Church/BP_Rosary"}
}

-- The host's controller owns the admin component. Every action belongs to
-- the target's authoritative controller, pawn and player state. Reject stale
-- contexts during possession changes, respawns and reconnects. Guests only
-- need the read-only equipment query to draw another player's weapon.
local function recipient(ctx)
    local host,pc,pawn=ctx.hostPC,ctx.pc,ctx.pawn
    if not U.valid(host) or not host:IsLocalController() or not host:HasAuthority() then return end
    if not U.valid(pc) or not U.valid(pawn) or not pawn:HasAuthority() then return end
    if not U.same(pc.Pawn,pawn) or not pawn:IsAlive() then return end
    local ps=pc.PlayerState
    if not U.valid(ps) or not U.same(ps,pawn.PlayerState) then return end
    if ctx.relicOwner and not U.same(ctx.relicOwner,ps) then return end
    ctx.relicOwner=ps
    return ps
end

local function customName(item)
    local name=item.CustomLabel
    if type(name)=="string" then return name end
    return name and name:ToString() or ""
end

-- The host serializes kit work across both players. Only timing is shared.
-- Never retain a pawn, a controller or a borrowed item struct in this gate.
local lastAction,lastGrant
local function waitTurn(now)
    if lastAction and now<lastAction then lastAction,lastGrant=nil,nil end
    if lastGrant and now-lastGrant<2 then return lastGrant+2 end
    if lastAction and now-lastAction<0.1 then return lastAction+0.1 end
    lastAction=now
end

-- Labels are optional. A class that disallows labels stays untouched. Only
-- pass the exact native instance belonging to this inventory back to VEIN.
local function label(ctx,inv,cls,r)
    local cdo=U.trace(ctx,"GetCDO "..r.key,function() return cls:GetCDO() end)
    if not U.valid(cdo) or cdo.bCanBeLabeled~=true then return end
    local inst=U.trace(ctx,"GetItemOfClass "..r.key,function()
        return inv:GetItemOfClass(cls,true,false)
    end)
    if not inst or not U.same(inst.Inventory,inv) or customName(inst)~="" then return end
    if not inst.ID or type(inst.ID.Data)~="number" or inst.ID.Data==0 then return end
    U.trace(ctx,"Server_LabelItem "..r.key,function()
        ctx.pawn:Server_LabelItem(inst,r.title)
    end)
end

-- Equipment is polled for visuals, too. Trace only explicit kit probes.
function E.equipped(ctx,kitProbe)
    local held
    if kitProbe then
        held=U.trace(ctx,"GetEquippedItem",function() return ctx.pawn:GetEquippedItem() end)
    else held=ctx.pawn:GetEquippedItem() end
    if not U.valid(held) then return end
    local obj
    if kitProbe then
        obj=U.trace(ctx,"GetItem",function() return held:GetItem() end)
    else obj=held:GetItem() end
    if not U.valid(obj) then return end
    local path="/Game/Vein/Items/Weapons/Melee/Crafted/BP_Melee_MorningStar.BP_Melee_MorningStar_C"
    if kitProbe then
        if U.trace(ctx,"IsA MorningStar",function() return obj:IsA(path) end) then return held end
    elseif obj:IsA(path) then return held end
end

local function provision(ctx,r,info,now,ps)
    local inv=U.trace(ctx,"GetInventory "..r.key,function() return ctx.pawn:GetInventory() end)
    if not U.valid(inv) then return end
    local cls=info.cls
    if not U.valid(cls) then
        cls=U.bp(r.path,ctx)
        if not U.valid(cls) then
            U.once(r.key.."Class","Could not resolve "..r.path)
            return
        end
        info.cls=cls
    end
    local present=U.trace(ctx,"ContainsItemOfClass "..r.key,function()
        return inv:ContainsItemOfClass(cls)
    end)
    if present then
        info.done=true
        U.log(r.title.." present via "..r.path:match("[^/]+$"))
        if cfg.labelItems==true and info.requested and U.same(info.inventory,inv) then
            U.safe("label "..r.key,label,ctx,inv,cls,r)
        end
        return
    end
    -- An unknown presence result cannot justify an inventory write.
    if present~=false then return end
    if r.key=="weapon" and E.equipped(ctx,true) then
        info.done=true
        U.log(r.title.." already equipped")
        return
    end
    if info.requested then return end
    local admin=U.trace(ctx,"GetAdminComponent "..r.key,function()
        return ctx.hostPC:GetAdminComponent()
    end)
    if not U.valid(admin) then return end
    -- Mark the request before crossing the bridge. Even an exception can
    -- follow a successful native mutation. Later polls only check receipt.
    info.requested,info.inventory=true,inv
    lastGrant,ctx.grantRetryAt=now,now+12
    U.trace(ctx,"Server_GiveItem "..r.key,function()
        admin:Server_GiveItem(ps,cls,1)
    end)
end

function E.start(ctx,now)
    if ctx.grantsComplete or now<ctx.nextGrant then return end
    if cfg.autoKit==false and not ctx.manualKit then ctx.grantsComplete=true;return end
    local blockedUntil=waitTurn(now)
    if blockedUntil then ctx.nextGrant=blockedUntil;return end
    local index=ctx.kitIndex or 1
    local r=relics[index]
    local info=ctx[r.key]
    ctx.nextGrant=now+1
    local ps=U.trace(ctx,"Check recipient "..r.key,function() return recipient(ctx) end)
    if not ps then return end
    ctx.attempts=ctx.attempts+1
    info.polls=(info.polls or 0)+1
    U.safe("kit "..r.key,provision,ctx,r,info,now,ps)
    if lastGrant==now then ctx.nextGrant=now+2 end
    if not info.done and info.polls<5 then return end
    if not info.done then U.log(r.title.." could not be confirmed") end
    info.inventory=nil
    ctx.kitIndex=index+1
    if index<#relics then return end
    ctx.grantsComplete,ctx.manualKit=true,false
    local msg=(ctx.weapon.done and ctx.ward.done)
        and "Seraph  |  G Flight   H Shield   Q Smite   F6 Status"
        or "Seraph  |  Kit incomplete. Check inventory space, then Shift + F6."
    U.trace(ctx,"Kit notification",function() U.say(ctx,msg) end)
end

function E.retry(ctx,now)
    if not recipient(ctx) then return end
    if ctx.attempts>0 and not ctx.grantsComplete then
        U.say(ctx,"Seraph  |  Still checking your inventory")
        return
    end
    if now<(ctx.grantRetryAt or 0) then
        U.say(ctx,"Seraph  |  Wait "..math.ceil(ctx.grantRetryAt-now).."s before requesting gear again")
        return
    end
    -- A manual request may enable a disabled auto-kit, but cannot skip the
    -- initial character readiness delay or the shared native request gate.
    ctx.manualKit,ctx.kitIndex=true,1
    ctx.attempts,ctx.nextGrant,ctx.grantsComplete=0,math.max(ctx.nextGrant,now),false
    ctx.weapon,ctx.ward={},{}
    U.say(ctx,"Seraph  |  Checking for missing relics")
end

function E.hasWard(ctx)
    local inv=ctx.pawn:GetInventory()
    local cls=ctx.ward.cls
    if not U.valid(cls) then cls=U.bp(relics[2].path,ctx);ctx.ward.cls=cls end
    return U.valid(inv) and U.valid(cls) and inv:ContainsItemOfClass(cls)
end

function E.lower(ctx)
    if ctx.guardOwned and U.valid(ctx.health) then
        U.trace(ctx,"lower shield SetInvincible",function() ctx.health:SetInvincible(false) end)
    end
    ctx.guardOwned=false
    ctx.state.shieldEnd=0
end

function E.shield(ctx,now)
    if not recipient(ctx) then return end
    local s=ctx.state
    if s.shieldEnd>now then return end
    if s.shieldEnd>0 then E.lower(ctx) end
    if now<s.shieldReady then
        U.say(ctx,"Holy Shield  |  "..math.ceil(s.shieldReady-now).."s to recharge")
        return
    end
    if not E.hasWard(ctx) then U.say(ctx,"Carry the Holy Shield (Rosary) to raise it.");return end
    local hp=U.trace(ctx,"shield GetHealth",function() return ctx.pawn:GetHealth() end)
    if not U.valid(hp) then return end
    ctx.health=hp
    ctx.guardOwned=not hp:IsInvincible()
    s.shieldEnd=now+cfg.shieldDuration
    if ctx.guardOwned then U.trace(ctx,"raise shield SetInvincible",function() hp:SetInvincible(true) end) end
    if not hp:IsInvincible() then
        E.lower(ctx)
        U.say(ctx,"Shield activation failed")
        return
    end
    s.shieldReady=now+math.max(cfg.shieldCooldown,cfg.shieldDuration)
    U.say(ctx,"Holy Shield  |  Protected for "..cfg.shieldDuration.."s")
end

function E.checkShield(ctx,now)
    if ctx.state.shieldEnd>0 and (now>=ctx.state.shieldEnd or not recipient(ctx) or not E.hasWard(ctx)) then
        E.lower(ctx)
        if U.valid(ctx.pc) then U.say(ctx,"Holy Shield lowered") end
    end
end

local function hit(ctx,target)
    if not U.valid(target) or not target:IsAlive() then return false end
    if R.distance(ctx.origin,U.pos(target))>cfg.smiteRadius then return false end
    if not ctx.pc:LineOfSightTo(target,{X=0,Y=0,Z=0},false) then return false end
    local hp=target:GetHealthComponent()
    if not U.valid(hp) or hp:IsInvincible() then return false end
    local before=hp:GetHealth()
    local damageClass=U.asset("/Script/Engine.DamageType")
    if U.valid(damageClass) then
        U.safe("apply damage",U.trace,ctx,"smite ApplyDamage",function()
            U.game():ApplyDamage(target,cfg.smiteDamage,ctx.pc,ctx.pawn,damageClass)
        end)
    end
    -- Some VEIN damage handlers ignore a generic damage event. Never
    -- subtract twice or award another hit to a zombie killed by the event.
    if U.valid(target) and target:IsAlive() and U.valid(hp) and hp:GetHealth()==before then
        U.trace(ctx,"smite ModifyHealth",function() hp:ModifyHealth(-cfg.smiteDamage) end)
    end
    return true
end

function E.smite(ctx,now)
    if not recipient(ctx) then return end
    local s=ctx.state
    if now<s.smiteReady then
        U.say(ctx,"Smite  |  "..math.ceil(s.smiteReady-now).."s to recharge")
        return
    end
    if not E.equipped(ctx) then U.say(ctx,"Equip the Avenging Crucifix (Morning Star) first.");return end
    local zombie=assert(U.asset("/Script/Vein.VeinZombieCharacter"),"zombie class unavailable")
    local targets={}
    U.trace(ctx,"smite GetAllActorsOfClass",function() U.game():GetAllActorsOfClass(ctx.pawn,zombie,targets) end)
    ctx.origin=U.pos(ctx.pawn)
    local count=0
    for _,target in ipairs(targets.OutActors or targets) do
        if U.safe("smite target",hit,ctx,target) then count=count+1 end
    end
    if count>0 then
        s.smiteReady=now+cfg.smiteCooldown
        ctx.flash=now+0.35
        U.say(ctx,"Smite  |  "..count.." struck")
    else
        U.say(ctx,"No visible zombies within "..cfg.smiteRadius.." m")
    end
end

return E
