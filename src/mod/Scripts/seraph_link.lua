-- Use VEIN's existing Local chat for deliberate player requests. No text is
-- suppressed or edited. Only exact phrases enter the queue. Replies use
-- private, server-originated HUD notifications addressed to the guest.
local U=require("seraph_ue")
local cfg=require("seraph_config")
local L={}
local tag="Seraph Duo | "
L.invite="Host invites you. F7 to join via local chat."
L.linked="Linked. G wings, H shield, Q smite, F6 status."
L.closed="Link ended."
local actions={join=true,wings=true,shield=true,smite=true,status=true,kit=true}
local inbox,installed={},{}
local function unpackArg(x)
    if type(x)=="string" then return x end
    return x:get()
end
local function receive(kind,context,message,channel)
    if #inbox>=24 then return end
    local pc=unpackArg(context)
    if not U.valid(pc) then return end
    local val=unpackArg(message)
    local str=type(val)=="string" and val or val:ToString()
    if type(str)~="string" or #str>160 then return end
    if kind=="request" then
        if not pc:HasAuthority() or pc:IsLocalController() then return end
        str=str:lower():match("^%s*seraph (%a+)%s*$")
        if not actions[str] then return end
        local cls=channel and unpackArg(channel)
        if not U.valid(cls) or cls:GetFName():ToString()~="CC_Local_C" then return end
    else
        if not pc:IsLocalController() or pc:HasAuthority() or str:sub(1,#tag)~=tag then return end
        str=str:sub(#tag+1)
    end
    local p=pc.Pawn
    if not U.valid(p) then return end
    -- Never retain a borrowed RemoteUnrealParam or the original message.
    inbox[#inbox+1]={kind=kind,controller=pc:GetAddress(),pawn=p:GetAddress(),value=str}
end
local function attach(kind,name)
    if installed[kind] then return end
    local path="/Script/Vein.VeinPlayerController:"..name
    local ok,info=pcall(function()
        return RegisterHook(path,function(context,message,channel)
            U.safe("read "..kind,receive,kind,context,message,channel)
        end)
    end)
    if ok then installed[kind]=true;U.log("Listening for "..name)
    else U.once("hook "..kind,"Could not register "..name..": "..tostring(info)) end
end

function L.enable()
    attach("request","Server_Say")
    attach("notice","Client_SendNotification")
end
function L.ready(kind) return installed[kind]==true end
function L.drain()
    local batch=inbox
    inbox={}
    return batch
end
function L.matches(c,e)
    return c and U.valid(c.pc) and U.valid(c.pawn) and
        e.controller==c.pc:GetAddress() and e.pawn==c.pawn:GetAddress() and U.same(c.pc.Pawn,c.pawn)
end
function L.notify(pc,message)
    if not U.valid(pc) or not pc:HasAuthority() or pc:IsLocalController() then return false end
    local ok,why=pcall(function()
        pc:Client_SendNotification(FText(tag..message),0,3.5)
    end)
    if not ok then U.once("duo notification","Could not send guest HUD notice: "..tostring(why)) end
    return ok
end
function L.request(c,action)
    if not c.guest or not actions[action] or c.pawn:HasAuthority() then return false end
    local message="Seraph "..action
    if cfg.chatShortcuts then
        local ok,why=pcall(function()
            local localChat=assert(U.bp("/Game/Vein/ChatCommands/CC_Local"),"CC_Local missing")
            c.pc:Say(message,localChat)
        end)
        if ok then return true end
        U.once("chat command",tostring(why))
    end
    U.say(c,"In Local chat, type: "..message)
    return false
end
return L
