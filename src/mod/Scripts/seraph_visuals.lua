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
    local assets,materials,bounds={},{},{}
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
        -- Centre the taper and grip meshes even if the cooked pivot lies
        -- at the foot. Read unscaled bounds just once per shape per build.
        if name=="Cone" or name=="Cylinder" then
            local b=bounds[name]
            if not b then
                local lo,hi={},{}
                if o.GetLocalBounds then
                    U.safe("blade primitive bounds",function() o:GetLocalBounds(lo,hi) end)
                end
                if lo.X and lo.Y and lo.Z and hi.X and hi.Y and hi.Z
                    and hi.Z>lo.Z and hi.X>lo.X and hi.Y>lo.Y then
                    b={x=100/(hi.X-lo.X),y=100/(hi.Y-lo.Y),z=100/(hi.Z-lo.Z),base=(hi.Z+lo.Z)/2}
                else b={x=1,y=1,z=1,base=0} end
                bounds[name]=b
            end
            scale=vec(scale.X*b.x,scale.Y*b.y,scale.Z*b.z)
            local a,t=math.rad(ang.Roll),b.base*scale.Z
            loc=vec(loc.X,loc.Y-t*math.sin(a),loc.Z-t*math.cos(a))
        end
        pose(ctx,o,label,loc,ang,scale)
        U.safe("basic tint",color,ctx,materials,o,0,rgb,label)
        return o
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
    elseif kind=="phaser" then
        -- A raked palm grip, split ceramic shell and gold emitter collar.
        -- The grip stays at the item's origin. The beam axis is local +X.
        local graphite,ceramic,plasma={.04,.055,.085},{.5,.56,.66},{.05,.84,1}
        primitive("Cube",zero,rot(-15,0,0),vec(.043,.033,.135),graphite)
        primitive("Sphere",vec(5,0,5),rot(0,0,0),vec(.22,.068,.064),graphite)
        primitive("Sphere",vec(4,0,6.4),rot(0,0,0),vec(.21,.071,.049),ceramic)
        box(5,0,5.4,15,7.15,.45,blue)
        box(3.5,0,8.65,6,2,.55,graphite)
        box(4.5,0,8.97,3.5,1.2,.2,plasma)
        box(14,0,5.6,3.5,5,3.6,graphite)
        box(15.5,0,5.6,1.2,5.3,3.9,gold)
        group.idleScale,group.pulseScale=vec(.018,.045,.025),vec(.22,.115,.10)
        group.accent=primitive("Sphere",vec(16.3,0,5.6),rot(0,0,0),group.idleScale,plasma)
        -- Keep one tapered tracer inside the emitter when idle. It shares
        -- the plasma material and has collision and overlap events disabled.
        group.tracer=primitive("Sphere",vec(16.3,0,5.6),rot(0,0,0),vec(.001,.001,.001),plasma)
        U.trace(ctx,"phaser park tracer",function() group.tracer:SetVisibility(false,false) end)
    elseif kind=="batleth" then
        -- Blade coordinates are in cm. The back follows the native shaft
        -- (+Z), so the hand closes around the middle of three open grips.
        local silver,bright,steel={.50,.595,.70},{.78,.86,.95},{.38,.46,.56}
        local wrap,brass,ruby={.215,.023,.044},{.91,.49,.18},{.92,.018,.077}
        local function bar(u,v,span,w,d,a,c)
            return primitive("Cylinder",vec(0,v,u),rot(0,0,a),vec(d/100,w/100,span/100),c)
        end
        local function leaf(u,v,span,w,d,a,c)
            return primitive("Sphere",vec(0,v,u),rot(0,0,a),vec(d/100,w/100,span/100),c)
        end
        local function point(side,u,v,tip,rise,w,d,c)
            local x,y=side*(tip-u),rise-v
            primitive("Cone",vec(0,v+y/2,side*u+x/2),rot(0,0,math.deg(math.atan(y,x))),
                vec(d/100,w/100,math.sqrt(x*x+y*y)/100),c)
        end
        local function grip(u,v,span,a)
            bar(u,v,span,3.55,3.05,a,wrap)
            local t=math.rad(a)
            for _,k in ipairs({-1,1}) do
                local n=k*(span/2-.48)
                bar(u+n*math.cos(t),v+n*math.sin(t),1,3.83,3.32,a,brass)
            end
        end
        grip(0,0,19,0)
        bar(0,12.2,24,6.8,1.68,0,silver)
        bar(0,15.26,24,.96,.81,0,bright)
        for _,s in ipairs({-1,1}) do
            grip(s*22.2,2.16,18.6,s*11)
            -- Four webs leave three actual openings, including the centre.
            bar(s*11.42,5.32,10.28,4.25,1.36,s*87,steel)
            leaf(s*11.42,5.15,1.38,1.38,2.45,0,brass)
            leaf(s*11.3,.14,6.2,3.6,2.62,s*6,silver)
            bar(s*19.3,13.18,16.1,6.77,1.68,s*7.2,silver)
            bar(s*18.9,16.13,14.8,.96,.81,s*7.2,bright)
            leaf(s*32.09,9.51,15.17,6.48,1.56,s*67,steel)
            leaf(s*38.35,11.22,22.8,7.44,1.80,s*31,silver)
            -- Long, swept horns surround a shorter pair of inner teeth.
            leaf(s*45.37,16.68,17.87,5.94,1.59,s*49.3,silver)
            point(s,46.56,18.20,55.5,37.15,5.80,1.28,silver)
            leaf(s*27.62,14.28,11.38,6.58,1.63,s*26,silver)
            point(s,28.67,15.09,32.12,31.35,6.51,1.42,silver)
        end
        -- A small heart on both faces. Only its gold setting moves on Q.
        group.idleScale,group.pulseScale=vec(.0188,.044,.044),vec(.0188,.053,.053)
        group.accent=primitive("Cube",vec(0,12.1,0),rot(0,0,45),group.idleScale,brass)
        primitive("Cube",vec(0,11.8,0),rot(0,0,45),vec(.023,.024,.024),ruby)
        for _,s in ipairs({-1,1}) do
            leaf(s*.815,12.61,2.34,2.34,3.62,0,ruby)
        end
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
    -- Only the original relics have optional procedural geometry.
    if kind~="phaser" and kind~="batleth" and cfg.simpleWings==false and not ctx.simple then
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
    ctx.visual={wings={},spread=0,updateAt=0,weaponErrors={}}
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
    discard(ctx,v.weapon)
    v.weapon,v.kind=nil,nil
