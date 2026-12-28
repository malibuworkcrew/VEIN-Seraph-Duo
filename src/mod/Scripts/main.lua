-- SERAPH DUO 1.0.5 | private two-player listen server + solo VEIN
-- The same scripts run on both PCs. No client has admin or damage powers.
local cfg=require("seraph_config")
local U=require("seraph_ue")
local R=require("seraph_rules")
local E=require("seraph_relics")
local A=require("seraph_arsenal")
local F=require("seraph_flight")
local V=require("seraph_visuals")
local L=require("seraph_link")
local me,other,offer
local roster,settled,kitAt
local waitSeconds=math.max(15,tonumber(cfg.startupSeconds) or 15)
-- An accepted invitation follows this connection, never a controller
-- index, display name or saved player ID. Do not keep the old pawn.
local bond
local function peerState(game,pc)
    local a,b=game:GetPlayerState(pc,0),game:GetPlayerState(pc,1)
    if U.same(a,pc.PlayerState) then return b end
    if U.same(b,pc.PlayerState) then return a end
end
local function remember(now)
    bond=nil
    if not cfg.resumePair then return end
    local remote=me.authority and other.pc or nil
    local peer=remote and remote.PlayerState or U.safe("peer state",peerState,U.game(),me.pc)
    if not U.valid(peer) or U.same(peer,me.identity) then return end
    bond={pc=me.pc,own=me.identity,remote=remote,peer=peer,host=me.authority,last=now}
    U.log("Remembering accepted pair for this connection.")
end
local function sameSession()
    local t=bond
    if not t or not U.valid(t.pc) or not t.pc:IsLocalController()
        or not U.same(t.own,t.pc.PlayerState) or not U.valid(t.peer)
        or t.pc:HasAuthority()~=t.host then return false end
    local game=U.game()
    if game:GetNumPlayerStates(t.pc)~=2 then return false end
    local now=game:GetTimeSeconds(t.pc)
    if now<t.last then return false end
    t.last=now
    if not t.host then return U.same(t.peer,peerState(game,t.pc)) end
    if not U.valid(t.remote) or not U.same(t.peer,t.remote.PlayerState)
        or t.remote:IsLocalController() or not t.remote:HasAuthority()
        or game:GetNumPlayerControllers(t.pc)~=2 then return false end
    local a,b=game:GetPlayerController(t.pc,0),game:GetPlayerController(t.pc,1)
    return (U.same(a,t.pc) and U.same(b,t.remote)) or (U.same(a,t.remote) and U.same(b,t.pc))
end
local function canResume()
    return bond~=nil and U.safe("verify paired connection",sameSession)==true
end
-- Retain only identities while waiting. Never keep an initial pawn or an
-- argument borrowed from a hook alive across a load or a map transition.
local function stable(pc,p,authority,now)
    local game=U.game()
    local count=game:GetNumPlayerStates(pc)
    if not U.ready(p) or not U.same(pc.PlayerState,p.PlayerState)
        or not U.same(pc.Pawn,p) or not U.valid(p.CharacterMovement)
        or count<1 or count>2 or (not authority and count~=2)
        or (authority and game:GetNumPlayerControllers(pc)~=count) then
        roster=nil
        return false
    end
    local key=(authority and "host" or "guest").."/"..count.."/"..pc:GetAddress()
        .."/"..p:GetAddress().."/"..pc.PlayerState:GetAddress().."/"..p.CharacterMovement:GetAddress()
    local guest,pawn
    if authority and count==2 then
        guest,pawn=U.other({pc=pc,pawn=p})
        if not guest or not U.valid(pawn.CharacterMovement) then roster=nil;return false end
        key=key.."/"..guest:GetAddress().."/"..pawn:GetAddress().."/"..guest.PlayerState:GetAddress()
            .."/"..pawn.CharacterMovement:GetAddress()
    end
    if not roster or roster.key~=key or now<roster.last then
        roster={key=key,since=now,last=now}
        U.log(("Waiting %gs for a stable %d-player world"):format(waitSeconds,count))
        return false
    end
    roster.last=now
    return now-roster.since>=waitSeconds,guest,pawn
