"""Reverse construction and UVs for the fold-over cannabis training pouch."""
from math import cos, pi, sin, sqrt

CUFF_POINTS = [(54,99,30),(56,100,21),(69,102,1),(86,103,-24),(92,102.7,-31),
               (115,101.6,-31.9),(157,98.1,-32.3),(195,94.1,-31.3),(200.4,94,-26),
               (200.1,94.2,-18),(190,94,5),(176,92.9,26),(171,92.9,32),
               (145,94.1,33),(83,97.3,33.4),(57,98.5,32)]


def bake(atlas):
    from weed_back_art import bake as bake_textures
    return bake_textures(atlas)


# Atlas regions are shared with the baker. Blender does not ship Pillow.
_REGIONS = {
    "canvas": (10, 10, 584, 992),
    "keeper": (602, 10, 809, 793),
    "cuff": (828, 10, 1012, 509),
    "overlap": (827, 529, 1013, 772),
    "snap": (832, 802, 1010, 1007),
}


def _uv(region,u,v):
    x0,y0,x1,y1=_REGIONS[region]
    u=max(0.,min(1.,u)); v=max(0.,min(1.,v))
    return ((1024.5+x0+(x1-x0-1)*u)/2048,
            1-(.5+y0+(y1-y0-1)*v)/1024)


def _tree(ob):
    from mathutils.bvhtree import BVHTree
    return BVHTree.FromPolygons([v.co.copy() for v in ob.data.vertices],
                                [tuple(p.vertices) for p in ob.data.polygons])


def _surface_y(tree,x,z):
    from mathutils import Vector
    hit=tree.ray_cast(Vector((x,.14,z)),Vector((0,-1,0)))
    return hit[0].y if hit[0] is not None else -.10


def _cuff_extents(tree,x):
    # Find where the back of the physical cuff meets its rolled upper and
    # lower edges. The tip is inset from both so it follows the bag's taper.
    def edge(lo,hi,is_top):
        for _ in range(15):
            mid=(lo+hi)*.5
            inside=_surface_y(tree,x,mid)>.018
            if inside==is_top:
                lo=mid
            else:
                hi=mid
        return (lo+hi)*.5
    return edge(.04,.103,False),edge(.103,.162,True)


