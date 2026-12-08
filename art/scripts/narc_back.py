"""Build the narcotics pouch's sewn belt harness and its dedicated rear UV sheet.

The registered icon occupies the first 1024 texels. The rear fold, keeper,
webbing, steel press studs, zipper gusset and bottle have independent UVs.
"""
from math import cos, sin, pi, hypot

PANEL = (4, 4, 633, 812)
STRAP = (648, 6, 831, 657)
BRIDGE = (843, 6, 1019, 657)
STUD = (645, 668, 782, 805)
BOTTLE = (795, 667, 1019, 807)
GUSSET = (4, 824, 1019, 1018)
OUTLINE = [(50,72),(52,65),(57,61),(68,58.3),(85,57.6),(115,59.3),
           (144,61.9),(156,64.6),(162.7,69.8),(166.3,79),(167.3,94),
           (166.3,131),(165.2,172),(164.2,210),(162.4,223),(158,231.5),
           (150,234.4),(139,234.1),(110,230.3),(79,225.4),(62,221.9),
           (55,217),(51.5,209),(49.4,193),(47.7,153),(47.1,118),(47.9,91)]
XMIN, XMAX, ZMIN, ZMAX = -72., 53., 2., 170.
STRAP_CENTERS = (-37., 17.)


def perimeter():
    points = []
    for i, p in enumerate(OUTLINE):
        a, c, d = OUTLINE[i-1], OUTLINE[(i+1)%len(OUTLINE)], OUTLINE[(i+2)%len(OUTLINE)]
        points += [p, tuple(.5*(2*p[k]+(-a[k]+c[k])*.5
                           +(2*a[k]-5*p[k]+4*c[k]-d[k])*.25
                           +(-a[k]+3*p[k]-3*c[k]+d[k])*.125) for k in (0,1))]
    distance = [0.]
    for p, q in zip(points, points[1:]+points[:1]):
        distance.append(distance[-1]+hypot(q[0]-p[0],q[1]-p[1]))
    return points, [d/distance[-1] for d in distance]


