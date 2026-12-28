local U=require("seraph_ue")
local cfg=require("seraph_config")
local V={}
local function vec(x,y,z) return {X=x,Y=y,Z=z} end
local function rot(p,y,r) return {Pitch=p,Yaw=y,Roll=r} end
local zero=vec(0,0,0)
local one=vec(1,1,1)
local identity={Translation=zero,Scale3D=one,Rotation={W=1,X=0,Y=0,Z=0}}
local function pose(ctx,o,label,loc,rotation,scale)
    assert(U.valid(ctx.pawn) and U.valid(o),"Missing owner or mesh")
    if label then
        U.trace(ctx,label.." pose",function()
            o:K2_SetRelativeLocationAndRotation(loc,rotation,false,{},true)
        end)
        if scale then U.trace(ctx,label.." scale",function() o:SetRelativeScale3D(scale) end) end
    else
        -- Only opt-in animation frames use this path. No logging per frame.
        o:K2_SetRelativeLocationAndRotation(loc,rotation,false,{},true)
        if scale then o:SetRelativeScale3D(scale) end
    end
end
local function discard(ctx,group)
    if not group or not U.valid(ctx.pawn) then return end
    for i=#group,1,-1 do
        local part=group[i]
        if U.valid(ctx.pawn) and U.valid(part) then
            -- The character owns every component, even when its parent
            -- is the equipped weapon. Destroy the children first.
            U.safe("remove model part",U.trace,ctx,group.name.." "..i.." destroy",function()
                part:K2_DestroyComponent(ctx.pawn)
            end)
        end
        group[i]=nil
    end