end
local function context(pc,pawn,role,now)
    local owner=role=="host" or role=="remote"
    local c={pc=pc,pawn=pawn,move=pawn.CharacterMovement,role=role,
        guest=role=="guest",remote=role=="remote",authority=owner,weapon={},ward={},
        attempts=0,nextGrant=now+2,statsAt=now+9,equipAt=now,guardAt=now,
        drawAt=now+0.5,keyWasDown={},last={},nextScan=now,shieldUntil=0}
    local level=owner and U.safe("read Agility",U.level,pawn,c) or 0
    c.state=R.new(level,now)
    if owner then c.hostPC=c.remote and me.pc or pc end
    if c.remote then c.feedback=function(msg) L.notify(c.pc,msg) end end
    V.init(c)
    return c
end

local function drop(c)
    if not c then return end
    if c.authority then U.safe("lower shield",E.lower,c) end
    if c.role~="observer" then U.safe("restore movement",F.release,c) end
    U.safe("remove models",V.destroy,c)
end
local function unlink(keep,reason)
    keep=keep and canResume()
    if keep then
        U.log("Pair paused: "..reason)
    else
        if bond or other or (me and me.linked) then U.log("Pair ended: "..reason) end
        bond=nil
    end
    if other and other.remote and U.valid(other.pc) and U.same(other.pc.Pawn,other.pawn) then
        if keep and U.valid(other.pawn) and other.pawn:IsAlive() then
            local s=other.state
            bond.survivor={address=other.pawn:GetAddress(),charge=s.charge,
                shots=s.shots,phaserReady=s.phaserReady,bladeReady=s.bladeReady,switchReady=s.switchReady,
                shield=s.shieldReady,smite=s.smiteReady,kit=other.grantsComplete}
        end
        if U.same(other.pc.PlayerState,other.identity) and U.valid(other.pawn) and other.pawn:IsAlive() then
            L.notify(other.pc,keep and L.paused or L.closed)
        end
    end
    drop(other)
    other,offer=nil,nil
    if me then
        if me.guest and me.linked then
            drop(me)
            me.state.shieldEnd=0
            V.init(me)
        end
        me.linked,me.invited,me.shieldUntil,me.peerState=false,nil,0,nil
        me.paused=keep and me.guest or false
    end
end
local function leave(keep,reason)
    roster,settled,kitAt=nil,false,0
    L.disable()
    unlink(keep,reason or "session reset")
    drop(me)
    me=nil
    L.drain()
end
local function render(c,now,dt)
    if not cfg.visuals or now<c.drawAt then return end
    if now>=c.equipAt then
        c.equipAt=now+0.25
        if not c.equipmentChecked then
            c.held,c.heldKind=U.safe("equipment",U.trace,c,"first equipped item",E.held,c)
            c.equipmentChecked=true
        else c.held,c.heldKind=U.safe("equipment",E.held,c) end
    end
    U.safe("draw "..c.role,V.update,c,now,dt,c.held,c.heldKind)
end

local function busy(c)
    local p=c.pawn
    return p:IsInVehicle() or p:IsRagdolling() or p:IsLayingDown()
end
local function keys(c,active)
    local a={}
    a.pair=U.pressed(c,cfg.pairKey,active)
    a.wings=U.pressed(c,cfg.flyKey,active)
    a.shield=U.pressed(c,cfg.shieldKey,active)
    a.attack=U.pressed(c,cfg.smiteKey,active)
    if cfg.phaserMouse and U.pressed(c,"LeftMouseButton",active) and not a.attack and c.hadControl then
        local _,kind=U.safe("primary weapon",E.held,c)
        a.phaser=kind=="phaser"
    end
    c.hadControl=active
    if U.pressed(c,cfg.chargeKey,active) then
        if U.down(c.pc,"LeftShift") or U.down(c.pc,"RightShift") then
            if c.guest then U.say(c,"Only the host can check a stuck zombie.")
            elseif cfg.corpseKeyEnabled then a.corpse=true end
        else a.charge=true end
    end
    if U.pressed(c,cfg.statusKey,active) then
        if U.down(c.pc,"LeftShift") or U.down(c.pc,"RightShift") then a.kit=true
        else a.status=true end
    end
    return a
end

-- Private confirmations of takeoff and descent. Inputs never contain
-- coordinates, stats, target IDs, damage values or a client-selected range.
local function flightNotice(c)
    local s=c.state
    if s.phase=="flight" then
        L.notify(c.pc,("Flying at %d m/s | %d m left"):format(math.floor(cfg.speed),math.floor(s.charge)))
    elseif s.phase=="glide" then L.notify(c.pc,"Descending")
    else L.notify(c.pc,"Landed") end
