-- Shared UE4SS v4 adapter. Only call from the game thread.
local cfg=require("seraph_config")
local U={}
local warned,assets={},{}
function U.log(msg)
    print("[Seraph] "..tostring(msg).."\n")
end
-- A missing END narrows the last native operation, but a process crash
-- cannot be caught by Lua and the log itself may still be buffered.
local serial=0
function U.trace(ctx,name,fn,...)
    if not cfg.traceNative then return fn(...) end
    serial=serial+1
    local prefix=("#%d %s %s"):format(serial,ctx and ctx.role or "local",name)
    U.log("BEGIN "..prefix)
    local result=table.pack(pcall(fn,...))
    if not result[1] then
        U.log("ERROR "..prefix.." "..tostring(result[2]))
        error(result[2],0)
    end
    U.log("END "..prefix)
    return table.unpack(result,2,result.n)
end
function U.once(key,msg)
    if not warned[key] then warned[key]=true; U.log(msg) end
end
function U.safe(key,fn,...)
    local ok,a,b,c=pcall(fn,...)
    if ok then return a,b,c end
    U.once(key,key.." - "..tostring(a))
end
local function validObject(obj)
    return obj.IsValid and obj:IsValid()
end
function U.valid(obj)
    if obj==nil then return false end
    -- A borrowed parameter (and some expired wrappers) has no IsValid.
    -- Only array readers may unwrap these, while their source is in scope.
    local ok,valid=pcall(validObject,obj)
    return ok and valid==true
end
function U.same(a,b)
    return U.valid(a) and U.valid(b) and a:GetAddress()==b:GetAddress()
end

function U.asset(path,load,ctx)
    local obj=assets[path]
    if U.valid(obj) then return obj end
    local function find()
        if load then return U.trace(ctx,"StaticFindObject "..path,StaticFindObject,path) end
        return StaticFindObject(path)
    end
    obj=find()
    if load and not U.valid(obj) then
        local packageName=path:match("^([^%.]+)")
        pcall(U.trace,ctx,"LoadAsset "..packageName,LoadAsset,packageName)
        obj=find()
        if not U.valid(obj) then
            pcall(U.trace,ctx,"LoadAsset "..path,LoadAsset,path)
            obj=find()
        end
    end
    if U.valid(obj) then assets[path]=obj; return obj end
end
function U.bp(path,ctx)
    return U.asset(path.."."..path:match("([^/]+)$").."_C",true,ctx)
end
function U.game() return assert(U.asset("/Script/Engine.Default__GameplayStatics")) end
function U.system() return assert(U.asset("/Script/Engine.Default__KismetSystemLibrary")) end
function U.say(ctx,msg)
    U.log(msg)
    if ctx.remote and ctx.feedback then
        ctx.feedback(msg)
        return
    end
    if cfg.showNotifications then
        U.safe("notification",U.trace,ctx,"local Client_SendNotification",function()
            ctx.pc:Client_SendNotification(FText(msg),0,2.6)
        end)
    end
end
function U.pos(actor)
    local p=actor:K2_GetActorLocation()
    return {X=p.X,Y=p.Y,Z=p.Z}
end
function U.ready(pawn)
    return U.valid(pawn) and pawn:IsA("/Script/Vein.VeinPlayerCharacter")
        and pawn:IsAlive() and pawn:IsCharacterLoaded() and not pawn:IsLoadingWorldPartition()
end

-- The listen host owns both controllers. Their indices can change on travel.
-- Resolve the other player afresh, then compare identity before dispatch.
function U.other(host)
    local pc=host.pc
    if not host.pawn:HasAuthority() or not pc:IsLocalController() then return end
    local game=U.game()
    if game:GetNumPlayerControllers(pc)~=2 then return end
    local a,b=game:GetPlayerController(pc,0),game:GetPlayerController(pc,1)
    local remote
    if U.same(a,pc) then remote=b elseif U.same(b,pc) then remote=a end
    if not U.valid(remote) or remote:IsLocalController() then return end
    local p=remote.Pawn
    if not U.ready(p) or not p:HasAuthority() or U.same(p,host.pawn) then return end
    if not U.same(remote.PlayerState,p.PlayerState) or U.same(pc.PlayerState,remote.PlayerState) then return end
    return remote,p
end

-- GetAllActorsOfClass can populate the Lua out table directly or return
-- an OutActors field. TArray:ForEach borrows each element as a parameter.
-- Resolve the parameter inside its callback and keep only concrete actors.
local function unwrap(entry)
    for depth=0,2 do
        if entry==nil then return end
        local kind=entry.type and entry:type()
        if kind and kind~="RemoteUnrealParam" and kind~="LocalUnrealParam" then return entry end
        if not kind and entry.IsValid then return entry end
        local read=entry.get or entry.Get
        if not read then return entry end
        if depth==2 then return end
        entry=read(entry)
    end
end
local function actorRef(entry)
    local actor=unwrap(entry)
    if actor and validObject(actor) then return actor,actor:GetAddress() end
