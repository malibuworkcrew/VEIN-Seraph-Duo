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

-- Label just the granted copy. Do not rewrite an existing player's name or
-- change any class default damage, materials, icons or item descriptions.
local function label(ctx,inv,cls,title)
    if not cfg.labelItems then return false end
    local inst=inv:GetItemOfClass(cls,true,false)
    if U.valid(inst.Inventory) and not U.same(inst.Inventory,inv) then return false end
    local prior=customName(inst)
    if prior~="" then return prior==title end
    local cdo=cls:GetCDO()
    local old=cdo.bCanBeLabeled
    if old==false then cdo.bCanBeLabeled=true end
    local ok,err=pcall(function()
        -- Prefer the complete native instance. Some UE4SS builds require
        -- an ordinary property table instead of a returned UScriptStruct.
        local sent,why=pcall(function() ctx.pawn:Server_LabelItem(inst,title) end)
        if not sent then
            local id=inst.ID.Data
            if type(id)~="number" or id==0 then error(why) end
            ctx.pawn:Server_LabelItem({ID={Data=id},Inventory=inv,Slot=inst.Slot,
                SlotIndex=inst.SlotIndex, Stack=inst.Stack},title)
        end
    end)
    if old==false then cdo.bCanBeLabeled=false end
    if not ok then error(err) end
    return customName(inv:GetItemOfClass(cls,true,false))==title
end

local function provision(ctx,inv,ps,r,now)
    local info=ctx[r.key]
    if info.done then return true end
    local cls=U.bp(r.path)
    if not U.valid(cls) then
        U.once(r.key.."Class","Could not resolve "..r.path)
        return false
    end
    info.cls=cls
    if inv:ContainsItemOfClass(cls) then
        info.done=true
        local named=false
        if info.requested and U.same(info.inventory,inv) then
            named=U.safe("label "..r.key,label,ctx,inv,cls,r.title)
        end
        U.log(r.title.." present"..(named and " and labeled" or " via "..r.path:match("[^/]+$")))
        return true
    end
    -- An equipped weapon may be temporarily absent from the inventory.
    if r.key=="weapon" and E.equipped(ctx) then info.done=true;return true end
    -- Send just once even if the bridge throws after dispatch. A subsequent
    -- pass checks the live target inventory before attempting any label.
    if info.requested then return false end
    local admin=ctx.hostPC:GetAdminComponent()
    if not U.valid(admin) then return false end
    info.requested,info.inventory=true,inv
    ctx.grantRetryAt=now+12
    admin:Server_GiveItem(ps,cls,1)
    return false
end

function E.start(ctx,now)
    if ctx.grantsComplete or now<ctx.nextGrant then return end
    local ps=recipient(ctx)
    if not ps then return end
    local inv=ctx.pawn:GetInventory()
    if not U.valid(inv) then return end
    ctx.attempts=ctx.attempts+1
    ctx.nextGrant=now+1.6
    local all=true
    for _,r in ipairs(relics) do
        if not U.safe("grant "..r.key,provision,ctx,inv,ps,r,now) then all=false end
    end
    if all then
        ctx.grantsComplete=true
        U.say(ctx,"Seraph  |  G Flight   H Shield   Q Smite   F6 Status")
    elseif ctx.attempts>=6 then
        ctx.grantsComplete=true
        U.say(ctx,"Seraph  |  Kit incomplete. Check inventory space, then Shift + F6.")
    end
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
    ctx.attempts,ctx.nextGrant,ctx.grantsComplete=0,now,false
    ctx.weapon,ctx.ward={},{}
    U.say(ctx,"Seraph  |  Checking for missing relics")
end

function E.equipped(ctx)
    local held=ctx.pawn:GetEquippedItem()
    if not U.valid(held) then return end
    local obj=held:GetItem()
    if U.valid(obj) and obj:IsA("/Game/Vein/Items/Weapons/Melee/Crafted/BP_Melee_MorningStar.BP_Melee_MorningStar_C") then
        return held
    end
end

function E.hasWard(ctx)
    local inv=ctx.pawn:GetInventory()
    local cls=ctx.ward.cls
    if not U.valid(cls) then cls=U.bp(relics[2].path);ctx.ward.cls=cls end
    return U.valid(inv) and U.valid(cls) and inv:ContainsItemOfClass(cls)
end

function E.lower(ctx)
    if ctx.guardOwned and U.valid(ctx.health) then
        ctx.health:SetInvincible(false)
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
    local hp=ctx.pawn:GetHealth()
    if not U.valid(hp) then return end
    ctx.health=hp
    ctx.guardOwned=not hp:IsInvincible()
    s.shieldEnd=now+cfg.shieldDuration
    if ctx.guardOwned then hp:SetInvincible(true) end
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
        U.safe("apply damage",function()
            U.game():ApplyDamage(target,cfg.smiteDamage,ctx.pc,ctx.pawn,damageClass)
        end)
    end
    -- Some VEIN damage handlers ignore a generic damage event. Never
    -- subtract twice or award another hit to a zombie killed by the event.
    if U.valid(target) and target:IsAlive() and U.valid(hp) and hp:GetHealth()==before then
        hp:ModifyHealth(-cfg.smiteDamage)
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
    U.game():GetAllActorsOfClass(ctx.pawn,zombie,targets)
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