end

-- Align the handle with the mesh's longest dimension, preserving the
-- original grip origin and all of VEIN's melee animations and traces.
local function orientation(ctx,host,kind)
    -- A tall pistol grip can be longer than the barrel, so only compare
    -- the two horizontal axes. The fallback assumes UE's forward axis.
    if kind=="phaser" then
        local yaw,aligned=0,false
        if host:IsA("/Script/Engine.StaticMeshComponent") then
            local lo,hi={},{}
            U.trace(ctx,"phaser read weapon bounds",function() host:GetLocalBounds(lo,hi) end)
            if lo.X and hi.X and lo.Y and hi.Y then
                local xLength,yLength=hi.X-lo.X,hi.Y-lo.Y
                local y=yLength>xLength
                local axis=y and "Y" or "X"
                yaw=y and 90 or 0
                if math.abs(lo[axis])>math.abs(hi[axis]) then yaw=yaw-180 end
                local span=math.max(xLength,yLength)
                aligned=span>1.2*math.min(xLength,yLength) and span>0
                    and math.abs(hi[axis]+lo[axis])>0.2*span
            end
        end
        return rot(0,yaw,0),aligned
    end
    local axis,flip=cfg.weaponAxis,cfg.weaponFlip
    if axis=="auto" then
        axis="Z"
        if host:IsA("/Script/Engine.StaticMeshComponent") then
            local lo,hi={},{}
            U.trace(ctx,kind.." read weapon bounds",function() host:GetLocalBounds(lo,hi) end)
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

local function weapon(ctx,held,kind)
    local v=ctx.visual
    local host=U.valid(held) and held:GetMesh() or nil
    if v.kind==kind and U.same(v.host,host) and v.weapon and U.valid(v.weapon[1]) then return end
    unmask(ctx)
    if not U.valid(host) or v.weaponErrors[kind] then return end
    if kind~="cross" and kind~="phaser" and kind~="batleth" then return end
    local angle,aligned=orientation(ctx,host,kind)
    v.weapon=make(ctx,host,kind)
    v.weapon.aligned=aligned
    pose(ctx,v.weapon[1],v.weapon.name,cfg.weaponOffset,angle)
    assert(U.valid(host),"Weapon no longer equipped")
    v.host,v.kind=host,kind
    v.wasVisible=host:IsVisible()
    if v.wasVisible then U.trace(ctx,"mask original weapon",function()
        host:SetVisibility(false,false)
    end) end
end
-- Capture the endpoints once for each shot. The tracer stays attached to
-- the held model, so swaps and teardown follow the usual ownership path.
local function finite(value)
    return type(value)=="number" and math.abs(value)<1e10
