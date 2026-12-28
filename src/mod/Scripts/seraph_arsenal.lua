-- Both players' attacks run on the listen host. Only the action travels
-- over chat. Never accept a target, aim, battery or damage from a client.
local cfg=require("seraph_config")
local U=require("seraph_ue")
local E=require("seraph_relics")
local S=require("seraph_switch")
local A={}

local function battery(s)
    return s.shots.."/"..cfg.phaserShots.." shots"
end

function A.charge(c,now)
    if not E.authorized(c) then return end
    local s=c.state
    if now<s.switchReady then return end
    s.switchReady=now+1
    local _,kind=E.held(c)
    if kind~="phaser" then U.say(c,"Equip your Phaser (Taser) to recharge.");return end
    if s.shots>=cfg.phaserShots then U.say(c,"Phaser full  |  "..battery(s));return end
    if not U.ready(c.pawn) then U.say(c,"Wait until the area has loaded.");return end
    if not S.near(c,cfg.switchRange) then
        U.say(c,"Find a light switch within "..cfg.switchRange.." m and try again.")
        return
    end
    s.shots=cfg.phaserShots
    U.say(c,"Phaser charged  |  "..battery(s))
end

-- Player eye height changes when crouching. Read it once per shot, never
-- from a guest-supplied vector. Keep all range checks at actor centres.
local function eyeOffset(c,origin)
    local eye,rotation={},{}
    c.pawn:GetActorEyesViewPoint(eye,rotation)
    if type(eye.Z)=="number" then
        local height=(eye.Z-origin.Z)/100
        if height>=-0.5 and height<=1.6 then return height end
    end
end
local function candidate(c,origin,aim,z,range,beam)
    if not U.valid(z) or not z:IsA("/Script/Vein.VeinZombieCharacter") or not z:IsAlive() then return end
    local p=U.pos(z)
    local x,y,h=(p.X-origin.X)/100,(p.Y-origin.Y)/100,(p.Z-origin.Z)/100
    local d2=x*x+y*y+h*h
    if d2>range*range then return end
    local forward=x*aim.x+y*aim.y
    if not beam then
        if forward>=0.5*math.sqrt(x*x+y*y) then return d2 end
        return
    end
    -- Score a vertical segment from lower body to head. Aiming at the
    -- face of a zombie at arm's length used to miss its centre point.
    local height=h-aim.eye
    local dz=math.min(.90,math.max(-.70,forward*aim.tan-height))
    local along=forward*aim.cos+(height+dz)*aim.sin
    if along<=0 or forward<0 then return end
    local up=(height+dz)*aim.cos-forward*aim.sin
    local across=x*aim.y-y*aim.x
    local offset=math.sqrt(up*up+across*across)
    if offset>0.48+along*0.105 then return end
    return offset/(along+2)+along*0.0002,math.sqrt(d2),{X=p.X,Y=p.Y,Z=p.Z+dz*100}
end

