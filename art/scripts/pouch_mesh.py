"""Reference-mapped solid training pouches. Pixel landmarks use the 256px icon grid.

The poses reconstruct the visible front, top and sides. Back panels and the
undersides use adjacent blank material sampled from the same reference.
"""
from math import cos, pi, sin, sqrt

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


CAMERAS = {"weed": (-0.50, -1, 0.22), "narcotics": (0.43, -1, 0.25)}


class Frame:
    def __init__(self, kind, parts, mat):
        self.parts, self.mat = parts, mat
        self.painted = []
        self.view = Vector(CAMERAS[kind]).normalized()
        self.right = Vector((0, 0, 1)).cross(self.view).normalized()
        self.up = self.view.cross(self.right)
        self.scale = 0.00093

    def point(self, x, p, depth):
        """Back-project an icon landmark to a physical longitudinal depth in mm."""
        screen = self.right * ((x - 128) * self.scale) + self.up * ((232 - p) * self.scale)
        return screen + self.view * ((depth * 0.001 - screen.y) / self.view.y)

    def uv(self, v):
        return ((92 + self.right.dot(v) / self.scale) / 256,
                1 - (232 - self.up.dot(v) / self.scale) / 256)

    @staticmethod
    def reverse_uv(position, axes, limits, swatch):
        a,b=axes
        x0,y0,x1,y1=((185,1,255,160),(185,162,255,213),(185,215,219,255),
                     (221,215,255,255))[swatch]
        across=min((x1-x0)/max(1e-8,limits[a][1]-limits[a][0]),520)
        up=min((y1-y0)/max(1e-8,limits[b][1]-limits[b][0]),765)
        return ((x0+(position[a]-limits[a][0])*across)/256,
                1-(y1-(position[b]-limits[b][0])*up)/256)

    def finish_surfaces(self):
        # A side panel behind the vial or a flap must keep its own material when
        # seen from another angle. Reject source projections wholly occluded in
        # the original view. Test corners as well as the center of large faces.
        positions, faces = [], []
        for ob in self.parts:
            base = len(positions)
            positions.extend(v.co.copy() for v in ob.data.vertices)
            faces.extend(tuple(base+i for i in p.vertices) for p in ob.data.polygons)
        tree=BVHTree.FromPolygons(positions,faces)
        for mesh,swatch,limits in self.painted:
            uv=mesh.uv_layers.active.data
            for p in mesh.polygons:
                src=self.uv(p.center)
                # This part of the side gusset is covered by the suspended
                # bottle in the reference image. Its purple cap belongs only
                # on the bottle when the case is viewed around the other side.
                under_vial=(mesh.name.startswith("Padded zippered case") and
                            p.normal.x>.45 and src[0]*256+36>177 and
                            76 < (1-src[1])*256 < 125)
                if not under_vial and not .09 < p.normal.dot(self.view) < .7:
                    continue
                points=[p.center] + [p.center.lerp(mesh.vertices[i].co,.85) for i in p.vertices]
                if not under_vial and any(tree.ray_cast(v + self.view*.4, -self.view, .3982)[0] is None for v in points):
                    continue
                axes=sorted(sorted(range(3),key=lambda k: abs(p.normal[k]))[:2])
                for li in p.loop_indices:
                    co=mesh.vertices[mesh.loops[li].vertex_index].co
                    uv[li].uv=self.reverse_uv(co,axes,limits,swatch)

    def mesh(self, name, coords, faces, swatch=0, finish="fabric", detail=False,
             hidden=(), closed=True):
        """Close each mesh and project visible triangles from the exact icon camera."""
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(coords, [], faces)
        mesh.materials.append(self.mat)
        mesh.update()
        # Preserve the inside/facing distinction on rolled fabric, toruses and gussets.
        if closed:
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            bm.to_mesh(mesh)
            bm.free()
        mesh.update()
        uv = mesh.uv_layers.new().data
        limits = [(min(v.co[k] for v in mesh.vertices), max(v.co[k] for v in mesh.vertices))
                  for k in range(3)]
        hidden = set(hidden)
        for p in mesh.polygons:
            project = p.index not in hidden and p.normal.dot(self.view) > .09
            axes = sorted(range(3), key=lambda k: abs(p.normal[k]))[:2]
            axes.sort()
            for li in p.loop_indices:
                position = mesh.vertices[mesh.loops[li].vertex_index].co
                if project:
                    t = self.uv(position)
                else:
                    t=self.reverse_uv(position,axes,limits,swatch)
                uv[li].uv = t
            p.use_smooth = True
        ob = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(ob)
        ob["finish"], ob["detail"] = finish, detail
        self.parts.append(ob)
        self.painted.append((mesh,swatch,limits))
        return ob


