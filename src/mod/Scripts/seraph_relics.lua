local U=require("seraph_ue")
local R=require("seraph_rules")
local cfg=require("seraph_config")
local E={}
local relics={
    {key="weapon", kind="cross", title="Avenging Crucifix", path="/Game/Vein/Items/Weapons/Melee/Crafted/BP_Melee_MorningStar"},
    {key="ward", title="Holy Shield", path="/Game/Vein/Items/Junk/Church/BP_Rosary"},
    {key="phaser", kind="phaser", title="Personal Phaser", path="/Game/Vein/Items/Weapons/Ranged/BP_Firearm_Taser"},
    {key="batleth", kind="batleth", title="Bat'leth", path="/Game/Vein/Items/Weapons/Melee/MeleeTools/BP_Melee_Machete"}
}
for _,r in ipairs(relics) do
    if r.kind then r.classPath=r.path.."."..r.path:match("[^/]+$").."_C" end
end

-- Resolve the game's damage classes during staggered inventory checks.
-- Combat can use an already resident class but never loads a package.
local damagePaths={
    cross="/Game/Vein/DamageTypes/DT_Melee_BluntHeavy",
    phaser="/Game/Vein/DamageTypes/DT_LaserGun",
    batleth="/Game/Vein/DamageTypes/DT_Melee_LargeBlade"
}
local prepared={}
local function prepareDamage(ctx,kind)
    if not kind or prepared[kind] then return end
    prepared[kind]=true
    U.safe("prepare damage "..kind,U.bp,damagePaths[kind],ctx)
end
local function damageType(kind)
    local path=damagePaths[kind]
    if path then
        local name=path:match("([^/]+)$")
        local cls=U.safe("resolve damage "..kind,U.asset,path.."."..name.."_C")
        if U.valid(cls) then return cls,name end
    end
    return U.asset("/Script/Engine.DamageType"),"DamageType"
end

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

function E.authorized(ctx)
    return recipient(ctx)~=nil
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
local function heldItem(ctx,kitProbe,kind)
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
    for _,r in ipairs(relics) do
        if r.kind and (not kind or r.kind==kind) then
            local matches
            if kitProbe then
                matches=U.trace(ctx,"IsA "..r.kind,function() return obj:IsA(r.classPath) end)
            else matches=obj:IsA(r.classPath) end
            if matches then return held,r.kind end
        end
    end
end

function E.held(ctx)
    return heldItem(ctx,false)
end

function E.equipped(ctx,kitProbe)
    local cross=heldItem(ctx,kitProbe,"cross")
    return cross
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
    if r.kind and heldItem(ctx,true,r.kind) then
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
    ctx[r.key]=ctx[r.key] or {}
    local info=ctx[r.key]
    ctx.nextGrant=now+1
    local ps=U.trace(ctx,"Check recipient "..r.key,function() return recipient(ctx) end)
    if not ps then return end
    ctx.attempts=ctx.attempts+1
    info.polls=(info.polls or 0)+1
    U.safe("kit "..r.key,provision,ctx,r,info,now,ps)
    if info.done then prepareDamage(ctx,r.kind) end
    if lastGrant==now then ctx.nextGrant=now+2 end
    if not info.done and info.polls<5 then return end
    if not info.done then U.log(r.title.." could not be confirmed") end
    info.inventory=nil
    ctx.kitIndex=index+1
    if index<#relics then return end
    ctx.grantsComplete,ctx.manualKit=true,false
    local msg=(ctx.weapon.done and ctx.ward.done and ctx.phaser.done and ctx.batleth.done)
        and "Seraph  |  G Flight   H Shield   Q Weapon   F6 Status"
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
    ctx.weapon,ctx.ward,ctx.phaser,ctx.batleth={},{},nil,nil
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
        local remaining=s.shieldReady-now
        local wait=remaining<1 and string.format("%.1fs",math.ceil(remaining*10)/10)
            or math.ceil(remaining).."s"
        U.say(ctx,"Holy Shield  |  "..wait.." to recharge")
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