local function strike(c,beam)
    local range=beam and cfg.phaserRange or cfg.bladeRange
    local damage=beam and cfg.phaserDamage or cfg.bladeDamage
    local rotation=c.pc:GetControlRotation()
    local yaw,pitch=math.rad(rotation.Yaw),math.rad(rotation.Pitch)
    local aim={x=math.cos(yaw),y=math.sin(yaw),cos=math.cos(pitch),sin=math.sin(pitch)}
    local origin=U.pos(c.pawn)
    if beam then
        aim.eye=U.safe("phaser eyes",eyeOffset,c,origin) or 0.55
        aim.tan=aim.sin/math.max(.001,aim.cos)
    end
    local cls=U.asset("/Script/Vein.VeinZombieCharacter")
    if not U.valid(cls) then return 0,"unconfirmed" end
    local out,hits={},{}
    U.trace(c,"weapon GetAllActorsOfClass",function()
        U.game():GetAllActorsOfClass(c.pawn,cls,out)
    end)
    for _,z in ipairs(U.actors(out)) do
        local score,dist,point=U.safe("weapon aim",candidate,c,origin,aim,z,range,beam)
        if score then hits[#hits+1]={score=score,target=z,distance=dist,point=point} end
    end
    table.sort(hits,function(a,b) return a.score<b.score end)
    local count,pending=0,false
    for _,hit in ipairs(hits) do
        local struck,reason,detail=U.safe("weapon hit",E.hit,c,hit.target,damage,range,beam and "phaser" or "batleth")
        if struck then
            count=count+1
            if beam then return count,"hit",{distance=hit.distance,point=hit.point,detail=detail} end
        elseif reason=="unconfirmed" or struck==nil then
            pending=true
            if beam then return 0,"unconfirmed",{distance=hit.distance,point=hit.point} end
        end
    end
    return count,pending and "unconfirmed" or "miss"
end

function A.attack(c,now,phaserOnly)
    if not E.authorized(c) then return end
    local _,kind=E.held(c)
    if phaserOnly and kind~="phaser" then
        U.say(c,"Phaser not equipped on host. Equip the Taser again.")
        return
    end
    if kind=="cross" then return E.smite(c,now) end
    if kind~="phaser" and kind~="batleth" then
        U.say(c,"Equip the Morning Star, Taser or Machete first.")
        return
    end
    if not U.ready(c.pawn) then U.say(c,"Wait until the area has loaded.");return end
    local s=c.state
    if kind=="phaser" then
        if now<s.phaserReady then return end
        s.phaserReady=now+cfg.phaserCooldown
        if s.shots<=0 then U.say(c,"Phaser empty  |  "..cfg.chargeKey.." by a light switch");return end
        c.phaserFlash,c.equipAt=now+0.4,0
        local count,outcome,result=U.safe("resolve phaser",strike,c,true)
        c.beamMetres=result and result.distance or cfg.phaserRange
        c.beamEnd=result and result.point or nil
        if count==1 then s.shots=s.shots-1 end
        local detail=result and result.detail
        local msg=("Phaser %s  |  %s  |  %.1f m"):format(outcome or "unconfirmed",battery(s),c.beamMetres)
        U.say(c,detail and (msg.."  |  "..detail) or msg)
    else
        if now<s.bladeReady then return end
        s.bladeReady=now+cfg.bladeCooldown
        local n,why=strike(c,false)
        if n==0 and why=="unconfirmed" then U.say(c,"Bat'leth damage unconfirmed");return end
        if n==0 then U.say(c,"Face a zombie within "..cfg.bladeRange.." m");return end
        c.bladeFlash=now+0.23
        U.say(c,"Bat'leth  |  "..n.." struck")
    end
end

-- A manual host request is the only entry point. Confirm the same dead
-- zombie on two distinct checks, without holding an actor between ticks.
-- Never repeat OnDeath, spawn loot, or edit a persistent corpse.
local zombiePath="/Script/Vein.VeinZombieCharacter"
local function eligible(c,z,origin,yaw,check)
    if not U.valid(z) or not z:IsA(zombiePath) or not z:HasAuthority() then return end
    local id=z:GetAddress()
    if not id or id==0 or (check and check.id~=id) or (c.corpseTried and c.corpseTried[id]) then return end
    local p=U.pos(z)
    local x,y,h=p.X-origin.X,p.Y-origin.Y,p.Z-origin.Z
    local distance=math.sqrt(x*x+y*y+h*h)
    if distance>500 or distance<2 then return end
    local fwd=x*math.cos(yaw)+y*math.sin(yaw)
    if fwd<=0 or fwd<0.90*math.sqrt(x*x+y*y) then return end
    if z:IsAlive()~=false or z:IsDead()~=true or z:IsRagdolling()~=false
        or z.bIsDeathRagdolling==true or z:IsInRagdollRecovery()~=false then return end
    local hp=z:GetHealthComponent()
    if not U.valid(hp) or hp:IsDead()~=true or not (hp:GetHealth()<=0) then return end
    if not c.pc:LineOfSightTo(z,{X=0,Y=0,Z=0},false) then return end
    local healthId=hp:GetAddress()
    if not healthId or healthId==0 or (check and (healthId~=check.hp or
        math.abs(p.X-check.x)>25 or math.abs(p.Y-check.y)>25 or math.abs(p.Z-check.z)>25)) then return end
    return {id=id,hp=healthId,x=p.X,y=p.Y,z=p.Z,distance=distance}
end
function A.corpse(c,now,pressed)
    local check=c.corpseCheck
    if check and now<check.at then return end
    c.corpseCheck=nil
    if not cfg.corpseKeyEnabled or c.role~="host" or not c.authority
        or not E.authorized(c) or not U.ready(c.pawn) then return end
    if not check and (not pressed or now<(c.corpseNext or 0)) then return end
    if check and now>check.at+1 then return end
    c.corpseNext=now+2
    local cls=U.asset(zombiePath)
    if not U.valid(cls) then return end
    local out={}
    U.trace(c,"inspect fallen zombies",function() U.game():GetAllActorsOfClass(c.pawn,cls,out) end)
    local origin,yaw=U.pos(c.pawn),math.rad(c.pc:GetControlRotation().Yaw)
    local nearest
    for _,z in ipairs(U.actors(out)) do
        local match=U.safe("dead zombie state",eligible,c,z,origin,yaw,check)
        if match and check then
            c.corpseTried=c.corpseTried or {}
            c.corpseTried[match.id]=true
            local ok=pcall(U.trace,c,"dead zombie DeathRagdollImmediately",function()
                z:DeathRagdollImmediately()
            end)
            U.say(c,ok and "Requested a fall for one dead zombie" or "VEIN could not start the fall")
            return
        end
        if match and (not nearest or match.distance<nearest.distance) then nearest=match end
    end
    if nearest and not check then
        nearest.at=now+1.25
        c.corpseCheck=nearest
        U.say(c,"Dead zombie found  |  Keep facing it for 1.25 s")
    else U.say(c,check and "Zombie state changed. Skipped." or "No eligible dead zombie ahead within 5 m") end
end
return A