end
local function publish(c,now)
    if not other or not other.remote then return end
    if c.remote then
        if c.sentPhase~=c.state.phase then
            flightNotice(c)
            c.sentPhase=c.state.phase
        end
    else
        if (c.sentShield or 0)~=c.state.shieldEnd then
            c.sentShield=c.state.shieldEnd
            local left=math.max(0,math.ceil(c.sentShield-now))
            L.notify(other.pc,left>0 and ("Partner shield | "..left.."s") or "Partner shield down")
        end
        if c.flash and c.flash>now and c.sentFlash~=c.flash then
            c.sentFlash=c.flash
            L.notify(other.pc,"Partner smite")
        end
        if c.phaserFlash and c.phaserFlash>now and c.sentPhaser~=c.phaserFlash then
            c.sentPhaser=c.phaserFlash
            L.notify(other.pc,("Partner phaser  |  %.1f m"):format(c.beamMetres or cfg.phaserRange))
        end
        if c.bladeFlash and c.bladeFlash>now and c.sentBlade~=c.bladeFlash then
            c.sentBlade=c.bladeFlash
            L.notify(other.pc,"Partner sweep")
        end
    end
end
local function pollAuthority(c,now,dt,active,a)
    local s=c.state
    if now>=c.guardAt or (s.shieldEnd>0 and now>=s.shieldEnd) then
        c.guardAt=now+0.15
        if s.shieldEnd>0 then E.checkShield(c,now) end
    end
    if now>=c.statsAt then
        c.statsAt=now+10
        local level=U.safe("Agility",U.level,c.pawn,c)
        if level and level~=s.level then
            R.level(s,level)
            U.say(c,"Agility "..level.."  |  Wing range "..s.capacity.." m")
        end
    end
    if a.status then
        U.say(c,R.status(s,now))
        if c.remote and s.phase~="ground" then flightNotice(c) end
    end
    if settled and a.kit then U.safe("kit retry",U.trace,c,"retry kit",E.retry,c,now) end
    -- Keep two players' inventory passes on separate game ticks too.
    if settled and not c.grantsComplete and now>=c.nextGrant and now>=kitAt then
        kitAt=now+0.25
        U.safe("starter kit",U.trace,c,"kit pass",E.start,c,now)
    end
    if busy(c) then
        if s.phase~="ground" then F.release(c) end
        if s.shieldEnd>0 then E.lower(c) end
    else
        if active and a.shield then U.safe("shield",U.trace,c,"shield",E.shield,c,now) end
        if active and a.charge then U.safe("recharge",U.trace,c,"switch recharge",A.charge,c,now)
        elseif active and a.phaser then U.safe("phaser",U.trace,c,"phaser trigger",A.attack,c,now,true)
        elseif active and a.attack then U.safe("attack",U.trace,c,"weapon action",A.attack,c,now)
        elseif active and a.smite then U.safe("smite",U.trace,c,"smite",E.smite,c,now) end
        F.update(c,now,dt,active,active and a.wings)
    end
    if c.role=="host" and (a.corpse or c.corpseCheck) then
        if settled and active then U.safe("corpse check",A.corpse,c,now,a.corpse)
        else c.corpseCheck=nil end
    end
    publish(c,now)
    render(c,now,dt)
end

local function samePlayer(c,pc,p)
    return c and U.same(pc,c.pc) and U.same(p,c.pawn) and U.same(c.identity,pc.PlayerState)
end
local function linkGuest(pc,p,now,restore)
    other=context(pc,p,"remote",now)
    other.identity=pc.PlayerState
    other.sentPhase="ground"
    offer=nil
    local prior=restore and bond and bond.survivor
    if prior and prior.address==p:GetAddress() then
        other.state.charge=math.min(other.state.capacity,prior.charge)
        other.state.shieldReady,other.state.smiteReady=prior.shield,prior.smite
        other.state.shots,other.state.phaserReady=prior.shots,prior.phaserReady
        other.state.bladeReady,other.state.switchReady=prior.bladeReady,prior.switchReady
        other.grantsComplete=prior.kit
    end
    if not L.notify(pc,restore and L.restored or L.linked) then
        drop(other);other=nil
        bond=nil
        U.say(me,"Check the guest notification channel")
        return
    end
    remember(now)
    me.sentShield=0
    U.say(me,restore and "Seraph Duo | Pair restored" or "Seraph Duo linked. Both players have independent powers.")
    U.log(restore and "Restored guest on listen host." or "Paired guest on listen host.")
