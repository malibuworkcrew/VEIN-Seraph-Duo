-- Read-only proximity check, called on the host only for a recharge request.
local U=require("seraph_ue")
local R=require("seraph_rules")
local S={}
local classPath="/Script/Vein.LinkableSwitch"
-- Reflected ELinkableSwitchType in this VEIN build: None=0, LightSwitch=1.
local lightSwitch=1

local function matches(actor,origin,metres)
    if not U.valid(actor) or not actor:IsA(classPath) then return false end
    local kind=actor.SwitchType
    if kind~=lightSwitch and kind~="ELinkableSwitchType::LightSwitch" and kind~="LightSwitch" then
        return false
    end
    return R.distance(origin,U.pos(actor))<=metres
end

local function check(ctx,metres)
    -- The listen host has separate controllers for itself and its guest.
    -- Use the requesting controller's current pawn for both world and position.
    local pc,pawn=ctx.pc,ctx.pawn
    if not U.valid(pc) or not pc:HasAuthority() or not U.same(pc.Pawn,pawn)
        or not U.ready(pawn) or not pawn:HasAuthority()
        or not U.same(pc.PlayerState,pawn.PlayerState) then return false end
    local cls=U.asset(classPath)
    if not U.valid(cls) then
        U.once("switch class","Light switch class unavailable. Recharge skipped.")
        return false
    end
    local origin,results=U.pos(pawn),{}
    U.trace(ctx,"find light switches",function()
        U.game():GetAllActorsOfClass(pawn,cls,results)
    end)
    for _,actor in ipairs(U.actors(results)) do
        if U.safe("read light switch",matches,actor,origin,metres) then return true end
    end
    return false
end

function S.near(ctx,metres)
    if not ctx or ctx.authority~=true or ctx.guest or type(metres)~="number"
        or not (metres>0 and metres<math.huge) then return false end
    return U.safe("light switch search",check,ctx,metres)==true
end

return S