end
local function point(p)
    if p and finite(p.X) and finite(p.Y) and finite(p.Z) then return vec(p.X,p.Y,p.Z) end
end
local function sightEnd(ctx,metres)
    local eye,view={},{}
    ctx.pawn:GetActorEyesViewPoint(eye,view)
    if not point(eye) then return end
    local ok,aim=pcall(function()
        if U.valid(ctx.pc) then return ctx.pc:GetControlRotation() end
        return ctx.pawn:GetBaseAimRotation()
    end)
    if not ok or not aim or not finite(aim.Pitch) or not finite(aim.Yaw) then aim=view end
    if not finite(aim.Pitch) or not finite(aim.Yaw) then return end
    local pitch,yaw=math.rad(aim.Pitch),math.rad(aim.Yaw)
    local d=metres*100
    local xy=d*math.cos(pitch)
    return vec(eye.X+xy*math.cos(yaw),eye.Y+xy*math.sin(yaw),eye.Z+d*math.sin(pitch))
end
local function placeBeam(ctx,g,metres)
    if not U.valid(g.accent) then return end
    local src=point(g.accent:K2_GetComponentLocation())
    if not src then return end
    local dst=point(ctx.beamEnd) or sightEnd(ctx,metres)
    if not dst then return end
    local x,y,z=dst.X-src.X,dst.Y-src.Y,dst.Z-src.Z
    local flat=math.sqrt(x*x+y*y)
    local cm=math.sqrt(flat*flat+z*z)
    -- Account for the offset between the firing hand, eyes and actor
    -- centre. Reject stale locations from a previous pawn or world.
    if cm<1 or math.abs(cm-metres*100)>250 then return end
    local middle=vec(src.X+x*.5,src.Y+y*.5,src.Z+z*.5)
    local pitch=math.deg(math.atan(z,flat))
    local yaw=math.deg(math.atan(y,x))
    if g.tracer:K2_SetWorldLocationAndRotation(middle,rot(pitch,yaw,0),false,{},true)==false then return end
    if g.tracer:SetWorldScale3D(vec(cm*.01,.065,.065))==false then return end
    return true
end
local function tracer(ctx,g,active)
    if not active then
        g.tracer:SetVisibility(false,false)
        return
    end
    local range=tonumber(cfg.phaserRange)
    if not finite(range) or range<=0 then range=35 end
    local metres=tonumber(ctx.beamMetres)
    if not finite(metres) or metres<=0 then metres=range end
    metres=math.max(.01,math.min(metres,range))
    local ok,placed=pcall(placeBeam,ctx,g,metres)
    if not ok or not placed then
        -- Older bridges can lack the world transform methods. Keep the
        -- full visible distance along the muzzle's local forward axis.
        pose(ctx,g.tracer,nil,vec(16.3+metres*50,0,5.6),rot(0,0,0),vec(metres,.065,.065))
    end
    g.tracer:SetVisibility(true,false)
end
-- Reuse both meshes. No spawning, timers or per-frame material calls.
local function pulse(ctx,now)
    local v=ctx.visual
    local g=v.weapon
    if not g or not g.accent then return end
    local deadline=v.kind=="phaser" and ctx.phaserFlash or nil
    if v.kind=="batleth" then deadline=ctx.bladeFlash end
    local active=now<(deadline or 0)
    if (g.active==true)==active and (not active or g.deadline==deadline) then return end
    g.active,g.deadline=active,deadline
    if U.valid(g.accent) and U.valid(v.host) then
        U.safe("weapon pulse",U.trace,ctx,v.kind.." pulse",function()
            g.accent:SetRelativeScale3D(active and g.pulseScale or g.idleScale)
        end)
    end
    if U.valid(g.tracer) and (not active or U.valid(v.host)) then
        U.safe("phaser tracer",U.trace,ctx,active and "phaser tracer on" or "phaser tracer off",
            tracer,ctx,g,active)
    end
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

function V.update(ctx,now,dt,held,kind)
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
    local changedDuringShot=v.kind~=kind and (v.kind=="phaser" or kind=="phaser")
        and now<(ctx.phaserFlash or 0)
    if now>=v.updateAt or changedDuringShot then
        v.updateAt=now+0.14
        kind=kind or "cross"
        if v.weaponErrors[kind] then
            if v.weapon then unmask(ctx) end
        else
            local ok,err=pcall(weapon,ctx,held,kind)
            if not ok then v.weaponErrors[kind]=true;unmask(ctx);U.log("Weapon: "..tostring(err)) end
        end
    end
    pulse(ctx,now)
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
