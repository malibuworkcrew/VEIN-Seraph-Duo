local U=require("seraph_ue")
local A=require("seraph_art")
local cfg=require("seraph_config")
local V={}
local function vec(x,y,z) return {X=x,Y=y,Z=z} end
local function rot(p,y,r) return {Pitch=p,Yaw=y,Roll=r} end
local zero=vec(0,0,0)
local one=vec(1,1,1)
local identity={Translation=zero,Scale3D=one,Rotation={W=1,X=0,Y=0,Z=0}}
local function pose(o,loc,rotation,scale)
    o:K2_SetRelativeLocationAndRotation(loc,rotation,false,{},true)
    o:SetRelativeScale3D(scale)
end
local function discard(ctx,group)
    if not group then return end
    for i=#group,1,-1 do
        local part=group[i]
        if U.valid(part) then
            pcall(function() part:SetVisibility(false,false) end)
            pcall(function() part:K2_DestroyComponent(ctx.pawn) end)
        end
    end
end
local function add(ctx,group,path,parent)
    local cls=assert(U.asset(path),"Missing "..path)
    local part=ctx.pawn:AddComponentByClass(cls,true,identity,false)
    assert(U.valid(part),"Could not create "..path)
    group[#group+1]=part
    if path~="/Script/Engine.SceneComponent" then
        part:SetCollisionEnabled(0)
        part:SetGenerateOverlapEvents(false)
    end
    local attached=part:K2_AttachToComponent(parent,FName("None"),0,0,0,false)
    assert(attached~=false,"Cannot attach "..path)
    return part
end

local function color(ctx,o,i,rgb)
    local mat=U.asset("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial",true)
    if not U.valid(mat) then U.once("basicmat","BasicShapeMaterial unavailable");return end
    local key=table.concat(rgb,"/")
    local mid=ctx.materials[key]
    if not U.valid(mid) then
        mid=o:CreateDynamicMaterialInstance(i,mat,FName("None"))
        if not U.valid(mid) then o:SetMaterial(i,mat); return end
        mid:SetVectorParameterValue(FName("Color"),{R=rgb[1],G=rgb[2],B=rgb[3],A=1})
        ctx.materials[key]=mid
    else
        o:SetMaterial(i,mid)
    end
end

local function sculpt(ctx,group,parent,kind,side)
    local mesh=add(ctx,group,"/Script/ProceduralMeshComponent.ProceduralMeshComponent",parent)
    local sections=A[kind](side)
    for i,part in ipairs(sections) do
        mesh:CreateMeshSection(i-1,part.vertices,part.triangles,part.normals,{},{},{},false)
        assert(mesh:GetNumSections()>=i,"Empty geometry section")
        U.safe("material",color,ctx,mesh,i-1,part.color)
    end
    local center,extent,radius={},{},{}
    U.safe("bounds",function()
        U.system():GetComponentBounds(mesh,center,extent,radius)
    end)
    if extent.Z and extent.Z<1 then error("Empty procedural mesh bounds") end
    return mesh
end

-- Compatibility rendering for bridges that cannot marshal an array of
-- FVector. These parts reference engine primitives already on this PC.
local function simple(ctx,group,parent,kind,side)
    local root=add(ctx,group,"/Script/Engine.SceneComponent",parent)
    local gold,white,blue={1,0.54,0.08},{0.96,0.92,0.79},{0.015,0.06,0.19}
    local function primitive(name,loc,ang,scale,rgb)
        local asset=assert(U.asset("/Engine/BasicShapes/"..name.."."..name,true))
        local o=add(ctx,group,"/Script/Engine.StaticMeshComponent",root)
        assert(o:SetStaticMesh(asset)~=false)
        pose(o,loc,ang,scale)
        U.safe("basic tint",color,ctx,o,0,rgb)
    end
    local function box(x,y,z,w,d,h,c)
        primitive("Cube",vec(x,y,z),rot(0,0,0),vec(w/100,d/100,h/100),c)
    end
    if kind=="wing" then
        for i=0,10 do
            local t=i/10
            local y,z=6+62*t,12+45*t
            local dy,dz=10+98*t,-68+99*t*t
            local l=math.sqrt(dy*dy+dz*dz)
            primitive("Sphere",vec(-0.15*(y+dy/2),side*(y+dy/2),z+dz/2),
                rot(0,0,side*math.deg(math.atan(dy,dz))),vec(0.078,0.192,l*0.0117),white)
        end
        primitive("Sphere",vec(-7,side*51,39),rot(0,0,side*57),vec(.18,.27,1.28),white)
        primitive("Sphere",vec(-15,side*51,41),rot(0,0,side*57),vec(.055,.066,1.3),gold)
    elseif kind=="cross" then
        box(0,0,24,5,6,77,gold);box(0,0,43,5,42,7,gold)
        box(3,0,34,1,3,50,blue);box(3,0,43,1,37,3,blue)
    else
        primitive("Sphere",vec(9,0,0),rot(0,0,0),vec(.12,.56,.72),gold)
        primitive("Sphere",vec(11,0,0),rot(0,0,0),vec(.12,.49,.65),blue)
        box(17,0,0,2,5,49,white);box(17,0,8,2,35,5,white)
    end
    return root
end

local function make(ctx,parent,kind,side)
    local group={}
    if not (kind=="wing" and cfg.simpleWings) and not ctx.simple then
        local ok,res=pcall(sculpt,ctx,group,parent,kind,side)
        if ok then return group end
        discard(ctx,group)
        U.once("simple","Using simpler models. "..tostring(res))
        ctx.simple=true
        group={}
    end
    local ok,err=pcall(simple,ctx,group,parent,kind,side)
    if ok then return group end
    discard(ctx,group)
    error(err)
end

function V.init(ctx)
    ctx.visual={wings={},spread=0,updateAt=0}
    ctx.materials={}
end

local function wings(ctx,now,dt)
    local vis=ctx.visual
    local target=ctx.state.phase=="ground" and 0 or 1
    local k=vis.spread+math.min(dt*8,1)*(target-vis.spread)
    vis.spread=k
    local flash=ctx.flash and now<ctx.flash
    local angle=(1-k)*(40+1.4*math.sin(now*2.5))+k*math.sin(now*8)*10
    local sc=0.65+k*0.35
    if flash then angle=5; sc=1 end
    local height=cfg.wingHeight-(ctx.pawn.bIsCrouched and 13 or 0)
    for _,side in ipairs({-1,1}) do
        local g=vis.wings[side]
        if not g or not U.valid(g[1]) then
            discard(ctx,g)
            g=make(ctx,ctx.pawn:K2_GetRootComponent(),"wing",side)
            vis.wings[side]=g
        end
        pose(g[1],vec(-cfg.wingBack,side*11,height),rot(0,side*(24-19*k),side*angle),vec(sc,sc,sc))
    end
    if not vis.reported then
        U.log((ctx.simple or cfg.simpleWings) and "Wings attached (simple)." or "Wings attached (procedural).")
        vis.reported=true
    end
end

local function unmask(ctx)
    local v=ctx.visual
    if v.wasVisible and U.valid(v.host) then pcall(function() v.host:SetVisibility(true,false) end) end
    v.wasVisible,v.host=nil,nil
    discard(ctx,v.cross)
    v.cross=nil
end

-- Align the handle with the mesh's longest dimension, preserving the
-- original grip origin and all of VEIN's melee animations and traces.
local function orientation(host)
    local axis,flip=cfg.weaponAxis,cfg.weaponFlip
    if axis=="auto" then
        axis="Z"
        if host:IsA("/Script/Engine.StaticMeshComponent") then
            local lo,hi={},{}
            host:GetLocalBounds(lo,hi)
            if lo.X and hi.X then
                local x,y,z=hi.X-lo.X,hi.Y-lo.Y,hi.Z-lo.Z
                if x>y and x>z then axis="X" elseif y>z then axis="Y" end
                if math.abs(lo[axis])>math.abs(hi[axis]) then flip=not flip end
            end
        end
    end
    local sign=flip and -1 or 1
    if axis=="X" then return rot(-90*sign,0,cfg.weaponTwist) end
    if axis=="Y" then return rot(0,cfg.weaponTwist,90*sign) end
    return rot(0,cfg.weaponTwist,flip and 180 or 0)
end

local function weapon(ctx,held)
    local v=ctx.visual
    local host=U.valid(held) and held:GetMesh() or nil
    if U.same(v.host,host) and v.cross and U.valid(v.cross[1]) then return end
    unmask(ctx)
    if not U.valid(host) then return end
    local angle=orientation(host)
    v.cross=make(ctx,host,"cross")
    pose(v.cross[1],cfg.weaponOffset,angle,one)
    v.host=host
    v.wasVisible=host:IsVisible()
    if v.wasVisible then host:SetVisibility(false,false) end
end
local function shield(ctx,now)
    local v=ctx.visual
    if now<ctx.state.shieldEnd then
        if not v.ward or not U.valid(v.ward[1]) then
            v.ward=make(ctx,ctx.pawn:K2_GetRootComponent(),"shield")
        end
        local h=ctx.pawn.bIsCrouched and 9 or 23
        pose(v.ward[1],vec(34,-31,h+1.3*math.sin(now*3.5)),rot(0,-14,0),one)
    elseif v.ward then
        discard(ctx,v.ward)
        v.ward=nil
    end
end

function V.update(ctx,now,dt,held)
    if not cfg.visuals then return end
    local v=ctx.visual
    -- Avoid repeated creation attempts if an engine update changes an API.
    if not v.wingError then
        local ok,err=pcall(wings,ctx,now,dt)
        if not ok then v.wingError=true; U.log("Wings: "..tostring(err)) end
    end
    if now>=v.updateAt then
        v.updateAt=now+0.14
        if not v.weaponError then
            local ok,err=pcall(weapon,ctx,held)
            if not ok then v.weaponError=true;unmask(ctx);U.log("Weapon: "..tostring(err)) end
        end
    end
    if not v.guardError then
        local ok,err=pcall(shield,ctx,now)
        if not ok then v.guardError=true;U.log("Shield: "..tostring(err)) end
    end
end

function V.destroy(ctx)
    local v=ctx.visual
    if not v then return end
    unmask(ctx)
    discard(ctx,v.ward)
    for _,g in pairs(v.wings) do discard(ctx,g) end
    ctx.visual=nil
end
return V