-- ApplyDamage is the sole damage event. VEIN owns death, credit, ragdoll
-- and replication. Never write health or send a second event on failure.
local function observeDamage(target,hp,before,reported)
    if not U.valid(target) then
        -- Once the actor has disappeared the original component is unsafe.
        if type(reported)=="number" and reported>0 then return true,"removed" end
        return false,"removed without receipt"
    end
    local alive=target:IsAlive()
    if alive==false then return true,"death" end
    if not U.valid(hp) then return false,"lost health component" end
    local after=hp:GetHealth()
    if type(after)~="number" then return false,"unknown health" end
    if after>=before then return false,"no immediate damage",after end
    if after<=0 then return true,"zero health, death pending",after end
    return true,"damaged",after
end
local function hit(ctx,target,damage,range,origin,kind)
    if not U.valid(target) or not target:IsAlive() then return false end
    if R.distance(origin,U.pos(target))>range then return false end
    if not ctx.pc:LineOfSightTo(target,{X=0,Y=0,Z=0},false) then return false end
    local hp=target:GetHealthComponent()
    if not U.valid(hp) or hp:IsInvincible() then return false end
    local before=hp:GetHealth()
    if type(before)~="number" or not (before>0) then return false end
    kind=kind or "weapon"
    local cls,name=damageType(kind)
    if not U.valid(cls) then
        U.once("missing damage","No damage type available. Attack skipped.")
        return false,"unconfirmed"
    end
    local sent,reported=pcall(U.trace,ctx,"weapon ApplyDamage "..kind,function()
        return U.game():ApplyDamage(target,damage,ctx.pc,ctx.pawn,cls)
    end)
    local confirmed,reason,after
    if sent then
        confirmed,reason,after=U.safe("observe damage",observeDamage,target,hp,before,reported)
    else
        reason="dispatch error"
        reported=nil
    end
    U.log(("Damage %s %s %s | hp %s -> %s | engine %s | %s"):format(
        ctx.role or "local",kind,name,tostring(before),tostring(after or "?"),
        tostring(reported or "?"),reason or "observation error"))
    -- Once dispatched, even an exception or delayed effect must end a
    -- single-target shot. Keep this distinct from a failed sight check.
    if not confirmed then return false,"unconfirmed" end
    -- Only show health loss the host actually observed.
    local detail
    if reason=="death" then detail="Kill"
    elseif after~=nil then
        detail=("%.1f damage"):format(before-math.max(0,after))
    else detail="Target removed" end
    return true,nil,detail
end

local zombiePath="/Script/Vein.VeinZombieCharacter"
function E.hit(ctx,target,damage,range,kind)
    if not E.authorized(ctx) or not U.valid(target) or not target:IsA(zombiePath) then return false end
    if type(damage)~="number" or not (damage>0 and damage<math.huge) then return false end
    if type(range)~="number" or not (range>0 and range<math.huge) then return false end
    return hit(ctx,target,damage,range,U.pos(ctx.pawn),kind)
end

function E.smite(ctx,now)
    if not recipient(ctx) then return end
    local s=ctx.state
    if now<s.smiteReady then
        U.say(ctx,"Smite  |  "..math.ceil(s.smiteReady-now).."s to recharge")
        return
    end
    if not E.equipped(ctx) then U.say(ctx,"Equip the Avenging Crucifix (Morning Star) first.");return end
    local zombie=assert(U.asset(zombiePath),"zombie class unavailable")
    local targets={}
    U.trace(ctx,"smite GetAllActorsOfClass",function() U.game():GetAllActorsOfClass(ctx.pawn,zombie,targets) end)
    local origin=U.pos(ctx.pawn)
    local count,unconfirmed=0,false
    for _,target in ipairs(U.actors(targets)) do
        local struck,reason=U.safe("smite target",hit,ctx,target,cfg.smiteDamage,cfg.smiteRadius,origin,"cross")
        if struck then count=count+1 elseif reason=="unconfirmed" then unconfirmed=true end
    end
    if count>0 then
        s.smiteReady=now+cfg.smiteCooldown
        ctx.flash=now+0.35
        U.say(ctx,"Smite  |  "..count.." struck")
    elseif unconfirmed then
        U.say(ctx,"Smite  |  Damage unconfirmed")
    else
        U.say(ctx,"No visible zombies within "..cfg.smiteRadius.." m")
    end
end

return E