end
local delay={wings=0.45,shield=0.7,smite=0.7,attack=0.45,phaser=0.45,charge=1,kit=3,status=1.0}
local function host(now,dt,active,a,batch,pc,p)
    local remoteActions={}
    if bond and not other and not canResume() then
        unlink(false,"connection changed during respawn")
        L.disable()
    end
    -- World partition streaming can make stable() return false for one
    -- frame. An existing pair with both live identities is still valid.
    -- Keep movement/ward timers running and defer all new kit writes.
    if not settled then
        pc,p=nil,nil
        if other and canResume() and U.same(other.pc,bond.remote)
            and U.same(other.pc.Pawn,other.pawn) and other.pawn:IsAlive()
            and U.same(other.identity,other.pawn.PlayerState)
            and U.same(other.move,other.pawn.CharacterMovement) and other.pawn:HasAuthority() then
            pc,p=other.pc,other.pawn
            if not other.streaming then U.log("Keeping paired guest while loading.");other.streaming=true end
        end
    elseif other and other.streaming then
        other.streaming=nil
        U.log("Both characters stable again. Pair retained.")
    end
    if other and not samePlayer(other,pc,p) then
        unlink(true,"guest character unavailable")
        L.disable()
    end
    if not other and bond and settled then
        if pc and U.same(pc,bond.remote) and U.same(me.pc,bond.pc) and canResume()
            and L.enable(me,pc,p) then
            linkGuest(pc,p,now,true)
        else
            unlink(false,"connection changed or hook unavailable")
        end
    end
    if offer and (now>offer.untilTime or not samePlayer(offer,pc,p)) then offer=nil end
    -- The first ready message can land under the loading screen. Give
    -- the host one later reminder, without sending chat or pairing anyone.
    if not pc or other or offer or a.pair then me.inviteHint=nil
    elseif settled and cfg.enableHooks then
        if not me.inviteHint then me.inviteHint=now+20
        elseif active and now>=me.inviteHint then
            me.inviteHint=math.huge
            U.say(me,"Guest unpaired  |  Press F7 to invite, then your guest presses F7")
        end
    end
    if a.pair then
        if not settled then U.say(me,"Wait for both characters to finish loading before F7.")
        elseif not pc then U.say(me,"Invite after one guest has fully entered the world.")
        elseif not L.enable(me,pc,p) then U.say(me,"Missing Server_Say hook. See UE4SS.log.")
        else
            offer={pc=pc,pawn=p,identity=pc.PlayerState,untilTime=now+60}
            if L.notify(pc,L.invite) then U.say(me,"Invite sent. Guest accepts with F7 within 60s.")
            else offer=nil;U.say(me,"Could not deliver the invitation.") end
        end
    end
    for _,e in ipairs(batch) do
        if e.kind=="request" then
            local op=e.value
            if op=="join" and offer and L.matches(offer,e) then
                if other then
                    -- A guest may have missed our last acknowledgement.
                    -- Resync without resetting cooldowns, range or gear.
                    offer=nil
                    L.notify(pc,L.linked)
                    flightNotice(other)
                    U.say(me,"Seraph Duo link refreshed.")
                else
                    linkGuest(pc,p,now)
                end
            elseif other and L.matches(other,e) and delay[op] and now>=(other.last[op] or 0) then
                other.last[op]=now+delay[op]
                remoteActions[op]=true
            end
        end
    end
    if not other and not offer and L.ready("request") then L.disable() end
    pollAuthority(me,now,dt,active,a)
    if other then pollAuthority(other,now,dt,true,remoteActions) end
end

local function beamDistance(msg)
    local units=msg:match("  |  (%d+%.%d) m")
    return math.min(cfg.phaserRange,math.max(.1,tonumber(units) or cfg.phaserRange))
