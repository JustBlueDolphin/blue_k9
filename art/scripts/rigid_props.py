"""Reference-matched solid props for Blender, with reusable icon-mapped UVs. Made with AI."""
from math import cos, sin, pi, hypot
import random
import bpy
from mathutils import Vector, geometry
from rigid_layout import (CAN_BODY, CAN_BOTTOM, CAN_PROFILE, CAN_TOP, CAN_TOP_CENTER,
                          CAN_TOP_RADII, CAN_WELL, CAN_Z0, CAN_Z1, HEIGHT, LENGTH,
                          MONEY_REGIONS, STRAP_LEFT, STRAP_RIGHT, VENT_CENTRES,
                          WIDTH, strap_section, uv)

class Surface:
    def __init__(self):
        self.verts, self.faces, self.uvs = [], [], []

    def vertex(self, x,y,z):
        self.verts.append((x*.001,y*.001,z*.001))
        return len(self.verts)-1

    def face(self, ids, tex):
        self.faces.append(tuple(ids))
        self.uvs.append(tuple(tex))

    def obj(self,parts,mat,name,finish,*,smooth=False,detail=False):
        me=bpy.data.meshes.new(name)
        me.from_pydata(self.verts,[],self.faces)
        me.update()
        layer=me.uv_layers.new(name='UVMap')
        for face, tex in zip(me.polygons,self.uvs):
            face.use_smooth=smooth
            for loop,p in zip(face.loop_indices,tex):
                layer.data[loop].uv=p
        obj=bpy.data.objects.new(name,me)
        bpy.context.collection.objects.link(obj)
        me.materials.append(mat)
        obj['finish'],obj['detail']=finish,detail
        parts.append(obj)
        return obj

def rect_loop(x0,x1,y0,y1,r,steps=3):
    result=[]
    for x,y,start in [(x1-r,y0+r,-90),(x1-r,y1-r,0),(x0+r,y1-r,90),(x0+r,y0+r,180)]:
        for i in range(steps+1):
            a=(start+90*i/steps)*pi/180
            result.append((x+r*cos(a),y+r*sin(a)))
    return result

def money_leaf(parts,mat):
    surf=Surface(); rng=random.Random(331)
    paper=MONEY_REGIONS['note']
    n=24
    for layer in range(n):
        dx,dy=rng.uniform(-.43,.43),rng.uniform(-.34,.34)
        lx=LENGTH/2+rng.uniform(-.25,.4); wy=WIDTH/2+rng.uniform(-.24,.35)
        skew=rng.uniform(-.0025,.0025)
        vertices=[]; sections=[]
        for level,extend in [(0,-.12),(.10,.12),(.90,.13),(1,-.18)]:
            t=(layer+level)/n
            points=rect_loop(-lx-extend,lx+extend,-wy-extend,wy+extend,.8,2)
            row=[]
            for x,y in points:
                x,y=x+dx-skew*y,y+dy+skew*x
                # Slight unevenness at the loose edges, with the centre
                # compressed by the webbing. All surfaces stay volumetric.
                w=min(1,abs(x)/(LENGTH*.48))
                z=.70+t*(HEIGHT-.7)+w*.34*sin(x*.031+y*.054)*sin(t*pi)
                row.append((x,y,z))
            sections.append(row)
            vertices.append([surf.vertex(*p) for p in row])
        count=len(vertices[0])
        for s in range(len(sections)-1):
            for i in range(count):
                j=(i+1)%count
                a,b=sections[s][i],sections[s][j]
                long=abs(b[0]-a[0])>abs(b[1]-a[1])
                reg=MONEY_REGIONS['edge_long' if long else 'edge_short']
                corners=[(s,i),(s,j),(s+1,j),(s+1,i)]
                tex=[]
                for row,k in corners:
                    x,y,z=sections[row][k]
                    u=x/LENGTH+.5 if long else y/WIDTH+.5
                    tex.append(uv(reg,max(0.,min(1.,u)),max(0.,min(1.,1-z/HEIGHT))))
                surf.face([vertices[row][k] for row,k in corners],tex)
        for row,order in [(3,list(range(count))),(0,list(reversed(range(count))))]:
            tex=[uv(paper,max(0,min(1,sections[row][i][0]/LENGTH+.5)),
                          max(0,min(1,sections[row][i][1]/WIDTH+.5))) for i in order]
            surf.face([vertices[row][i] for i in order],tex)
    surf.obj(parts,mat,'Stack of loose paper edges','paper')

