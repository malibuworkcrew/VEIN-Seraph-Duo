-- Shared UE4SS v4 adapter. Only call from the game thread.
local cfg=require("seraph_config")
local U={}
local warned,assets={},{}
function U.log(msg)
    print("[Seraph] "..tostring(msg).."\n")
end
function U.once(key,msg)
    if not warned[key] then warned[key]=true; U.log(msg) end
end
function U.safe(key,fn,...)
    local ok,a,b,c=pcall(fn,...)
    if ok then return a,b,c end
    U.once(key,key.." - "..tostring(a))
end
function U.valid(obj)
    return obj~=nil and obj:IsValid()
end
function U.same(a,b)
    return U.valid(a) and U.valid(b) and a:GetAddress()==b:GetAddress()
end

function U.asset(path,load)
    local obj=assets[path]
    if U.valid(obj) then return obj end
    obj=StaticFindObject(path)
    if load and not U.valid(obj) then
        local packageName=path:match("^([^%.]+)")
        pcall(LoadAsset,packageName)
        obj=StaticFindObject(path)
        if not U.valid(obj) then
            pcall(LoadAsset,path)
            obj=StaticFindObject(path)
        end
    end
    if U.valid(obj) then assets[path]=obj; return obj end
end
function U.bp(path)
    return U.asset(path.."."..path:match("([^/]+)$").."_C",true)
end
function U.game() return assert(U.asset("/Script/Engine.Default__GameplayStatics")) end
function U.system() return assert(U.asset("/Script/Engine.Default__KismetSystemLibrary")) end
function U.say(ctx,msg)
    U.log(msg)
    if cfg.showNotifications then
        U.safe("notification",function()
            ctx.pc:Client_SendNotification(FText(msg),0,2.6)
        end)
    end
end
function U.pos(actor)
    local p=actor:K2_GetActorLocation()
    return {X=p.X,Y=p.Y,Z=p.Z}
end
function U.isSolo(pc,pawn)
    if not pc:IsLocalController() or not pawn:HasAuthority() then return false end
    if U.system():IsStandalone(pawn) then return true end
    -- Local hosts can run a solo game as a listen server.
    return U.game():GetNumPlayerControllers(pawn)==1
end

local helperOK,helpers=pcall(require,"UEHelpers")
function U.player()
    local pc
    if helperOK then
        pc=U.safe("local controller",function() return helpers:GetPlayerController() end)
    end
    if not U.valid(pc) then pc=FindFirstOf("VeinPlayerController") end
    if not U.valid(pc) then return end
    local pawn=pc.Pawn
    if not U.valid(pawn) or not pawn:IsA("/Script/Vein.VeinPlayerCharacter") then return end
    if not U.isSolo(pc,pawn) or not pawn:IsCharacterLoaded() or not pawn:IsAlive() then return end
    if pawn:IsLoadingWorldPartition() then return end
    return pc,pawn
end

function U.level(pawn)
    local stats=pawn:GetStats()
    if not U.valid(stats) then return end
    local stat=pawn.AgilityStat
    if not U.valid(stat) then stat=U.bp("/Game/Vein/Stats/ST_Agility") end
    if U.valid(stat) then return stats:GetStatLevel(stat) end
end

local keys={}
local failedKeys={}
local pending={}
local function bindAction(name)
    if name~=cfg.flyKey and name~=cfg.shieldKey and name~=cfg.smiteKey and name~=cfg.statusKey then return end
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
    ctx.keyWasDown[name]=down
    return active and down and last==false
end
function U.axis(pc,a,b)
    return (U.down(pc,a) and 1 or 0)-(U.down(pc,b) and 1 or 0)
end
return U