end
function U.actors(results)
    local actors,seen={},{}
    local function append(entry)
        local ok,actor,address=pcall(actorRef,entry)
        if not ok then
            U.once("bad actor parameter","Skipped an unreadable actor parameter.")
        elseif actor and address and address~=0 and not seen[address] then
            seen[address]=true
            actors[#actors+1]=actor
        end
    end
    local function collect(list)
        if type(list)=="table" then list=rawget(list,"OutActors") or list end
        list=unwrap(list)
        if list==nil then return end
        if list.ForEach then
            list:ForEach(function(_,entry) append(entry) end)
        elseif type(list)=="table" then
            for index,entry in pairs(list) do
                if type(index)=="number" then append(entry) end
            end
        end
    end
    if not pcall(collect,results) then
        U.once("bad actor list","Could not read the actor list. Skipping this scan.")
        return {}
    end
    return actors
end

-- A guest cannot see the host controller. Select the one replicated
-- player pawn by its PlayerState, never a zombie, bot or preview actor.
function U.partner(pawn)
    local game=U.game()
    if game:GetNumPlayerStates(pawn)~=2 then return end
    local cls=U.asset("/Script/Vein.VeinPlayerCharacter")
    if not U.valid(cls) then return end
    local results,found={}
    game:GetAllActorsOfClass(pawn,cls,results)
    for _,p in ipairs(U.actors(results)) do
        if U.valid(p) and not U.same(p,pawn) and p:IsAlive() and U.valid(p.PlayerState)
            and not U.same(p.PlayerState,pawn.PlayerState) then
            if found then return end
            found=p
        end
    end
    return found
end

local helperOK,helpers=pcall(require,"UEHelpers")
function U.player()
    local pc
    if helperOK then
        pc=U.safe("local controller",function() return helpers:GetPlayerController() end)
    end
    if not U.valid(pc) or not pc:IsLocalController() then
        pc=FindFirstOf("VeinPlayerController")
        if U.valid(pc) and not pc:IsLocalController() then
            local game=U.game()
            local world=pc
            for i=0,math.min(1,game:GetNumPlayerControllers(world)-1) do
                local candidate=game:GetPlayerController(world,i)
                if U.valid(candidate) and candidate:IsLocalController() then pc=candidate;break end
            end
        end
    end
    if not U.valid(pc) or not pc:IsLocalController() then return end
    local pawn=pc.Pawn
    if not U.ready(pawn) then return end
    return pc,pawn
end

function U.level(pawn,ctx)
    local stats=U.trace(ctx,"GetStats",function() return pawn:GetStats() end)
    if not U.valid(stats) then return end
    local stat=pawn.AgilityStat
    if not U.valid(stat) then stat=U.bp("/Game/Vein/Stats/ST_Agility",ctx) end
    if U.valid(stat) then
        return U.trace(ctx,"GetStatLevel",function() return stats:GetStatLevel(stat) end)
    end
end

local keys={}
local failedKeys={}
local pending={}
local function bindAction(name)
    if name~=cfg.flyKey and name~=cfg.shieldKey and name~=cfg.smiteKey and name~=cfg.statusKey and name~=cfg.pairKey and name~=cfg.chargeKey then return end
    if Key and Key[name] and type(RegisterKeyBind)=="function" then
        RegisterKeyBind(Key[name],function() pending[name]=true end)
        U.log("Using a key binding for "..name)
    end
end
local function readKey(pc,name)
    if not keys[name] then keys[name]={KeyName=FName(name)} end
    return pc:IsInputKeyDown(keys[name])
end
function U.down(pc,name)
    if not failedKeys[name] then
        local ok,result=pcall(readKey,pc,name)
        if ok then return result end
        failedKeys[name]=true
        U.once("input","Key polling failed. Using available action bindings and native movement. "..tostring(result))
        U.safe("key fallback "..name,bindAction,name)
    end
    local result=pending[name]
    pending[name]=false
    return result==true
end
function U.nativeInput() return failedKeys[cfg.forwardKey] or failedKeys[cfg.upKey] end
function U.pressed(ctx,name,active)
    local last=ctx.keyWasDown[name]
    local down=U.down(ctx.pc,name)
    -- Pick up taps released before the next 25 ms sample if the engine
    -- still reports an edge this frame. Never fire from a held menu click.
    if not down and active and last==false and (name=="LeftMouseButton" or name==cfg.smiteKey)
        and keys[name] and not failedKeys[name] and not ctx.noEdge then
        local ok,edge=pcall(function() return ctx.pc:WasInputKeyJustPressed(keys[name]) end)
        if not ok then ctx.noEdge=true else down=edge==true end
    end
    ctx.keyWasDown[name]=down
    return active and down and last==false
end
function U.axis(pc,a,b)
    return (U.down(pc,a) and 1 or 0)-(U.down(pc,b) and 1 or 0)
end
return U