def money_strap(parts,mat):
    reg=MONEY_REGIONS['strap']; sec=strap_section()
    length=[0.]
    for prev,cur in zip(sec,sec[1:]):
        length.append(length[-1]+hypot(cur[0]-prev[0],cur[1]-prev[1]))
    surf=Surface(); rows=[]; tex=[]
    # A tightly bound webbing loop with a narrow bound edge all around.
    for section,(y,z) in enumerate(sec):
        ty=(y/(WIDTH/2+2.7))
        tz=(z-(HEIGHT+2.5)/2)/((HEIGHT+2.5)/2)
        q=[]
        rt=[]
        for fx,depth in [(0,1.2),(.012,.55),(.026,0),(.052,-.16),(.948,-.16),(.974,0),(.988,.55),(1,1.2)]:
            x=STRAP_LEFT+fx*(STRAP_RIGHT-STRAP_LEFT)
            q.append(surf.vertex(x,y-ty*depth,z-tz*depth))
            rt.append(uv(reg,length[section]/length[-1],fx))
        rows.append(q); tex.append(rt)
    for i in range(len(rows)-1):
        for k in range(len(rows[i])-1):
            # Width (+X) crossed with travel (-Y on the top) points inward.
            corners=[(i,k),(i+1,k),(i+1,k+1),(i,k+1)]
            surf.face([rows[a][b] for a,b in corners],[tex[a][b] for a,b in corners])
        for k,side in [(0,-1),(-1,1)]:
            lo,hi=sec[i],sec[i+1]
            inn=[]
            for y,z in [lo,hi]:
                inn.append(surf.vertex(STRAP_LEFT if side<0 else STRAP_RIGHT,
                                       y*.952,(HEIGHT/2)+(z-HEIGHT/2)*.94))
            ids=[rows[i][k],rows[i+1][k],inn[1],inn[0]]
            if side<0: ids.reverse()
            surf.face(ids,[uv(reg,.66,t) for t in [0,.02,.03,0]])
    surf.obj(parts,mat,'Gold edge-stitched webbing','fabric',smooth=False)

def circle(cx,cy,r,n=20):
    return [(cx+r*cos(2*pi*i/n),cy+r*sin(2*pi*i/n)) for i in range(n)]

def solid_plate(parts,mat,name,outer,holes,z,thick,map_xy,side_uv,finish):
    """Triangulate only the material between the outer edge and real apertures."""
    rings=[outer]+holes; pts=[]; edges=[]
    for ring in rings:
        start=len(pts); pts.extend(ring)
        edges += [(start+i,start+(i+1)%len(ring)) for i in range(len(ring))]
    result=geometry.delaunay_2d_cdt([Vector(p) for p in pts],edges,[],0,1e-6)
    verts,_,triangles=result[:3]
    surf=Surface()
    vtop=[surf.vertex(v.x,v.y,z) for v in verts]
    vbottom=[surf.vertex(v.x,v.y,z-thick) for v in verts]
    def inside(p,poly):
        hit=False; j=len(poly)-1
        for k in range(len(poly)):
            a,b=poly[k],poly[j]
            if (a[1]>p.y)!=(b[1]>p.y) and p.x<((b[0]-a[0])*(p.y-a[1])/(b[1]-a[1])+a[0]):
                hit=not hit
            j=k
        return hit
    for tri in triangles:
        center=sum((verts[i] for i in tri),Vector((0.,0.)))/len(tri)
        if not inside(center,outer) or any(inside(center,h) for h in holes):
            continue
        surf.face([vtop[i] for i in tri],[map_xy(verts[i].x,verts[i].y) for i in tri])
        surf.face([vbottom[i] for i in reversed(tri)],[side_uv for _ in tri])
    for n,ring in enumerate(rings):
        for i,p in enumerate(ring):
            q=ring[(i+1)%len(ring)]
            verts3=[(*p,z-thick),(*q,z-thick),(*q,z),(*p,z)]
            if n: verts3.reverse()
            surf.face([surf.vertex(*v) for v in verts3],[side_uv]*4)
    return surf.obj(parts,mat,name,finish)

def clip_and_ring(parts,mat):
    # The folded tab has a punched lanyard slot and an eye at the other end.
    plate=MONEY_REGIONS['plate']; metal=MONEY_REGIONS['metal']
    def tone(reg):
        return lambda x,y:uv(reg,.5+.36*sin(x*.12),.5+.36*sin(y*.16))
    top=solid_plate(parts,mat,'Rounded snap tab',rect_loop(-9,9,23,50.5,2.2,5),
                [rect_loop(-6.1,6.1,25.0,28.1,1.5,5)],51.4,2.4,tone(plate),uv(plate,.38,.42),'metal')
    # The folded underside turns around the back binding.
    solid_plate(parts,mat,'Tab folded flange',rect_loop(-8.9,8.9,45.8,50.5,1.1),
                [],49.1,4.8,tone(plate),uv(plate,.38,.42),'metal')
    eye=solid_plate(parts,mat,'Round eye in tab',rect_loop(-9,9,46.7,61.5,6.6,6),
                [circle(0,54.7,4.3)],48.5,2.1,tone(plate),uv(plate,.38,.42),'metal')
    for ob in (top,eye):
        # Profile the edge without collapsing the punched openings.
        mod=ob.modifiers.new('Stamped edge','BEVEL');mod.width=.00038;mod.segments=2
        bpy.context.view_layer.objects.active=ob
        bpy.ops.object.modifier_apply(modifier=mod.name)
    surf=Surface(); rows=[]
    # Flat oval split spring ring. Both ends pass through the smaller eye.
    for i in range(85):
        t=i/84*2*pi*1.13+.04
        center=Vector((-14.0+15.3*cos(t),54.+6.7*sin(t),46.2+2.35*cos(t)+.6*i/84+1.9*sin(t)))
        tangent=Vector((-15.3*sin(t),6.7*cos(t),-2.35*sin(t)+1.9*cos(t))).normalized()
        n=tangent.cross(Vector((0,0,1))).normalized()
        b=tangent.cross(n).normalized()
        row=[]
        for j in range(8):
            a=2*pi*j/8
            p=center+1.04*(cos(a)*n+sin(a)*b)
            row.append(surf.vertex(*p))
        rows.append(row)
    for i in range(len(rows)-1):
        for j in range(8):
            k=(j+1)%8
            surf.face([rows[i][j],rows[i][k],rows[i+1][k],rows[i+1][j]],
                      [uv(metal,.15+.7*(v/84),.08+.84*(t/8)) for v,t in [(i,j),(i,j+1),(i+1,j+1),(i+1,j)]])
    surf.obj(parts,mat,'Split steel key ring','metal',smooth=True)