def bake(atlas):
    """Append a unique XY layout. Keep original face art at native texel density."""
    import numpy as np
    from PIL import Image, ImageDraw, ImageFilter

    scale = atlas.width / 1024
    tile = Image.new('RGB', (1024,1024), (33,34,37))
    original = np.asarray(atlas.resize((1024,1024)), dtype=float)
    rng = np.random.default_rng(81308)
    # Photograph of the front panel between the violet webbing and the binding.
    sample = Image.fromarray(original[665:829,136:386].astype('uint8'))
    detail = np.asarray(sample,dtype=float)-np.asarray(sample.filter(ImageFilter.GaussianBlur(11)),dtype=float)

    def coordinates(rect):
        l,t,r,b=rect
        yy,xx=np.mgrid[0:b-t+1, 0:r-l+1]
        return xx,yy,xx/(r-l),yy/(b-t)

    def put(rect, rgb):
        image = Image.fromarray(np.clip(rgb,0,255).astype('uint8'))
        # Padding keeps BC mipmaps away from black islands.
        padded = np.pad(np.asarray(image), ((3,3),(3,3),(0,0)),mode='edge')
        tile.paste(Image.fromarray(padded), (rect[0]-3,rect[1]-3))

    def weave(x,y):
        # Reflected texture origin changes gently with the bias of the weave.
        h,w=detail.shape[:2]
        i=np.asarray(x+2.0*np.sin(y/82),int)%(2*w)
        j=np.asarray(y+1.0*np.sin(x/78),int)%(2*h)
        return detail[np.minimum(j,2*h-1-j),np.minimum(i,2*w-1-i)]

    def box_mask(x,y,xc,yc,width,height,soft):
        dx=np.maximum(abs(x-xc)-width/2,0)
        dy=np.maximum(abs(y-yc)-height/2,0)
        return np.exp(-(dx*dx+dy*dy)/soft**2)

    xx,yy,u,v=coordinates(PANEL)
    x=XMIN+u*(XMAX-XMIN); z=ZMAX-v*(ZMAX-ZMIN)
    raw=weave(xx*.99,yy*.99)
    # Puckering is concentrated where the stitches load the nylon.
    tone=1.4*np.sin(xx/73+yy/134)+.9*np.cos(yy/57-xx/131)
    for xc in STRAP_CENTERS:
        tone-=9*box_mask(x,z,xc,89,23,119,3.3)
        for z_anchor in (28,44,131,147):
            dx=x-xc
            crease=z-z_anchor-.10*dx-.004*dx**2
            tone+=2.8*np.cos(crease*.83)*np.exp(-abs(dx)/16-abs(crease)/4.3)
    tone-=7.5*box_mask(x,z,-9.5,81.5,102,17,2.5)
    # A soft crease at the rounded perimeter, inside the bound edge.
    dx=np.abs(x+9)-48; dy=np.abs(z-86)-68
    sd=np.hypot(np.maximum(dx,0),np.maximum(dy,0))+np.minimum(np.maximum(dx,dy),0)-6
    tone-=5.8*np.exp(-((sd+.7)/1.1)**2)
    tone+=1.8*np.exp(-((sd+2.9)/1.7)**2)
    put(PANEL, np.array((45,47,51))+raw*.78+tone[...,None])

    def web(rect, center, strap):
        xx,yy,u,v=coordinates(rect)
        across=xx/8.1
        length=yy/(5.45 if strap else 6.15)
        twist=np.sin((across*2.8+np.cos(length*.34)*.055)*2*pi)
        grain=np.sin(length*2.05*pi+0.8*np.sign(twist))
        rib=1.4*twist+2.45*grain+2.15*twist*grain
        # Lustre follows both the longitudinal warp and the rolled selvedge.
        rib+=3.5*np.sin(pi*u)+1.2*np.sin(2*pi*u*9.5)
        sel=np.minimum(u,1-u)
        rib+=4.0*np.exp(-((sel-.027)/.016)**2)-7.0*np.exp(-((sel-.070)/.020)**2)
        rib+=rng.normal(0,1.5,u.shape)
        color=np.array(center)+rib[...,None]+weave(xx*.85, yy*.79)*.22
        im=Image.fromarray(np.uint8(np.clip(color,0,255)))
        draw=ImageDraw.Draw(im)
        w,h=im.size
        # Thread has a shadow seat and a rounded highlight rather than a dashed print.
        def thread(a,b,shade=(93,90,88),size=2):
            ax,ay=a; bx,by=b
            draw.line((ax+1,ay+1,bx+1,by+1),fill=(21,22,23),width=size+2)
            draw.line((ax,ay,bx,by),fill=shade,width=size)
        def seam(a,b, spacing=15):
            ax,ay=a; bx,by=b; distance=hypot(bx-ax,by-ay)
            n=max(1,round(distance/spacing))
            for i in range(n):
                f=(i+.1)/n; k=(i+.78)/n
                thread((ax+(bx-ax)*f,ay+(by-ay)*f),(ax+(bx-ax)*k,ay+(by-ay)*k))
        if strap:
            for sx in (w*.105,w*.895):
                seam((sx,6),(sx,h-13))
            # Top box stitch traps the folded turnback at the bag. The physical
            # snap holds the rounded tail at the opposite end.
            y0,y1=.035*h,.164*h
            for yb in (y0,y1):
                seam((w*.10,yb),(w*.90,yb))
            seam((w*.10,y0),(w*.90,y1))
            seam((w*.90,y0),(w*.10,y1))
            seam((w*.12,h-13),(w*.88,h-13))
        else:
            for sx in (w*.13,w*.87):
                seam((sx,5),(sx,h-6))
            # Dense bar tacks mark the three contact points of the belt keeper.
            for row in (.053,.485,.948):
                cy=int(row*h)
                for k in range(18):
                    xpos=w*(.17+.66*k/17)
                    thread((xpos,cy-4),(xpos+2,cy+4),(85,81,80))
        put(rect,np.asarray(im))

    web(STRAP,(48,48,49),True)
    web(BRIDGE,(41,42,45),False)

    xx,yy,u,v=coordinates(STUD)
    r=np.hypot(2*u-1,2*v-1)
    value=64+15*(1-r)+rng.normal(0,1.35,r.shape)+5*(v-u)
    value+=53*np.exp(-((r-.94)/.032)**2)-22*np.exp(-((r-.80)/.041)**2)
    put(STUD,np.stack((value*.96,value*.985,value),axis=-1))
    xx,yy,u,v=coordinates(BOTTLE)
    # Reflections wrap continuously around the dark sample glass beneath the cap.
    val=60+20*np.sin(2*pi*u+1.1)+11*np.cos(4*pi*u-.7)
    for phi,amp,wide in ((.19,74,.025),(.36,36,.038),(.70,58,.025),(.77,32,.052)):
        delta=np.abs((u-phi+.5)%1-.5)
        val+=amp*np.exp(-(delta/wide)**2)*(.78+.22*np.cos(v*7.6))
    val+=34*np.exp(-((v-.075)/.035)**2)+52*np.exp(-((v-.20)/.047)**2)*(.61+.39*np.cos(3*pi*u))-9*v
    put(BOTTLE,np.stack((.92*val,.97*val,val),axis=-1))

    xx,yy,u,v=coordinates(GUSSET)
    points,arcs=perimeter(); points=np.array(points+[points[0]])
    center=points[:-1].mean(axis=0)
    rx=np.interp(u,arcs,points[:,0]); ry=np.interp(u,arcs,points[:,1])
    phi=np.interp(v,[0,.12,.42,.83,1.],[0,.12,.42,.83,1.])
    shrink=np.interp(v,[0,.12,.42,.83,1.],[1,1.001,1.002,1,.983])
    ix=((center[0]+(rx-center[0])*shrink+24.1*phi-36)*4).astype(int)
    iy=((center[1]+(ry-center[1])*shrink-10*phi)*4).astype(int)
    photo=original[np.clip(iy,0,1023),np.clip(ix,0,1023)]
    # Keep the visible shoulder in registration; continue the coil over the back
    # gradually where the inventory angle ceases to describe the gusset.
    photo_weight=np.clip((100-ry)/29,0,1)*np.clip((rx-48)/15,0,1)
    photo_weight=np.maximum(photo_weight,np.clip((rx-150)/17,0,1)*np.clip((113-ry)/42,0,1))
    # The original photo compresses the depth of the top into only a few
    # pixels. Keep its color only on the front lip. Projecting its ribbing
    # through the full depth creates diagonal streaks on the rear shoulder.
    photo_weight*=.30*np.clip((.27-v)/.23,0,1)
    brightness=photo.mean(axis=-1)
    photo_weight*=np.clip((107-brightness)/20,0,1)
    # The teeth interlock on two shallow rows, with the welt and stitch
    # seats parallel to the seam all the way round the case.
    dz=v-.54
    facing=np.exp(-((np.abs(dz)-.064)/.074)**4)
    gap=np.exp(-(dz/.027)**4)
    teeth=np.exp(-((np.abs(dz)-.013)/.011)**2)
    teeth*=np.maximum(np.cos(xx*1.71+np.sign(dz)*pi*.45),0)**.8
    edge=np.exp(-((np.abs(dz)-.13)/.008)**2)
    seam=np.exp(-((np.abs(dz)-.11)/.006)**2)
    stitches=np.maximum(np.cos(xx*.97),0)**1.2
    surf=np.array((43,45,48))+weave(xx*1.86,yy*1.24)*.49
    surf+=(-6*facing-17*gap+23*teeth-5*edge+seam*(-4+11*stitches))[...,None]
    put(GUSSET,photo_weight[...,None]*photo+(1-photo_weight[...,None])*surf)

    out=Image.new('RGB',(atlas.width*2,atlas.height))
    out.paste(atlas,(0,0))
    out.paste(tile.resize(atlas.size) if scale!=1 else tile,(atlas.width,0))
    return out