def ring_faces(count, rows, wrap=True):
    length = count if wrap else count - 1
    return [(j * count + i, j * count + (i + 1) % count,
             (j + 1) * count + (i + 1) % count, (j + 1) * count + i)
            for j in range(rows - 1) for i in range(length)]


def spline(points, subdivisions=3):
    """Closed Catmull-Rom perimeter through measured landmarks."""
    pts = [Vector(p) for p in points]
    result = []
    for i, a in enumerate(pts):
        b, c, d = pts[i-1], pts[(i+1) % len(pts)], pts[(i+2) % len(pts)]
        for j in range(subdivisions):
            t = j / subdivisions
            result.append(0.5 * (2*a + (-b+c)*t + (2*b-5*a+4*c-d)*t*t + (-b+3*a-3*c+d)*t**3))
    return result


def shell(f, name, outline, depth, back_offset, swatch=0, detail=False, bulge=2):
    """A rounded, sewn body with separate padded faces and a curved side gusset."""
    front = spline(outline, 2)
    center = sum(front, Vector((0, 0))) / len(front)
    ox, oy, rear_depth = back_offset
    coords = []
    for shrink, shift, y in (
        (0.14, 0, depth - bulge), (.52, 0, depth - bulge), (.87, 0, depth - bulge*.75),
        (.973, 0, depth - bulge*.35), (1, 0, depth), (1.001, .12, depth + (rear_depth-depth)*.12),
        (1.002, .42, depth + (rear_depth-depth)*.42), (1, .83, depth + (rear_depth-depth)*.83),
        (.983, 1, rear_depth), (.945, 1, rear_depth+1), (.53, 1, rear_depth+2),
        (.15, 1, rear_depth+2)):
        for p in front:
            x, v = center + shrink * (p-center)
            coords.append(f.point(x + shift*ox, v + shift*oy, y))
    n = len(front)
    faces = ring_faces(n, len(coords)//n)
    end = len(coords) - n
    faces.extend((tuple(range(n)), tuple(range(end, end+n))))
    return f.mesh(name, coords, faces, swatch=swatch, detail=detail)


def rolled_web(f, name, rows, center_z, thickness, swatch=0, width_steps=12, detail=False,
               rear_binding=False):
    """Woven sheet bent around the pouch. Each row is left/right pixels, depth, and optional hem drop."""
    verts = []
    w = width_steps + 1
    for inner in (False, True):
        for lx, ly, rx, ry, depth, drop in rows:
            for j in range(w):
                u = j / width_steps
                crest = sin(pi*u)
                # A flat hem with softly rounded corners at the two edges.
                end_curve = min(1., min(u, 1-u)*7)
                end_curve = sqrt(max(0, 1 - (1-end_curve)**2))
                p = f.point(lx + (rx-lx)*u, ly + (ry-ly)*u + drop*end_curve,
                            depth + (.55 if depth >= 0 else -.55) * crest)
                if inner:
                    delta = Vector((0, -p.y, center_z - p.z))
                    # The fabric bends in the YZ plane. A fixed local thickness
                    # closes the edge without filling the opening in the loop.
                    delta.z *= .32
                    if delta.length > 1e-7:
                        p += delta.normalized() * thickness
                verts.append(p)
    n = len(rows)*w
    outer = ring_faces(w, len(rows), wrap=False)
    faces = list(outer) + [tuple(n+i for i in q) for q in outer]
    for j in range(len(rows)-1):
        for i in (0, w-1):
            a = j*w+i
            faces.append((a,a+w,n+a+w,n+a))
    for j in (0,len(rows)-1):
        for i in range(w-1):
            a = j*w+i
            faces.append((a,a+1,n+a+1,n+a))
    sheet=f.mesh(name, verts, faces, swatch=swatch, detail=detail)
    if rear_binding:
        for edge in (0,1):
            strip=[]
            for lx,ly,rx,ry,depth,drop in rows[10:20]:
                for off,lift in ((.012,.00015),(.022,.00065),(.044,.0007),(.052,.00015)):
                    u=abs(edge-off)
                    p=f.point(lx+(rx-lx)*u,ly+(ry-ly)*u,depth+.55*sin(pi*u))
                    delta=Vector((0,p.y,(p.z-center_z)*.3)).normalized()
                    strip.append(p+lift*delta)
            polys=ring_faces(4,len(strip)//4,wrap=False)
            if edge==0:
                polys=[tuple(reversed(q)) for q in polys]
            f.mesh("Bound reverse canvas edge",strip,polys,swatch=2,detail=True,closed=False)
    return sheet


def eyelet(f, name, x, y, rx, ry, depth):
    verts = []
    n = 20
    # The ring has an inside wall, recessed throat, bevel and rolled outer lip.
    for radius, protrusion in [(1, 0), (.95, 1.05), (.82, 1.45), (.68, .9), (.60, .05), (.61, -.75), (.94, -.75)]:
        for j in range(n):
            a = j*2*pi/n
            verts.append(f.point(x+rx*radius*cos(a), y+ry*radius*sin(a), depth-protrusion))
    faces = ring_faces(n, 7) + [(6*n+j,6*n+(j+1)%n,(j+1)%n,j) for j in range(n)]
    f.mesh(name, verts, faces, swatch=3, finish="metal", detail=True)


def band_loop(f, name, points, depth_height, swatch=1):
    """A closed elastic cuff whose top and bottom edges turn inward at the binding."""
    rim = spline(points, 2)   # x, y, depth
    inset_mm = depth_height[-1]
    coords = []
    n = len(rim)
    center = sum((f.point(*p) for p in rim), Vector())/n
    for t, inset in ((.022, inset_mm), (0, inset_mm*.55), (.009, 0), (.046, -.12),
                     (.51,-.25), (.956, -.1), (.995, 0), (1,inset_mm*.55), (.975,inset_mm)):
        for x,y,depth in rim:
            # Top/bottom spacing for the green strap differs around its perimeter.
            height = depth_height[0] + depth_height[1] * min(1, max(0, (x-54)/36))
            p = f.point(x, y + height*t, depth)
            delta = Vector((center.x-p.x,center.y-p.y,0))
            if delta.length > 1e-8:
                p += delta.normalized() * inset * .001
            coords.append(p)
    faces = ring_faces(n,9) + [(8*n+j,8*n+(j+1)%n,(j+1)%n,j) for j in range(n)]
    f.mesh(name, coords, faces, swatch=swatch)


def patch(f, name, outline, front, swatch=0, detail=True, relief=.65, finish="fabric"):
    # A shallow folded panel. Closely spaced paired perimeter rings give the
    # stitching line a physical edge under oblique light.
    edge = spline(outline,2)
    center = sum(edge,Vector((0,0))) / len(edge)
    coords = []
    for shrink,depth in ((.3, front-relief*.4),(.93,front-relief*.4),(1,front),
                         (.995,front+relief)):
        for p in edge:
            x,y = center+shrink*(p-center)
            coords.append(f.point(x,y,depth))
    n=len(edge)
    faces=ring_faces(n,4)+[tuple(range(n)),tuple(range(3*n,4*n))]
    return f.mesh(name,coords,faces,swatch=swatch,detail=detail,finish=finish)


def build_weed(parts, mat):
    f = Frame("weed", parts, mat)
    shell(f, "Padded insert inside the open sleeve",
          [(81,49),(98,48),(173,44),(186,47),(190,57),(190,199),(182,210),
           (96,225),(83,224),(79,215),(78,65)], -19, (-16,-4,21))
    rolled_web(f, "Continuous bound canvas sleeve and fold-over flap", [
        (85,154,196,141,-28.0,23), (84,147,196,135,-28.7,21),
        (82,119,196,109,-29.1,5), (81.5,98,197,93,-29,0),
        (81.5,55,196,47,-28.4,.2), (80.5,42,195,38,-26,.2),
        (77.7,31.6,191.8,29,-21,.0), (73.8,24.9,186.8,22.6,-12,.0),
        (69.5,22.0,179.4,20.7,-2,.0), (65,22.2,174,21,8,.0),
        (60.8,25.7,169.5,23,18,.0), (57.4,33.2,166.6,29,25,.0),
        (55.2,45.3,164.7,40.5,30,.0), (55.8,98,166.2,87.1,30.5,.0),
        (57.1,155,166.3,138.2,30.3,.0), (58.5,209.7,167.3,188.5,29.6,.0),
        (60.5,221.6,169.3,202.2,26,.0), (64.8,229.4,173.7,210.5,19,.0),
        (70.9,233.6,179.8,214.9,8,.0), (77.6,234.6,186.5,215.6,-3,.0),
        (82.4,231.7,190.8,212.6,-12,.0), (85.1,224.4,193.8,204.2,-19,.0),
        (85.7,214.1,195.7,194.1,-22.6,.0), (84.4,169.2,195.6,151,-22.8,.0),
        (83,107,193.6,100,-22.2,.0)], .103, .0035,rear_binding=True)
    band_loop(f, "Stitched green hook-and-loop cuff", [
        (54,99,30),(56,100,21),(69,102,1),(86,103,-24),(92,102.7,-31),
        (115,101.6,-31.9),(157,98.1,-32.3),(195,94.1,-31.3),(200.4,94,-26),
        (200.1,94.2,-18),(190,94,5),(176,92.9,26),(171,92.9,32),
        (145,94.1,33),(83,97.3,33.4),(57,98.5,32)], (49.8,4.8,1.4))
    # The tab sits under the binding and above the front fabric.
    patch(f, "Sewn white edge label", [(175.9,46.6),(186.8,45.8),(188.6,79.3),(176.6,80.1)],
          -30.2, swatch=0, relief=.45)
    for i, (x,y,rx,ry) in enumerate([(111.1,204.9,7.05,7.87),(144.0,199.8,6.62,7.62),
                                     (174.8,195.2,6.22,7.42)]):
        eyelet(f, f"Lower vent eyelet {i+1}", x,y,rx,ry,-23.8)
    f.finish_surfaces()


def pipe(f, name, pixels, depth, width, swatch=2, detail=True, surface=None,
         photo=True, finish="fabric"):
    guide = [f.point(p.x, p.y, depth) for p in spline(pixels, 2)]
    n = len(guide)
    normals = [Vector((0,1,0)) for p in guide]
    if surface:
        mesh=surface.data
        tree=BVHTree.FromPolygons([v.co.copy() for v in mesh.vertices],
                                  [tuple(p.vertices) for p in mesh.polygons])
        for i,p in enumerate(guide):
            loc,normal,_,_=tree.find_nearest(p)
            guide[i]=loc+normal*.00012
            normals[i]=normal
    verts = []
    for j in range(6):
        a = 2*pi*j/6
        for i,p in enumerate(guide):
            along = (guide[(i+1)%n] - guide[i-1]).normalized()
            across = along.cross(normals[i]).normalized()
            verts.append(p + width*(across*cos(a) + normals[i]*sin(a)))
    faces = ring_faces(n,6) + [(5*n+i,5*n+(i+1)%n,(i+1)%n,i) for i in range(n)]
    return f.mesh(name, verts, faces, swatch=swatch, detail=detail,finish=finish,
                  hidden=() if photo else range(len(faces)))


def slider_hardware(f, case, track):
    """Form the slider saddle over the coil and pin the link to its outer lug."""
    def tree(obj):
        return BVHTree.FromPolygons([v.co.copy() for v in obj.data.vertices],
                                    [tuple(p.vertices) for p in obj.data.polygons])
    rail, bag=tree(track), tree(case)
    top=f.point(46.35,83.2,-12.4)
    bottom=f.point(46.8,89.7,-12.4)
    foot1=rail.find_nearest(top)[0]
    foot2=rail.find_nearest(bottom)[0]
    coords=[]
    for t in (0,.08,.23,.48,.74,.93,1):
        ends=[]
        for foot,end in ((foot1,top),(foot2,bottom)):
            v=foot.lerp(end,t)
            loc,normal,_,_=bag.find_nearest(v)
            if .1<t<.9 and (v-loc).dot(normal)<.00055:
                v=loc+normal*.00055
            ends.append(v)
        a,b=ends
        across=(b-a).normalized()
        outward=(top-foot1).cross(across).normalized()
        if outward.x>0:
            outward=-outward
        offset=.00073*outward
        bevel=.00038*across
        coords.extend([a+bevel+offset,b-bevel+offset,b+offset*.45,b-offset*.45,
                       b-bevel-offset,a+bevel-offset,a-offset*.45,a+offset*.45])
    faces=ring_faces(8,7)+[tuple(range(8)),tuple(range(48,56))]
    f.mesh("Formed slider saddle gripping the zipper coil",coords,faces,swatch=3,
           finish="metal",detail=True,hidden=range(len(faces)))
    # A captive transverse pivot runs through the eye of the metal pull link.
    centers=[f.point(46.2,90.0,d) for d in (-12.2,-13.4,-15.35)]
    along=(centers[-1]-centers[0]).normalized()
    across=along.cross(Vector((0,0,1))).normalized()
    up=along.cross(across).normalized()
    coords=[p+.00085*(cos(j*pi/6)*across+sin(j*pi/6)*up)
            for p in centers for j in range(12)]
    faces=ring_faces(12,len(centers))+[tuple(range(12)),tuple(range(24,36))]
    f.mesh("Captive slider pivot pin",coords,faces,swatch=3,finish="metal",
           detail=True,hidden=range(len(faces)))


def bottle_part(f, name, rings, n=32, ribs=0, swatch=3, finish="plastic"):
    verts = []
    for screen_y, radius, rib_amount in rings:
        center = f.point(200.7 - .037*(screen_y-88), screen_y, 3)
        for j in range(n):
            a = 2*pi*j/n
            r = (radius + rib_amount*cos(a*ribs)) * f.scale
            verts.append(center + Vector((r*cos(a), r*sin(a), 0)))
    faces = ring_faces(n,len(rings))
    end = len(verts)-n
    faces.extend([tuple(range(n)), tuple(range(end,end+n))])
    f.mesh(name, verts, faces, swatch=swatch, finish=finish)


def mesh_pocket(f):
    """Tapered external net. The near face takes the photo of the net and vial;
    the open, rear-facing mesh is modeled as diagonal strands."""
    rim = spline([(165.7,121.1,-29),(170.7,122.1,-27),(188,122.9,-21),
                  (203.8,122.8,-12),(213.3,120.9,-1),(215.6,119.7,4),
                  (214,118.7,14),(207,117.3,22),(197,116,26),(187,115.6,26),
                  (173.3,117.7,17),(167.2,119.5,-3)], 3)
    # Parameterize along arc length so the mesh openings retain their size.
    perimeter = [f.point(*p) for p in rim]
    cumulative = [0.]
    for i,p in enumerate(perimeter):
        cumulative.append(cumulative[-1] + (perimeter[(i+1)%len(rim)]-p).length)
    def point(s, t):
        wanted = (s % 1)*cumulative[-1]
        i = next((j for j in range(len(rim)) if cumulative[j+1]>=wanted), len(rim)-1)
        mix = (wanted-cumulative[i])/max(1e-9,cumulative[i+1]-cumulative[i])
        x,y,depth = rim[i].lerp(rim[(i+1)%len(rim)],mix)
        left = max(0., min(1., (209-x)/43))
        x += (-6.0 + left*3.7)*max(0., t)**1.9
        y += (70.5 + 23.1*left)*t
        depth *= 1-.15*t
        return f.point(x,y,depth)
    turns = 32
    verts = [point(j/turns,k/6) for k in range(7) for j in range(turns)]
    faces = []
    # Keep the photographed net and the visible bottle in register at the front.
    # The backing ends at the tangent. The opposite side of the pocket is open.
    for j in range(turns):
        s0,s1 = j/turns,(j+1)/turns
        for k in range(6):
            t0,t1 = k/6,(k+1)/6
            corners = [point(s0,t0),point(s1,t0),point(s1,t1),point(s0,t1)]
            normal = (corners[1]-corners[0]).cross(corners[3]-corners[0]).normalized()
            # Ring starts at the seam and proceeds towards the right edge.
            if normal.dot(f.view) > -.035:
                continue
            faces.append((k*turns+j,k*turns+(j+1)%turns,
                          (k+1)*turns+(j+1)%turns,(k+1)*turns+j))
    if faces:
        # A single curved mesh face can be consistently reoriented after the join.
        # Build each panel in the outward winding so that single-sided rendering
        # and projection agree on the reference-facing side.
        faces = [tuple(reversed(q)) for q in faces]
        f.mesh("Net pocket visible lining",verts,faces,swatch=2,closed=False)
    verts,faces = [],[]
    # Physical netting along the opposite half of the cylinder.
    weave_count, rows = 25, 9
    for j in range(weave_count):
        for k in range(rows):
            for d in (-1,1):
                s0 = (j + .5*(k%2)) / weave_count
                s1 = s0 + d*.5/weave_count
                p0,p1 = point(s0,k/rows), point(s1,(k+1)/rows)
                direction = (p1-p0).normalized()
                radial = (point(s0+.002,k/rows)-p0).cross(point(s0,k/rows+.01)-p0).normalized()
                radial.negate()
                if radial.dot(f.view) > .02:
                    continue
                tangent = direction.cross(radial).normalized()
                i = len(verts)
                width = .00056
                for p in (p0,p1):
                    for a in (0,2*pi/3,4*pi/3):
                        verts.append(p + width*(radial*cos(a)+tangent*sin(a)))
                faces.extend((i+r,i+(r+1)%3,i+3+(r+1)%3,i+3+r) for r in range(3))
    if faces:
        f.mesh("Woven open rear netting",verts,faces,swatch=2,
               detail=True, hidden=range(len(faces)))
    for name,start,end in (("Elastic binding at pocket opening",-.012,.107),
                           ("Stitched lower mesh binding",.936,1.015)):
        verts,faces=[],[]
        for i in range(5):
            t = start + (end-start)*i/4
            for j in range(48):
                s = j/48
                p = point(s,t)
                edge = point(s+.001,t)-p
                up = point(s,t+.001)-p
                lift = -edge.cross(up).normalized() * (.0005 + .00035*sin(i*pi/4))
                verts.append(p+lift)
        faces = [tuple(reversed(q)) for q in ring_faces(48,5)]
        f.mesh(name,verts,faces,swatch=2,closed=False)


def build_narcotics(parts, mat):
    f = Frame("narcotics", parts, mat)
    outline = [(50,72),(52,65),(57,61),(68,58.3),(85,57.6),(115,59.3),
               (144,61.9),(156,64.6),(162.7,69.8),(166.3,79),(167.3,94),
               (166.3,131),(165.2,172),(164.2,210),(162.4,223),(158,231.5),
               (150,234.4),(139,234.1),(110,230.3),(79,225.4),(62,221.9),
               (55,217),(51.5,209),(49.4,193),(47.7,153),(47.1,118),(47.9,91)]
    case=shell(f, "Padded zippered case with curved side gusset",outline,-25,(24.1,-10,30),
               bulge=2.5)
    rear_center=Vector((108,145))
    rear_outline=[rear_center+(Vector(p)-rear_center)*.938+Vector((24.1,-10))
                  for p in outline]
    pipe(f,"Sewn reverse panel binding",rear_outline,31.25,.00115,surface=case,photo=False)
    pipe(f, "Bound front panel piping",
         [(50.4,74.3),(53,66.9),(57.4,62.3),(69.8,60.0),(94.3,60.3),
          (129,63),(150.6,65.6),(159.8,71),(164.7,83.6),(165.4,118),
          (164,176),(162.3,216),(158.6,227.9),(149,231.0),(129,229.2),
          (96,224.6),(66,219.6),(56.6,214.1),(52.4,202),(50.2,174),
          (49.1,126)],-27,.00115,surface=case)
    track=pipe(f,"Zipped coil track on gusset",
         [(61,66),(68,58),(85,53.4),(104,52.4),(133,54.6),(155,58.2),
          (170,62.8),(178,73),(181,89),(181.2,128),(180,175),(178.2,205),
          (172.9,218.6),(163,225),(141,225.8),(94,218.1),(74,213),
          (65,198),(62,165),(60,117)],5,.00125,surface=case,photo=False)
    patch(f,"Narrow stitched upper webbing",
          [(50.2,98.9),(71,101.0),(107,104),(145,106.2),(165.2,106.4),
           (164.8,118.9),(144,119.0),(109,116.2),(74,112.2),(50.2,109.7)],
          -28.2,swatch=2,relief=1.0)
    patch(f,"Violet webbing with embroidered paw",
          [(49.6,117.8),(61.4,119.5),(96,123.8),(136,127.3),(164.8,128),
           (165.0,161.7),(151.8,162.6),(114,159.5),(81,155.5),(50,151.1)],
          -29.1,swatch=1,detail=False,relief=1.05)
    for i,(x,y,rx,ry) in enumerate([(68.3,84.1,4.58,5.72),(102.6,86.3,5.24,5.75),
                                    (140.2,88.8,5.8,6.04)]):
        eyelet(f,f"Upper vent eyelet {i+1}",x,y,rx,ry,-28.8)
    rolled_web(f,"Folded carrying loop",[
        (117.9,50.3,147.7,52.3,10,0),(117.6,39.6,147.6,41.3,9.3,0),
        (118.2,29.7,148.2,32.5,10.2,0),(119.8,22.8,150.3,24.8,13.7,0),
        (121.4,20.4,152,21.5,17.6,0),(122.6,20.5,153,22.5,21.2,0),
        (123.8,23.1,153.9,25.4,24.3,0),(124.3,30.8,153.9,33,26.6,0),
        (124.2,40.5,152.5,42.9,25.3,0),(122.1,50.3,150.2,52.7,19,0)
    ],.18,.0017,swatch=2,width_steps=8)
    # Slider, link and doubled fabric pull hang outside the left seam.
    patch(f,"Metal zip slider",[(44.1,84),(45.0,81),(47.3,80.6),(48.1,85),
          (47.3,94),(45.2,94.2),(44.2,91)],-12.4,swatch=3,relief=.9,finish="metal")
    slider_hardware(f,case,track)
    pipe(f,"Zip pull link",[(45.8,89),(46.8,90),(45.7,98),(43.4,105.1),
         (42.3,104.4),(43.4,96.3)],-14.6,.00073,swatch=3,finish="metal")
    patch(f,"Woven zipper pull",[(42.6,100.4),(45.4,100.1),(45.7,116.6),
          (45.1,135.7),(43.1,139.8),(39.1,139.3),(39.7,132),(41.3,115.3)],
          -15.7,swatch=2,relief=1.4)
    bottle_part(f,"Clear sample vial with rolled glass shoulder",[
        (190.6,7,0),(189.4,10.2,0),(186.5,12.2,0),(157,12.5,0),(117.4,13.15,0),
        (112.5,13.05,0),(109.8,11.6,0),(107.4,9.6,0),(104.6,9,0),(103.9,11.1,0),
        (102.8,11.75,0),(101.1,10.6,0),(98.8,10.3,0)],finish="plastic")
    bottle_part(f,"Ribbed violet screw cap",[
        (100.6,12.7,0),(100.1,13.6,.08),(99.2,13.8,.1),(98.5,13.45,.14),
        (89.4,13.7,.24),(88.2,13.75,.18),(87.3,13.46,.08),(86.6,12.82,0),
        (86.4,11.5,0)],n=64,ribs=32,swatch=1)
    mesh_pocket(f)
    f.finish_surfaces()
