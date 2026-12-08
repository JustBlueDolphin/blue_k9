"""Build the four training aids in metres and extract their two game LODs."""
import json
from pathlib import Path
import sys

import bpy
from mathutils import Vector

SCRIPTS = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPTS))
import pouch_mesh
import rigid_props
from materials import FINISHES
from camera_views import VIEWS, orientation

WORK = SCRIPTS.parent / "work"
WORK.mkdir(exist_ok=True)
BUILDERS = {
    "weed": pouch_mesh.build_weed,
    "narcotics": pouch_mesh.build_narcotics,
    "money": rigid_props.build_money,
    "explosives": rigid_props.build_explosives,
}


def extract(parts):
    groups = [[] for _ in FINISHES]
    for part in parts:
        mesh = part.data
        mesh.calc_loop_triangles()
        world = part.matrix_world
        normal_matrix = world.to_3x3().inverted().transposed()
        uv = mesh.uv_layers.active.data
        group = groups[list(FINISHES).index(part.get("finish", "fabric"))]
        for triangle in mesh.loop_triangles:
            for li in triangle.loops:
                vi = mesh.loops[li].vertex_index
                co = world @ mesh.vertices[vi].co
                normal = (normal_matrix @ mesh.corner_normals[li].vector).normalized()
                group.append([*co, *normal, *uv[li].uv])
    return groups


def build(name, builder):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    atlas = bpy.data.images.load(str(WORK / f"{name}_atlas.png"))
    atlas.pack()
    atlas.filepath = f"//{name}_atlas.png"
    materials = {}
    for finish, values in FINISHES.items():
        mat = bpy.data.materials.new(f"{name}_{finish}")
        mat.use_nodes = True
        surface = mat.node_tree.nodes.get("Principled BSDF")
        surface.inputs["Roughness"].default_value = values["roughness"]
        surface.inputs["Metallic"].default_value = values["metallic"]
        surface.inputs["Specular IOR Level"].default_value = min(0.4, values["intensity"])
        tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = atlas
        mat.node_tree.links.new(tex.outputs["Color"], surface.inputs["Base Color"])
        materials[finish] = mat

    parts = []
    builder(parts, materials["fabric"])
    bpy.context.view_layer.update()
    points = [part.matrix_world @ vert.co for part in parts for vert in part.data.vertices]
    low = Vector([min(p[k] for p in points) for k in range(3)])
    high = Vector([max(p[k] for p in points) for k in range(3)])
    origin = Vector(((low.x + high.x) / 2, (low.y + high.y) / 2, low.z))
    for part in parts:
        part.location -= origin
        part.data.materials.clear()
        part.data.materials.append(materials[part.get("finish", "fabric")])
    bpy.context.view_layer.update()
    high_mesh = extract(parts)
    direction, roll, _ = VIEWS[name.removeprefix("blue_k9_")]
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                view = area.spaces.active
                view.shading.color_type = "TEXTURE"
                view.overlay.show_overlays = False
                view.region_3d.view_perspective = "ORTHO"
                view.region_3d.view_rotation = orientation(direction, roll)
                view.region_3d.view_location = (0, 0, (high.z-low.z)/2)
                view.region_3d.view_distance = 0.38
    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / f"{name}.blend"), compress=True, relative_remap=False)

    medium_parts = [part for part in parts if not part.get("detail", False)]
    for part in medium_parts:
        if len(part.data.polygons) < 32:
            continue
        bpy.context.view_layer.objects.active = part
        modifier = part.modifiers.new("Distance LOD", "DECIMATE")
        modifier.ratio = 0.23
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    bpy.context.view_layer.update()
    medium_mesh = extract(medium_parts)
    data = {"high": high_mesh, "medium": medium_mesh}
    (WORK / f"{name}_mesh.json").write_text(json.dumps(data, separators=(",", ":")))
    print(name, {lod: sum(map(len, groups)) // 3 for lod, groups in data.items()})


for suffix, builder in BUILDERS.items():
    build(f"blue_k9_{suffix}", builder)