end
local function notice(msg,now)
    if msg==L.invite then
        me.invited=now+60
        U.log("Received pairing invitation. F7 accepts.")
    elseif msg==L.closed then unlink(false,"host ended the link")
    elseif msg==L.paused and me.linked then unlink(true,"host respawning")
    elseif msg==L.restored and canResume() then
        me.linked,me.paused,me.invited=true,false,nil
        U.log("Host confirmed automatic pair restoration.")
    elseif msg==L.linked and (me.linked or (me.invited and now<=me.invited+3)) then
        me.linked=true;me.invited=nil;me.paused=false
        remember(now)
        U.log("Linked to listen host.")
    elseif me.linked then
        local speed=msg:match("^Flying at (%d+) m/s | %d+ m left$")
        local ward=msg:match("^Holy Shield  |  Protected for (%d+)s$")
        local partnerWard=msg:match("^Partner shield | (%d+)s$")
        if speed then F.confirm(me,"flight",now,tonumber(speed))
        elseif msg=="Descending" then F.confirm(me,"glide",now)
        elseif msg=="Landed" then F.confirm(me,"ground",now)
        elseif ward then me.state.shieldEnd=now+math.min(60,tonumber(ward))
        elseif msg=="Holy Shield lowered" then me.state.shieldEnd=0
        elseif msg:match("^Smite  |  %d+ struck$") then me.flash=now+0.35
        elseif msg:match("^Phaser %a+  |  %d+/%d+ shots") then
            U.log("Guest receipt: "..msg)
            if msg:match("^Phaser hit ") or msg:match("^Phaser miss ") or msg:match("^Phaser unconfirmed ") then
                me.beamMetres=beamDistance(msg)
                me.phaserFlash,me.equipAt=now+0.4,0
            end
        elseif msg:match("^Bat'leth  |  %d+ struck$") then me.bladeFlash=now+0.23
        elseif partnerWard then me.shieldUntil=now+math.min(60,tonumber(partnerWard))
        elseif msg=="Partner shield down" then me.shieldUntil=0
        elseif msg=="Partner smite" then me.partnerFlash=now+0.35 end
        if msg=="Partner phaser" or msg:match("^Partner phaser  |  %d+%.%d m$") then
            me.partnerRange=beamDistance(msg)
            me.partnerPhaser=now+0.4
            if other then other.equipAt=0 end
        elseif msg=="Partner sweep" then me.partnerBlade=now+0.23 end
    end
end
local function observe(now,dt)
    if now>=me.nextScan then
        me.nextScan=now+0.6
        local p=U.partner(me.pawn)
        if other and not U.same(p,other.pawn) then drop(other);other=nil end
        if p and not other then
            -- Losing sight of an actor, or finding a stale replica, affects
            -- only its cosmetic overlay. It cannot revoke the local link.
            if bond and not U.same(bond.peer,p.PlayerState) then return end
            if me.peerState and not U.same(me.peerState,p.PlayerState) then return end
            me.peerState=p.PlayerState
            other=context(nil,p,"observer",now)
        end
    end
    if other and U.valid(other.pawn) and U.valid(other.move) then
        other.state.phase=other.move.MovementMode==5 and "flight" or "ground"
        other.state.shieldEnd=me.shieldUntil
        other.flash=me.partnerFlash
        other.beamMetres=me.partnerRange
        other.phaserFlash,other.bladeFlash=me.partnerPhaser,me.partnerBlade
        render(other,now,dt)
    end
end
local function guest(now,dt,active,a,batch)
    if U.game():GetNumPlayerStates(me.pawn)~=2 then
        if me.linked or me.invited then unlink(false,"player count changed") end
        return
    end
    for _,e in ipairs(batch) do
        if e.kind=="notice" and L.matches(me,e) then notice(e.value,now) end
    end
    if a.pair and me.invited and now<=me.invited then
        L.request(me,"join")
        a.pair=false
    elseif not me.linked then
        if (a.pair or a.wings or a.shield or a.attack or a.phaser or a.charge or a.status or a.kit) and now>=(me.hintAt or 0) then
            me.hintAt=now+3
            if me.invited and now<=me.invited then U.say(me,"Seraph | Press F7 to accept the invitation.")
            elseif me.paused then U.say(me,"Seraph | Waiting for host. F7 on both PCs can refresh the pair.")
            elseif a.attack or a.phaser then
                U.say(me,"Weapon offline  |  Host presses F7, then you press F7.")
            else U.say(me,"Seraph unpaired | Host presses F7 first, then you press F7.") end
        end
        return
    end
    if not me.linked then return end
    if a.pair then a.status=true end
    for _,op in ipairs({"wings","shield","attack","phaser","charge","status","kit"}) do
        if a[op] and now>=(me.last[op] or 0) then
            me.last[op]=now+delay[op]
            L.request(me,op)
        end
    end
    F.pilot(me,now,active)
    render(me,now,dt)
    U.safe("observe partner",observe,now,dt)
