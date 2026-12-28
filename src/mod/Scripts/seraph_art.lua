-- Votive regalia. Local centimetres, +X forward, +Y right, +Z up.
-- No assets, engine references or persistent state. One section per pigment.
local Art = {}
local ivory = {0.97, 0.91, 0.74}
local pearl = {0.73, 0.82, 0.92}
local gold = {1.00, 0.54, 0.105}
local brass = {0.51, 0.205, 0.037}
local blue = {0.018, 0.056, 0.16}
local ruby = {0.61, 0.014, 0.045}
local cos, sin, pi, sqrt = math.cos, math.sin, math.pi, math.sqrt
local function v(x,y,z) return {X=x,Y=y,Z=z} end
local function delta(a,b) return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
local function rgbSection(mesh,color)
    for _,s in ipairs(mesh) do if s.color==color then return s end end
    local s={color=color,vertices={},triangles={},normals={}}
    mesh[#mesh+1]=s
    return s
end

-- Flat facets, zero-based winding. Unreal uses (C-A) cross (B-A).
local function tri(s,a,b,c,inner)
    local u,w=delta(c,a),delta(b,a)
    local x,y,z=u.Y*w.Z-u.Z*w.Y,u.Z*w.X-u.X*w.Z,u.X*w.Y-u.Y*w.X
    local r=delta(a,inner)
    if x*r.X+y*r.Y+z*r.Z < 0 then
        b,c=c,b
        x,y,z=-x,-y,-z
    end
    local length=sqrt(x*x+y*y+z*z)
    if length<0.000001 then return end
    local n=v(x/length,y/length,z/length)
    local vs,ts,ns=s.vertices,s.triangles,s.normals
    local k=#vs
    vs[k+1],vs[k+2],vs[k+3]=a,b,c
    ns[k+1],ns[k+2],ns[k+3]=n,n,n
    ts[k+1],ts[k+2],ts[k+3]=k,k+1,k+2
end
local function quad(s,a,b,c,d,inner)
    tri(s,a,b,c,inner)
    tri(s,a,c,d,inner)
end

-- A bevelled plate. The polygon must be star-shaped about (y,z).
local function plate(mesh,color,x,y,z,d,points,bevel,relief,edge)
    local face=rgbSection(mesh,color)
    local rim=edge and rgbSection(mesh,edge) or face
    local h=d*0.5
    local back,front,top={},{},{}
    for i,p in ipairs(points) do
        local u,w=p[1],p[2]
        back[i]=v(x-h,y+u,z+w)
        front[i]=v(x+h*0.45,y+u,z+w)
        top[i]=v(x+h,y+u*(1-bevel),z+w*(1-bevel))
    end
    local center=v(x,y,z)
    local bottom,peak=v(x-h,y,z),v(x+h+(relief or 0),y,z)
    for i=1,#points do
        local j=i % #points+1
        tri(rim,bottom,back[i],back[j],center)
        quad(rim,back[i],back[j],front[j],front[i],center)
        quad(face,front[i],front[j],top[j],top[i],center)
        tri(face,peak,top[i],top[j],center)
    end
end
local function regular(ry,rz,count,angle)
    local points={}
    for i=1,count do
        local a=(angle or 0)+2*pi*i/count
        points[i]={ry*cos(a),rz*sin(a)}
    end
    return points
end
local function diamond(mesh,color,x,y,z,width,height,d)
    plate(mesh,color,x,y,z,d,regular(width,height,4),0.24,d*0.65)
end
local function bar(mesh,color,x,y0,z0,y1,z1,w0,w1,depth)
    local dy,dz=(y1-y0)*0.5,(z1-z0)*0.5
    local r=math.sqrt(dy*dy+dz*dz)*2
    local u,w=-dz/r,dy/r
    plate(mesh,color,x,(y0+y1)*0.5,(z0+z1)*0.5,depth,
        {{u*w0-dy,w*w0-dz},{u*w1+dy,w*w1+dz},
        {dy-u*w1,dz-w*w1},{-dy-u*w0,-dz-w*w0}},0.09)
end
local function ring(mesh,color,x,y,z,r,w,d,count)
    local s=rgbSection(mesh,color)
    local function segment(a)
        local function p(f,t) return v(x+t,y+cos(a)*f,z+sin(a)*f) end
        return {p(r-w/2,-d/2),p(r+w/2,-d/2),p(r+w/2,d/4),p(r,d/2),p(r-w/2,d/4)}
    end
    local a=segment(0)
    for i=1,count do
        local angle=2*pi*i/count
        local b=segment(angle)
        local center=v(x,y+r*cos(angle-pi/count),z+r*sin(angle-pi/count))
        for j=1,5 do local k=j%5+1; quad(s,a[j],a[k],b[k],b[j],center) end
        a=b
    end
end

-- Closed blade with a curved keel and an asymmetric taper.
local function plume(mesh,color,y0,z0,y1,z1,width,arch,xoffset,thickness)
    local s=rgbSection(mesh,color)
    local dy,dz=y1-y0,z1-z0
    local l=sqrt(dy*dy+dz*dz)
    local uy,uz=-dz/l,dy/l
    local function sample(t,half,depth)
        local bend=4*t*(1-t)*arch
        local y,z=y0+t*dy+uy*bend,z0+t*dz+uz*bend
        local x=xoffset-0.13*y-0.00059*y*y
        local a,b=half*width,depth*thickness
        return {v(x+b,y,z),v(x,y+a*uy,z+a*uz),v(x-b,y,z),v(x,y-a*uy,z-a*uz)},v(x,y,z)
    end
    local a,m=sample(0,0,0)
    for _,spec in ipairs({{0.19,0.89,0.87},{0.48,1,1},{0.78,0.65,0.7},{1,0,0}}) do
        local b,n=sample(spec[1],spec[2],spec[3])
        local mid=v((m.X+n.X)/2,(m.Y+n.Y)/2,(m.Z+n.Z)/2)
        for j=1,4 do local k=j%4+1; quad(s,a[j],a[k],b[k],b[j],mid) end
        a,m=b,n
    end
end

-- Mirror after construction so both wings show their best side to the rear.
-- Suggested anchor (-21,side*11,40). Fold with +side*40 roll and +side*24 yaw.
function Art.wing(side)
    assert(side==1 or side==-1,"wing side must be 1 or -1")
    local m={}
    -- Inner secondaries sweep down, outer primaries sweep up.
    local row={
        {2,8, 14,-56, 8,2}, {7,18, 25,-53, 9,3}, {13,26, 38,-49, 10,5},
        {18,32, 53,-44, 10,5}, {25,37, 68,-38, 11,6}, {32,42, 85,-30, 12,6},
        {40,45, 102,-20, 12,6}, {48,48, 118,-8, 12,6}, {56,50, 134,6, 12,6},
        {64,52, 149,22, 12,5}, {72,54, 162,39, 12,3}, {76,55, 173,58, 11,1},
        {73,55, 179,77, 10,-3}, {61,54, 176,93, 9,-7}
    }
    for i,p in ipairs(row) do
        plume(m,i%3==1 and pearl or ivory,p[1],p[2],p[3],p[4],p[5],p[6],0,2.8)
    end
    -- Separate overlapping coverts on both sides of the pinion.
    for _,face in ipairs({-1,1}) do
        for i,p in ipairs(row) do
            local y,z=p[1]*0.82,p[2]*0.98
            local ty,tz=p[1]*0.39+p[3]*0.61,p[2]*0.39+p[4]*0.61
            plume(m,i%3==0 and ivory or pearl,y,z,ty,tz,p[5]*0.84,p[6]*0.65,face*2.7,2.5)
        end
        for i=1,13 do
            local p=row[i]
            local y,z=p[1]*0.66,p[2]*0.84
            local ty,tz=p[1]*0.64+p[3]*0.36,p[2]*0.64+p[4]*0.36
            plume(m,ivory,y,z,ty,tz,7.6,p[6]*0.24,face*5.0,2.1)
        end
        plume(m,ivory,0,-3,63,57,13,8,face*4.3,4)
        plume(m,ivory,19,29,126,66,12,7,face*4.4,4)
        plume(m,gold,3,6,63,58,4.2,9,face*8.1,1.9)
        plume(m,gold,29,40,129,68,3.6,6,face*8.2,1.7)
        plume(m,gold,9,9,27,-25,2.5,2,face*6.8,1.3)
        plume(m,gold,14,19,40,-19,2.6,4,face*6.8,1.3)
        plume(m,gold,20,27,52,-10,2.4,5,face*6.8,1.3)
    end
    -- A blue and garnet clasp, readable from both sides.
    plate(m,gold,-2,12,15,20,regular(10,14,6,pi/2),0.12,0,brass)
    for _,face in ipairs({-1,1}) do
        plate(m,blue,-2+face*10,12,15,1.7,regular(8.5,12,6,pi/2),0.1)
        diamond(m,gold,-2+face*11.2,12,15,6.6,10,1.2)
        diamond(m,ruby,-2+face*12.3,12,15,3.3,5.7,2.1)
    end
    if side==-1 then
        for _,s in ipairs(m) do
            for i,p in ipairs(s.vertices) do
                local n=s.normals[i]
                s.vertices[i]=v(p.X,-p.Y,p.Z)
                s.normals[i]=v(n.X,-n.Y,n.Z)
            end
            for i=1,#s.triangles,3 do
                s.triangles[i+1],s.triangles[i+2]=s.triangles[i+2],s.triangles[i+1]
            end
        end
    end
    return m
end

-- The nearer arm holds the shield by the rear brace at X=0.
function Art.shield()
    local m={}
    local points={{0,36},{13,30},{25,28},{29,24},{28,1},{25,-11},
      {20,-20},{12,-29},{0,-39},{-12,-29},{-20,-20},{-25,-11},{-28,1},
      {-29,24},{-25,28},{-13,30}}
    local function layer(color,x,d,k)
        local pts={}
        for i,p in ipairs(points) do pts[i]={p[1]*k,p[2]*k} end
        plate(m,color,x,0,0,d,pts,0.035,0,brass)
    end
    layer(gold,10,4,1)
    layer(blue,12,1.6,0.92)
    layer(gold,12.8,0.75,0.82)
    layer(blue,13.2,0.6,0.796)
    for _,side in ipairs({-1,1}) do
        bar(m,brass,4,0,side*8,0,side*12,4,5,10)
        for _,p in ipairs({{21.5,21},{19,-4},{12,-18}}) do
            diamond(m,gold,14.3,side*p[1],p[2],1.4,1.8,1.0)
        end
    end
    bar(m,blue,0,0,-10,0,10,3.5,3.5,3.8)
    ring(m,gold,14,0,5,12,1.2,1.5,24)
    for i=1,4 do
        local a=(i-0.5)*pi/2
        bar(m,brass,14,5*cos(a),5+5*sin(a),17*cos(a),5+17*sin(a),3.4,0.1,0.8)
    end
    local cross={{0,27},{5,20},{3,16},{3,9},{13,9},{16,11},{21,5},
      {16,-1},{13,1},{3,1},{3,-13},{5,-17},{0,-28},{-5,-17},{-3,-13},
      {-3,1},{-13,1},{-16,-1},{-21,5},{-16,11},{-13,9},{-3,9},{-3,16},{-5,20}}
    for i,p in ipairs(cross) do cross[i]={p[1],p[2]-5} end
    plate(m,gold,15,0,5,2.1,cross,0.10,0,brass)
    for i,p in ipairs(cross) do cross[i]={p[1]*0.81,p[2]*0.88} end
    plate(m,ivory,16.2,0,5,0.7,cross,0.05,0.3)
    diamond(m,gold,17.4,0,5,7.4,8.5,1.9)
    diamond(m,ruby,19,0,5,4.8,5.8,2.4)
    return m
end

-- Processional cross. The grip runs along Z through the origin.
function Art.cross()
    local m={}
    bar(m,blue,0,0,-11,0,13,4.2,4.2,4.5)
    for i=-5,6 do
        bar(m,(i==-5 or i==6) and gold or brass,0,0,2*i-0.22,0,2*i+0.22,4.6,4.6,4.9)
    end
    diamond(m,gold,0,0,-11,4.6,5.6,6)
    local shape={{0,21},{5,16},{3,12},{3,3.2},{13,3.2},{16,5.2},{22,0},
      {16,-5.2},{13,-3.2},{3,-3.2},{3,-24},{4.8,-27},{2,-32},
      {-2,-32},{-4.8,-27},{-3,-24},{-3,-3.2},{-13,-3.2},{-16,-5.2},
      {-22,0},{-16,5.2},{-13,3.2},{-3,3.2},{-3,12},{-5,16}}
    plate(m,gold,0,0,43,5,shape,0.04,0,brass)
    ring(m,gold,0,0,43,11.8,2.1,3,24)
    for i,p in ipairs(shape) do
        local u,w=p[1],p[2]
        shape[i]={u*(math.abs(u)>8 and 0.88 or 0.72),w*(math.abs(w)>8 and 0.89 or 0.72)}
    end
    for _,side in ipairs({-1,1}) do
        plate(m,blue,side*2.5,0,43,0.65,shape,0.06)
        diamond(m,ruby,side*3,0,-11,2.1,3,1.6)
        for _,p in ipairs({{-16,43},{16,43},{0,58.5},{0,16.8}}) do
            diamond(m,ruby,side*3,p[1],p[2],1.4,1.4,1.3)
        end
    end
    -- Custodian's relief, raised over blue enamel.
    ring(m,gold,3.1,0,45,3.6,0.55,0.8,14)
    plate(m,ivory,4.0,-0.35,44.7,2.1,regular(1.6,2.1,8),0.21,0.65)
    for _,side in ipairs({-1,1}) do
        bar(m,ivory,3.55,0,41.1,side*6,41.6,2.1,1.35,1.3)
        bar(m,ivory,3.55,side*5.9,41.6,side*12.7,43.7,1.4,0.9,1.3)
        bar(m,ivory,3.55,side*1.0,33,side*0.6,27.6,1.45,1.0,1.4)
        bar(m,ivory,3.55,side*0.6,27.6,-0.45,21.8,1.05,0.85,1.25)
    end
    bar(m,ivory,3.8,0,42,0,33,4.4,2.8,1.8)
    bar(m,gold,4.1,0,35,0,32,3.7,5.2,2.1)
    diamond(m,gold,-3.6,0,43,6.3,8.4,2.4)
    diamond(m,ruby,-5.2,0,43,3.5,5.7,1.8)
    return m
end
return Art