def uv(rect,u,v):
    return ((1024+rect[0]+.5+u*(rect[2]-rect[0]))/2048,
            1-(rect[1]+.5+v*(rect[3]-rect[1]))/1024)

def build(f,case):
    """Lay the harness directly on the actual rear surface, in real millimetres."""
    import bpy
    import bmesh
    from math import atan2
    from mathutils import Vector
    from mathutils.bvhtree import BVHTree

    original_parts=list(f.parts)
    for o in original_parts:
        for entry in o.data.uv_layers.active.data:
            entry.uv.x*=.5

    mesh=case.data
    n=len(OUTLINE)*2
    assert len(mesh.vertices)==n*12
    _,arcs=perimeter()
    uvdata=mesh.uv_layers.active.data
    at_depth={4:0.,5:.12,6:.42,7:.83,8:1.}
    for poly in mesh.polygons:
        ring=min(poly.vertices)//n
        if ring<4:
            continue
        crosses_seam=any(i%n==0 for i in poly.vertices) and any(i%n==n-1 for i in poly.vertices)
        for li in poly.loop_indices:
            i=mesh.loops[li].vertex_index
            p=mesh.vertices[i].co
            if ring<8:
                col=i%n
                u=1. if col==0 and crosses_seam else arcs[col]
                uvdata[li].uv=uv(GUSSET,u,at_depth[i//n])
            else:
                uvdata[li].uv=uv(PANEL,(p.x*1000-XMIN)/(XMAX-XMIN),(ZMAX-p.z*1000)/(ZMAX-ZMIN))

    # Unseen faces of the vial and screw cap should read as glass/ribbed plastic,
    # including through the rear net. Maintain the original front projection.
    for ob in original_parts:
        glass=ob.name.startswith("Clear sample vial")
        if not glass and not ob.name.startswith("Ribbed violet screw cap"):
            continue
        om=ob.data
        od=om.uv_layers.active.data
        for p in om.polygons:
            if p.normal.dot(f.view)>.08:
                continue
            if not glass:
                if p.normal.z<-.5:
                    continue
                for li in p.loop_indices:
                    co=om.vertices[om.loops[li].vertex_index].co
                    # Source detail from the real ribbed face of the violet cap.
                    a=atan2(co.y-.003,co.x-.070)
                    od[li].uv=((159+4*cos(a))/512,1-(93.4+.9*sin(a)+22*(co.z-.14))/256)
                continue
            angles=[]
            for li in p.loop_indices:
                co=om.vertices[om.loops[li].vertex_index].co
                angles.append((atan2(co.y-.003,co.x-.070)/(2*pi)+1)%1)
            seam=max(angles)-min(angles)>.5
            for li,a in zip(p.loop_indices,angles):
                co=om.vertices[om.loops[li].vertex_index].co
                if seam and a<.5: a+=1
                od[li].uv=uv(BOTTLE,min(1,a),max(0,min(1,(.134-co.z)/.091)))

    tree=BVHTree.FromPolygons([v.co.copy() for v in mesh.vertices],[tuple(p.vertices) for p in mesh.polygons])
    def back(x,z):
        hit=tree.ray_cast(Vector((x*.001,.09,z*.001)),Vector((0,-1,0)),.13)
        if hit[0] is None:
            raise ValueError(f"Rear hardware outside panel at {x:.1f}, {z:.1f} mm")
        return hit[0].y*1000

    def object_from(name,vertices,faces,tex,finish="fabric",detail=False):
        mesh=bpy.data.meshes.new(name)
        mesh.from_pydata([tuple(c*.001 for c in v) for v in vertices],[],faces)
        mesh.update()
        bm=bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        layer=mesh.uv_layers.new().data
        for p in mesh.polygons:
            p.use_smooth=True
            for li in p.loop_indices:
                layer[li].uv=tex[mesh.loops[li].vertex_index]
        mesh.materials.append(f.mat)
        obj=bpy.data.objects.new(name,mesh)
        bpy.context.collection.objects.link(obj)
        obj["finish"],obj["detail"]=finish,detail
        f.parts.append(obj)
        return obj

    # Rounded selvedges, slightly crowned exposed web and closed underside.
    cross=((.05,0),(.014,.14),(0,.45),(.008,.78),(.035,.98),(.12,1.08),
           (.51,1.15),(.88,1.08),(.965,.98),(.992,.78),(1,.45),
           (.986,.14),(.95,0))
    def tape(name,rows,point,rect,total):
        verts=[]; tex=[]; faces=[]
        for t,width,clear,thick in rows:
            for s,h in cross:
                x,z=point(t,s,width)
                verts.append((x,back(x,z)+clear+thick*h,z))
                tex.append(uv(rect,s,1-t/total))
        edges=len(cross)
        for r in range(len(rows)-1):
            for k in range(edges):
                j=(k+1)%edges
                faces.append((r*edges+k,r*edges+j,(r+1)*edges+j,(r+1)*edges+k))
        faces.extend((tuple(range(edges)),tuple(range(len(verts)-edges,len(verts)))))
        return object_from(name,verts,faces,tex)

    # A continuous strap, captured at the top and snapped at the bottom.
    # Both textile openings are large enough to admit the belt keeper.
    vertical=[(0,11,.3,1.5),(1,17,.27,1.55),(3.2,22,.2,1.65),
              (7,23,.16,1.65),(16,23,.18,1.75),(21,23,.40,1.9),
              (28,23,2.6,1.9),(35,23,5.3,1.9),(43,23,5.4,1.9),
              (48,23,3.3,1.9),(52,23,1.6,1.9),(66,23,1.4,1.9),
              (71,23,4.1,1.9),(81,23,6.3,1.9),(90,23,5.9,1.9),
              (97,23,2.7,1.9),(101,23,.4,1.85),(106,23,.02,1.7),
              (118,23,.02,1.7),(120,22,.04,1.5)]
    for index,xc in enumerate(STRAP_CENTERS):
        skew=(-.008 if index==0 else .01)
        def strand(t,s,width):
            return xc+(s-.5)*width+(t-64)*skew,25+t
        tape(f"Sewn belt strap with folded tail {index+1}",vertical,strand,STRAP,120)

    # One horizontal keeper, anchored in three places with raised channels
    # where the two vertical straps pass underneath. The same relief is kept
    # in the medium LOD so the bag reads from a distance.
    left,right=-61.0,42.0
    x_profile=[(-61,.05),(-58,.03),(-54,.06),(-51,1.45),(-48.7,3.73),
               (-45,4.2),(-28,4.2),(-25,3.73),(-21,1.5),(-17,.18),
               (-12,.02),(-5,.04),(-1,.75),(3.9,3.73),(8.0,4.2),
               (26.0,4.2),(29.2,3.73),(32,1.55),(35,.16),(39,.01),(42,.03)]
    rows=[(x-left,17.7 if i not in (0,len(x_profile)-1) else 16.0,g,1.55) for i,(x,g) in enumerate(x_profile)]
    tape("Three-point transverse webbing keeper", rows,
         lambda t,s,w:(left+t,82.6+(s-.5)*w-.012*(t-52)), BRIDGE,right-left)

    # A doubled violet identification tab is caught in the side bar tack.
    # Its two ends disappear under the keeper while the colored fold remains
    # readable when the front category band faces away from the handler.
    tag_verts=[]; tag_uv=[]
    tag_rows=((87.8,.1),(90.5,.25),(94.4,.35),(95.3,.7),
              (95.4,1.1),(95.0,1.5),(93.8,1.65),(90.5,1.05),(87.8,.7))
    for k,(height,lift) in enumerate(tag_rows):
        for s in (0., .08, .91, 1.):
            x=31.3+s*7.7
            z=height+.18*sin(s*pi)
            tag_verts.append((x,back(x,z)+lift,z))
            # Reuse the original violet woven tape swatch.
            tag_uv.append(((190+58*s)/512,1-(166+3.5*k)/256))
    tag_faces=[(r*4+c,r*4+c+1,r*4+c+5,r*4+c+4)
               for r in range(len(tag_rows)-1) for c in range(3)]
    for edge in (0,3):
        for j in range(3):
            tag_faces.append((4*j+edge,4*(j+1)+edge,
                              4*(len(tag_rows)-2-j)+edge,4*(len(tag_rows)-1-j)+edge))
        tag_faces.append((12+edge,16+edge,20+edge))
    tag_faces.append((0,3,35,32))
    object_from("Violet category tab sewn into keeper",tag_verts,tag_faces,tag_uv)

    def stud(x,z,index):
        y=back(x,z)+2.05
        vertices=[]; textures=[]
        ns=36; radius=5.55
        # Socket, rolled rim and gently crowned black oxide button.
        for r,offset in ((.76,-.85),(.97,-.67),(1.,-.15),(.995,.38),
                         (.93,.80),(.87,1.02),(.76,1.22),(.50,1.42),(.08,1.58)):
            for j in range(ns):
                a=2*pi*j/ns
                vertices.append((x+radius*r*cos(a),y+offset,z+radius*r*sin(a)))
                textures.append(uv(STUD,.5+.49*r*cos(a),.5-.49*r*sin(a)))
        rings=len(vertices)//ns
        quads=[(k*ns+i,k*ns+(i+1)%ns,(k+1)*ns+(i+1)%ns,(k+1)*ns+i)
               for k in range(rings-1) for i in range(ns)]
        quads += [tuple(range(ns)), tuple(range(len(vertices)-ns,len(vertices)))]
        object_from(f"Blackened brass press stud {index}",vertices,quads,textures,"metal")
    for i,x in enumerate(STRAP_CENTERS):
        stud(x,37,i+1)

    # Set a real pocket floor and a slim fabric heel inside the external net.
    # The drawstring and net remain visible from the rear and from below.
    lining=next(p for p in original_parts if p.name.startswith("Net pocket visible lining"))
    ring=32
    source=lining.data.vertices
    coords=[]; tex=[]; faces=[]
    for t,radial in ((.13,.94),(.31,.94),(.49,.94),(.69,.95),(.87,.96),(.98,.96),(.998,.79)):
        band=min(5,int(t*6)); blend=t*6-band
        row=[source[band*ring+j].co.lerp(source[(band+1)*ring+j].co,blend)*1000 for j in range(ring)]
        mid=sum(row,Vector((0,0,0)))/ring
        for j,p in enumerate(row):
            x=mid.x+radial*(p.x-mid.x); y=mid.y+radial*(p.y-mid.y)
            coords.append((x,y,p.z))
            tex.append(uv(PANEL,.23+.48*j/ring,.21+.45*t))
    for k in range(len(coords)//ring-1):
        for j in range(ring):
            faces.append((k*ring+j,k*ring+(j+1)%ring,(k+1)*ring+(j+1)%ring,(k+1)*ring+j))
    # Close the bottom. Leave the rim open so the lip shows wall thickness.
    faces.append(tuple(range(len(coords)-ring,len(coords))))
    object_from("Fabric lined net pocket and closed heel",coords,faces,tex)