end

local idle=0
local function tick()
    if not me then
        if idle>0 then idle=idle-1;return end
        idle=7
        if bond and not canResume() then
            U.log("Forgot pair while waiting: connection or player state changed.")
            bond=nil
        end
        local pc,pawn=U.player()
        if not pc or not U.valid(pawn.CharacterMovement) then roster=nil;return end
        local authority=pawn:HasAuthority() and pc:HasAuthority()
        local game=U.game()
        if game:IsGamePaused(pc) then return end
        local now=game:GetTimeSeconds(pc)
        if not stable(pc,pawn,authority,now) then return end
        settled,kitAt=true,now
        me=context(pc,pawn,authority and "host" or "guest",now)
        me.identity=pc.PlayerState
        if bond and (bond.host~=authority or not U.same(pc,bond.pc)) then bond=nil end
        U.log("Character ready: "..me.role..".")
        if not bond and cfg.enableHooks and game:GetNumPlayerStates(pc)==2 then
            U.say(me,me.guest and "Seraph ready | Wait for the F7 invite" or "Seraph ready | F7 to invite")
        end
        if me.guest and L.enable(me,pc,pawn) and canResume() then
            -- The host can finish its delay while this hook is offline.
            -- No chat is sent on recovery. The host still validates every key.
            me.linked=true
            U.say(me,"Seraph | Same pair after respawn. F6 to check status.")
        end
    end
    if not U.valid(me.pc) or not U.valid(me.pawn) or not U.valid(me.move)
      or not U.same(me.pc.Pawn,me.pawn) or not me.pawn:IsAlive()
      or not U.same(me.identity,me.pc.PlayerState) or not U.same(me.identity,me.pawn.PlayerState)
      or not U.same(me.move,me.pawn.CharacterMovement) or not me.pc:IsLocalController()
      or me.authority~=me.pawn:HasAuthority() then leave(true,"local character changed");return end
    local game=U.game()
    if game:IsGamePaused(me.pc) then return end
    local now=game:GetTimeSeconds(me.pc)
    if now<me.state.lastTime or (me.authority and game:GetNumPlayerControllers(me.pc)>2) then
        leave(false,"world or player count changed");return
    end
    local dt=math.min(0.25,now-me.state.lastTime)
    me.state.lastTime=now
    if me.guest and game:GetNumPlayerStates(me.pc)~=2 then leave(false,"player count changed");return end
    if me.guest and bond and now>=(me.verifyAt or 0) then
        me.verifyAt=now+1
        if not canResume() then unlink(false,"paired player state changed");return end
    end
    local remotePC,remotePawn
    if me.authority then
        local wasSettled=settled
        settled,remotePC,remotePawn=stable(me.pc,me.pawn,true,now)
        if settled and not wasSettled then
            me.nextGrant=math.max(now+2,me.nextGrant)
            if not bond then U.say(me,game:GetNumPlayerStates(me.pc)==2 and "Seraph ready | F7 to invite" or "Seraph ready") end
        end
    end
    local active=not busy(me) and not me.pc.bShowMouseCursor and not me.pc:IsMoveInputIgnored()
    local a=keys(me,active)
    local batch=L.drain()
    if me.authority then host(now,dt,active,a,batch,remotePC,remotePawn)
    else guest(now,dt,active,a,batch) end
end
local running=false
local function update()
    if running then return end
    running=true
    local ok,why=pcall(tick)
    if not ok then
        U.once("update "..tostring(why),"Resetting session: "..tostring(why))
        U.safe("cleanup",leave)
        idle=60
    end
    running=false
end
U.log("Duo 1.0.5 | Waiting for a character. Simple="..tostring(cfg.simpleWings)
    .." visuals="..tostring(cfg.visuals).." kit="..tostring(cfg.autoKit).." hooks="..tostring(cfg.enableHooks))
if type(LoopInGameThreadWithDelay)=="function" then
    LoopInGameThreadWithDelay(25,update)
else
    U.log("Install VEINStable UE4SS 4.x.")
end