end
local function add(ctx,group,path,parent)
    assert(U.valid(ctx.pawn) and U.valid(parent),"Missing component parent")
    local cls=assert(U.asset(path),"Missing "..path)
    local label=group.name.." "..(#group+1)
    local part=U.trace(ctx,label.." add "..path:match("[^.]+$"),function()
        return ctx.pawn:AddComponentByClass(cls,true,identity,false)
    end)
    assert(U.valid(part),"Could not create "..path)
    group[#group+1]=part
    if path~="/Script/Engine.SceneComponent" then
        U.trace(ctx,label.." collision off",function() part:SetCollisionEnabled(0) end)
        U.trace(ctx,label.." overlap off",function() part:SetGenerateOverlapEvents(false) end)
    end
    local attached=U.trace(ctx,label.." attach",function()
        return part:K2_AttachToComponent(parent,FName("None"),0,0,0,false)
    end)
    assert(attached~=false,"Cannot attach "..path)
    return part,label
end

-- The cache lasts only until one group is built. Material instances owned
-- by a destroyed wing, shield or weapon are never reused on a new model.
local function color(ctx,materials,o,i,rgb,label)
    local key=table.concat(rgb,"/")
    local mid=materials[key]
    if not U.valid(mid) then
        if materials.base==nil then
            materials.base=U.trace(ctx,label.." load material",function()
                return U.asset("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial",true,ctx)
            end)
        end
        local mat=materials.base
        if not U.valid(mat) then U.once("basicmat","BasicShapeMaterial unavailable");return end
        mid=U.trace(ctx,label.." create material",function()
            return o:CreateDynamicMaterialInstance(i,mat,FName("None"))
        end)
        if not U.valid(mid) then return end
        U.trace(ctx,label.." set tint",function()
            mid:SetVectorParameterValue(FName("Color"),{R=rgb[1],G=rgb[2],B=rgb[3],A=1})
        end)
        materials[key]=mid
    else
        U.trace(ctx,label.." apply material",function() o:SetMaterial(i,mid) end)
    end
end

local function sculpt(ctx,group,parent,kind,side)
    local A=require("seraph_art")
    local mesh=add(ctx,group,"/Script/ProceduralMeshComponent.ProceduralMeshComponent",parent)
    local sections=A[kind](side)
    local materials={}
    for i,part in ipairs(sections) do
        local label=group.name.." section "..i
        U.trace(ctx,label.." create geometry",function()
            mesh:CreateMeshSection(i-1,part.vertices,part.triangles,part.normals,{},{},{},false)
        end)
        U.safe("material",color,ctx,materials,mesh,i-1,part.color,label)
    end
    local count=U.trace(ctx,group.name.." section count",function()
        return mesh:GetNumSections()
    end)
    assert(count==#sections,"Incomplete geometry")
end

-- Compatibility rendering for bridges that cannot marshal an array of
-- FVector. These parts reference engine primitives already on this PC.
local function simple(ctx,group,parent,kind,side)
    local root=add(ctx,group,"/Script/Engine.SceneComponent",parent)
    local gold,white,blue={1,0.54,0.08},{0.96,0.92,0.79},{0.015,0.06,0.19}
    local assets,materials={},{}
    local function primitive(name,loc,ang,scale,rgb)
        if not assets[name] then
            assets[name]=U.trace(ctx,group.name.." load "..name,function()
                return U.asset("/Engine/BasicShapes/"..name.."."..name,true,ctx)
            end)
        end
        local asset=assets[name]
        assert(U.valid(asset),"Missing "..name.." mesh")
        local o,label=add(ctx,group,"/Script/Engine.StaticMeshComponent",root)
        local assigned=U.trace(ctx,label.." set "..name,function() return o:SetStaticMesh(asset) end)
        assert(assigned~=false,"Could not set "..name)
        pose(ctx,o,label,loc,ang,scale)
        U.safe("basic tint",color,ctx,materials,o,0,rgb,label)
    end
    local function box(x,y,z,w,d,h,c)
        primitive("Cube",vec(x,y,z),rot(0,0,0),vec(w/100,d/100,h/100),c)
    end
    if kind=="wing" then
        -- Eight overlapping elliptical feathers and a two-tone shoulder.
        for _,f in ipairs({{5,13,14,-54},{11,25,37,-49},{20,35,64,-39},
                {30,42,91,-26},{40,47,118,-7},{51,51,145,17},
                {62,54,166,48},{68,55,176,83}}) do
            local y,z=f[1],f[2]
            local dy,dz=f[3]-y,f[4]-z
            local l=math.sqrt(dy*dy+dz*dz)
            primitive("Sphere",vec(-0.15*(y+dy/2),side*(y+dy/2),z+dz/2),
                rot(0,0,side*math.deg(math.atan(dy,dz))),vec(0.09,0.30,l*0.011),white)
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
    local name=side and (side<0 and "left wing" or "right wing") or kind
    local group={name=name}
    -- simpleWings controls every model, including the shield and crucifix.
    -- Only an explicit false opts into the procedural array bridge.
    if cfg.simpleWings==false and not ctx.simple then
        local ok,res=pcall(sculpt,ctx,group,parent,kind,side)
        if ok then return group end
        discard(ctx,group)
        U.once("simple","Using simpler models. "..tostring(res))
        ctx.simple=true
        group={name=name}
    end
    local ok,err=pcall(simple,ctx,group,parent,kind,side)
    if ok then return group end
    discard(ctx,group)
    error(err)
end

function V.init(ctx)
    ctx.visual={wings={},spread=0,updateAt=0}
    ctx.simple=cfg.simpleWings~=false
end

local function wings(ctx,now,dt)
    local vis=ctx.visual
    local target=ctx.state.phase=="ground" and 0 or 1
    local flash=ctx.flash~=nil and now<ctx.flash
    local changed=vis.target~=target or vis.flash~=flash
    if not changed and now<(vis.checkWings or 0) then return end
    local animate=cfg.animateWings==true and not flash
    local k=target
    if animate then
        local step=math.max(0,now-(vis.wingTime or (now-dt)))
        k=vis.spread+math.min(step*8,1)*(target-vis.spread)
        if math.abs(k-target)<0.01 then k=target end
    end
    local moving=animate and (target==1 or k~=target)
    local height=cfg.wingHeight-(ctx.pawn.bIsCrouched and 13 or 0)
    changed=changed or vis.height~=height or vis.spread~=k
    local scaleChanged=vis.spread~=k or vis.flash~=flash
    vis.height,vis.flash,vis.target,vis.wingTime=height,flash,target,now
    vis.checkWings=now+(moving and 0.05 or 0.15)
    vis.spread=k
    local angle=(1-k)*40+(moving and k*math.sin(now*8)*10 or 0)
    local sc=0.65+k*0.35
    if flash then angle=5; sc=1 end
    for _,side in ipairs({-1,1}) do
        local g=vis.wings[side]
        local fresh=not g or not U.valid(g[1])
        if fresh then
            discard(ctx,g)
            g=make(ctx,ctx.pawn:K2_GetRootComponent(),"wing",side)
            vis.wings[side]=g
        end
        if fresh or changed or moving then
            local label=(fresh or not animate) and g.name or nil
            local scale=(fresh or scaleChanged) and vec(sc,sc,sc) or nil
            pose(ctx,g[1],label,vec(-cfg.wingBack,side*11,height),
                rot(0,side*(24-19*k),side*angle),scale)
        end
    end
    if not vis.reported then
        U.log((ctx.simple or cfg.simpleWings) and "Wings attached (simple)." or "Wings attached (procedural).")
        vis.reported=true
    end
end

local function unmask(ctx)
    local v=ctx.visual
    if v.wasVisible and U.valid(ctx.pawn) and U.valid(v.host) then
        U.safe("restore weapon",U.trace,ctx,"restore original weapon",function()
            v.host:SetVisibility(true,false)
        end)
    end
    v.wasVisible,v.host=nil,nil
    discard(ctx,v.cross)
    v.cross=nil
end

-- Align the handle with the mesh's longest dimension, preserving the
-- original grip origin and all of VEIN's melee animations and traces.
local function orientation(ctx,host)
    local axis,flip=cfg.weaponAxis,cfg.weaponFlip
    if axis=="auto" then
        axis="Z"
        if host:IsA("/Script/Engine.StaticMeshComponent") then
            local lo,hi={},{}
            U.trace(ctx,"cross read weapon bounds",function() host:GetLocalBounds(lo,hi) end)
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
    local angle=orientation(ctx,host)
    v.cross=make(ctx,host,"cross")
    pose(ctx,v.cross[1],v.cross.name,cfg.weaponOffset,angle)
    assert(U.valid(host),"Weapon no longer equipped")
    v.host=host
    v.wasVisible=host:IsVisible()
    if v.wasVisible then U.trace(ctx,"mask original weapon",function()
        host:SetVisibility(false,false)
    end) end
end
local function shield(ctx,now)
    local v=ctx.visual
    if now<ctx.state.shieldEnd then
        if now<(v.checkWard or 0) then return end
        v.checkWard=now+0.15
        if not v.ward or not U.valid(v.ward[1]) then
            discard(ctx,v.ward)
            v.ward=make(ctx,ctx.pawn:K2_GetRootComponent(),"shield")
            v.wardHeight=nil
        end
        local h=ctx.pawn.bIsCrouched and 9 or 23
        if v.wardHeight~=h then
            pose(ctx,v.ward[1],v.ward.name,vec(34,-31,h),rot(0,-14,0))
            v.wardHeight=h
        end
    elseif v.ward then
        discard(ctx,v.ward)
        v.ward,v.checkWard=nil,nil
    end
end

function V.update(ctx,now,dt,held)
    if not cfg.visuals or not ctx.visual or not U.valid(ctx.pawn) then return end
    local v=ctx.visual
    -- Avoid repeated creation attempts if an engine update changes an API.
    if not v.wingError then
        local ok,err=pcall(wings,ctx,now,dt)
        if not ok then
            v.wingError=true
            for _,group in pairs(v.wings) do discard(ctx,group) end
            v.wings={}
            U.log("Wings: "..tostring(err))
        end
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
        if not ok then
            v.guardError=true
            discard(ctx,v.ward)
            v.ward=nil
            U.log("Shield: "..tostring(err))
        end
    end
end

function V.destroy(ctx)
    local v=ctx.visual
    if not v then return end
    -- If the character expired, Unreal has taken over component teardown.
    -- Never pass a stale actor to K2_DestroyComponent, even as the caller.
    if not U.valid(ctx.pawn) then ctx.visual=nil;return end
    unmask(ctx)
    discard(ctx,v.ward)
    for _,g in pairs(v.wings) do discard(ctx,g) end
    ctx.visual=nil
end
return V
