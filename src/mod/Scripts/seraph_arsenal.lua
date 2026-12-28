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

-- Use the player's view direction and the two actors' centre positions.
-- Apply a small close-range allowance. A nearer target on the same line
-- wins. The sweep is horizontal so a pitched camera still works up close.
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
    local along=forward*aim.cos+h*aim.sin
    if along<=0 then return end
    local offset=math.sqrt(math.max(0,d2-along*along))
    if offset>0.5+along*0.085 then return end
    return offset/(along+2)+along*0.0002
end

local function strike(c,beam)
    local range=beam and cfg.phaserRange or cfg.bladeRange
    local damage=beam and cfg.phaserDamage or cfg.bladeDamage
    local rotation=c.pc:GetControlRotation()
    local yaw,pitch=math.rad(rotation.Yaw),math.rad(rotation.Pitch)
    local aim={x=math.cos(yaw),y=math.sin(yaw),cos=math.cos(pitch),sin=math.sin(pitch)}
    local origin=U.pos(c.pawn)
    local cls=U.asset("/Script/Vein.VeinZombieCharacter")
    if not U.valid(cls) then return 0 end
    local out,hits={},{}
    U.trace(c,"weapon GetAllActorsOfClass",function()
        U.game():GetAllActorsOfClass(c.pawn,cls,out)
    end)
    for _,z in ipairs(U.actors(out)) do
        local score=U.safe("weapon aim",candidate,c,origin,aim,z,range,beam)
        if score then hits[#hits+1]={score=score,target=z} end
    end
    table.sort(hits,function(a,b) return a.score<b.score end)
    local count=0
    for _,hit in ipairs(hits) do
        if U.safe("weapon hit",E.hit,c,hit.target,damage,range) then
            count=count+1
            if beam then break end
        end
    end
    return count
end

function A.attack(c,now)
    if not E.authorized(c) then return end
    local _,kind=E.held(c)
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
        if strike(c,true)==0 then U.say(c,"No target  |  Aim at a visible zombie within "..cfg.phaserRange.." m");return end
        s.shots=s.shots-1
        c.phaserFlash=now+0.23
        U.say(c,"Phaser hit  |  "..battery(s))
    else
        if now<s.bladeReady then return end
        s.bladeReady=now+cfg.bladeCooldown
        local n=strike(c,false)
        if n==0 then U.say(c,"Face a zombie within "..cfg.bladeRange.." m");return end
        c.bladeFlash=now+0.23
        U.say(c,"Bat'leth  |  "..n.." struck")
    end
end
return A