def build_money(parts,mat):
    money_leaf(parts,mat)
    money_strap(parts,mat)
    clip_and_ring(parts,mat)

def ring_point(surf,angle,r,z):
    return surf.vertex(r*sin(angle),-r*cos(angle),z)

def shell_uv(a,z):
    return uv(CAN_BODY,a,1-(z-CAN_Z0)/(CAN_Z1-CAN_Z0))

def build_explosives(parts,mat):
    surf=Surface(); band=Surface(); band_verts={}; segs=80; rows=[]
    for h,r,_,_ in CAN_PROFILE:
        rows.append([ring_point(surf,2*pi*(i/segs-.5),r,h) for i in range(segs)])
    for row in range(len(rows)-1):
        low,high=CAN_PROFILE[row][0],CAN_PROFILE[row+1][0]
        for i in range(segs):
            j=(i+1)%segs; a=i/segs; b=(i+1)/segs
            ids=[rows[row][i],rows[row][j],rows[row+1][j],rows[row+1][i]]
            coords=[shell_uv(a,low),shell_uv(b,low),shell_uv(b,high),shell_uv(a,high)]
            midfront=.5*(CAN_PROFILE[row][2]+CAN_PROFILE[row+1][2])
            if 139.5<midfront<173.5:
                for v in ids:
                    if v not in band_verts:
                        band_verts[v]=len(band.verts)
                        band.verts.append(surf.verts[v])
                band.face([band_verts[v] for v in ids],coords)
            else:
                surf.face(ids,coords)
    # Bottom disc, with a small recessed circular seat.
    h,r,*_=CAN_PROFILE[0]
    crease=[ring_point(surf,2*pi*(i/segs-.5),r*.81,h) for i in range(segs)]
    disc=[ring_point(surf,2*pi*(i/segs-.5),r*.79,h+.52) for i in range(segs)]
    def base_uv(i,rr):
        angle=2*pi*(i/segs-.5)
        return uv(CAN_BOTTOM,.5+rr*.5*sin(angle),.5+rr*.5*cos(angle))
    for i in range(segs):
        j=(i+1)%segs
        for lo,hi,f1,f2 in [(rows[0],crease,1,.81),(crease,disc,.81,.79)]:
            surf.face([lo[j],lo[i],hi[i],hi[j]],
                      [base_uv(j,f1),base_uv(i,f1),base_uv(i,f2),base_uv(j,f2)])
    surf.face(list(reversed(disc)),[base_uv(i,.79) for i in reversed(range(segs))])
    surf.obj(parts,mat,'Turned alloy canister with machined collars','metal',smooth=True)

    band.obj(parts,mat,'Safety orange matte wrap','plastic',smooth=True)

    # A separate perforated steel plate has fifteen actual drilled openings.
    h,rt,*_=CAN_PROFILE[-1]; rx,ry=CAN_TOP_RADII; cx,cy=CAN_TOP_CENTER
    centers=[((x-cx)/rx*rt,(cy-y)/ry*rt) for x,y in VENT_CENTRES]
    holes=[circle(x,y,2.33,16) for x,y in centers]
    top_uv=lambda x,y:uv(CAN_TOP,.5+.5*x/rt,.5-.5*y/rt)
    solid_plate(parts,mat,'Perforated brushed steel face',circle(0,0,rt,80),holes,h,
                3.1,top_uv,uv(CAN_WELL,.26,.4),'metal')
    well=Surface()
    for x,y in centers:
        off=circle(x,y,2.35,16)
        well.face([well.vertex(px,py,h-3.3) for px,py in off],
                  [uv(CAN_WELL,.5+.3*(px-x)/2.35,.5+.3*(py-y)/2.35) for px,py in off])
    well.obj(parts,mat,'Shaded vent wells','metal')