def _remap(f, sleeve, cuff):
    # The source projection occupies the left half unchanged. Replace rear
    # faces that used reflected fabric scraps with continuous tailored UVs.
    cuff_n=len(cuff.data.vertices)//9
    z_steps=(.022,0.,.009,.046,.51,.956,.995,1.,.975)
    for ob in f.parts:
        mesh=ob.data
        uv=mesh.uv_layers.active.data
        for p in mesh.polygons:
            fallback=all(uv[i].uv.x > .71 for i in p.loop_indices)
            cuff_wrap = False
            if ob==cuff:
                stations=[i%cuff_n for i in p.vertices]
                stations=[i+cuff_n if i<14 else i for i in stations]
                cuff_wrap=(max(stations)<=38 and max(stations)-min(stations)<=1
                           and p.center.y>.004 and p.normal.dot(f.view)<.65)
            for li in p.loop_indices:
                vi=mesh.loops[li].vertex_index
                x,y,z=mesh.vertices[vi].co
                if ob==sleeve and fallback:
                    # Uniform width parametrisation from the original fabric
                    # sheet, across the flat back and around both folded ends.
                    u=(vi%13)/12
                    v=1-(z-.002)/.207
                    uv[li].uv=_uv("canvas",u,v)
                elif ob==cuff and (cuff_wrap or fallback):
                    j=vi%cuff_n
                    if j<14: j+=cuff_n
                    u=(j-14)/24
                    uv[li].uv=_uv("cuff",1-z_steps[vi//cuff_n],u)
                else:
                    old=uv[li].uv
                    uv[li].uv=(old.x*.5,old.y)


def _make(f,name,coords,faces,uvs,finish="fabric",detail=False):
    import bpy
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata(coords,[],faces)
    mesh.update()
    mesh.materials.append(f.mat)
    layer=mesh.uv_layers.new().data
    for poly, corners in zip(mesh.polygons,uvs):
        poly.use_smooth=True
        for li,uv in zip(poly.loop_indices,corners):
            layer[li].uv=uv
    ob=bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(ob)
    ob["finish"],ob["detail"]=finish,detail
    f.parts.append(ob)
    return ob


def _fabric_piece(f,name,point,across,along,tile,thickness,detail=False):
    """Closed webbing with a turned-under edge and a UV seam on the bottom."""
    cols=len(across); rows=len(along); layer_size=cols*rows
    points=[]; faces=[]; corner_uvs=[]
    for underside in (False,True):
        for v in along:
            for u in across:
                x,y,z=point(u,v)
                points.append((x,y-thickness*underside,z))
    def face(indices,uv):
        faces.append(indices)
        corner_uvs.append([_uv(tile,*q) for q in uv])
    for j in range(rows-1):
        for i in range(cols-1):
            a=j*cols+i; b=a+cols
            uv=[(across[i],along[j]),(across[i+1],along[j]),
                (across[i+1],along[j+1]),(across[i],along[j+1])]
            quad=(a,a+1,b+1,b)
            # v runs down, u runs in +X on the +Y face.
            face(quad,uv)
            face(tuple(t+layer_size for t in reversed(quad)),list(reversed(uv)))
    perimeter=(list(range(cols)) + [j*cols+cols-1 for j in range(1,rows)]
               + list(range(layer_size-2,layer_size-cols-1,-1))
               + [j*cols for j in range(rows-2,0,-1)])
    for j,a in enumerate(perimeter):
        b=perimeter[(j+1)%len(perimeter)]
        uv_a=(across[a%cols],along[a//cols])
        uv_b=(across[b%cols],along[b//cols])
        face((b,a,a+layer_size,b+layer_size),[uv_b,uv_a,uv_a,uv_b])
    return _make(f,name,points,faces,corner_uvs,detail=detail)


def _press_stud(f,x,y,z):
    # Four turned rings in the dark oxidised button, with a slightly dished
    # crown and a narrow rolled brass lip. All dimensions are in metres.
    sections=[(.00004,-.00015),(.0062,-.00015),(.0067,.00015),
              (.00675,.00075),(.0064,.00128),(.0060,.00134),
              (.0058,.00118),(.00553,.00102),(.00532,.00131),
              (.0049,.00171),(.0038,.00200),(.00004,.00213)]
    xy=[]; params=[]; faces=[]; uvs=[]
    n=32
    for radius,h in sections:
        for j in range(n):
            a=2*pi*j/n
            xy.append((x+radius*cos(a),y+h,z+radius*sin(a)))
            params.append(_uv("snap",.5+.48*radius/.00675*cos(a),
                              .5-.48*radius/.00675*sin(a)))
    for i in range(len(sections)-1):
        for j in range(n):
            idx=(i*n+j,(i+1)*n+j,(i+1)*n+(j+1)%n,i*n+(j+1)%n)
            faces.append(idx)
            uvs.append([params[k] for k in idx])
    for ring in (tuple(range(n)), tuple(reversed(range(len(xy)-n,len(xy))))):
        faces.append(ring)
        uvs.append([params[k] for k in ring])
    _make(f,"Oxidised press-stud on woven keeper",xy,faces,uvs,finish="metal")


def build(f,sleeve,cuff):
    sleeve_tree=_tree(sleeve); cuff_tree=_tree(cuff)
    _remap(f,sleeve,cuff)
    across=[0.,.025,.06,.13,.27,.5,.73,.87,.94,.975,1.]
    weave_rows=[0,.014,.045,.12,.22,.37,.50,.63,.77,.89,.955,.985,1.]
    # Under the vertical keeper, the original green cuff overlaps itself.
    # The loose end and short binding are visible at the remaining side.
    cache={}
    def green(u,v):
        x=-.013+.057*u
        # Round just the free end (unwrapped piece lies across +X).
        x-=.0030*max(0,(u-.9)/.1)*max(0,1-min(v,1-v)/.09)**2
        if x not in cache:
            cache[x]=_cuff_extents(cuff_tree,x)
        low,high=cache[x]
        z=(high-.0018)*(1-v)+(low+.0018)*v
        y=_surface_y(cuff_tree,x,z)
        ridge=.00035*sin(pi*u)*sin(pi*v)
        turn=.00024*sin(min(1.,min(v,1-v)/.055)*pi*.5)
        return x,y+.00140+ridge+turn,z
    overlap=_fabric_piece(f,"Rounded overlap on rear green cuff",green,
                          across,weave_rows,"overlap",.00175)
    flap_tree=_tree(overlap)
    # Central mounted belt loop. The upper box stitch anchors it to the
    # housing, while the middle rises over the cuff and the tip snaps shut.
    def loop(u,v):
        radius=.0065
        x=.0022+(u-.5)*(.032-.005*max(0,(v-.82)/.18)**1.3)
        z=.1775-v*.140
        end=abs(2*u-1)
        corner=radius*(1-sqrt(max(0,1-(max(0,(end-.74)/.26))**2)))
        z+=corner*max(0,1-(1-v)/.044)-corner*max(0,1-v/.044)
        housing=_surface_y(sleeve_tree,x,z)
        band=max(_surface_y(cuff_tree,x,z),_surface_y(flap_tree,x,z))
        middle=sin(pi*max(0,min(1,(v-.16)/.77)))**1.60
        y=max(housing+.00195+.0045*middle,band+.0022)
        y+=.00030*sin(pi*u)**2
        return (x,y,z)
    along=[0,.010,.025,.05,.105,.168,.217,.26,.315,.37,.44,.51,.59,.66,.70,
           .76,.82,.88,.915,.95,.977,.99,1.]
    keeper=_fabric_piece(f,"Folded belt keeper with sewn box-X anchor",loop,
                         across,along,"keeper",.00215)
    x,_,z=loop(.5,.884)
    _press_stud(f,x,_surface_y(_tree(keeper),x,z),z)
