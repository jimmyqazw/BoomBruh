"""Builds the boxing glove a character wears while the gloves power-up lasts (T-728).

    Blender -b --factory-startup -P tools/blender/glove_build.py

The origin is the middle of the wrist opening; the glove points up (+Z here, +Y in Godot) and its thumb
faces the front (-Y here, -Z in Godot). It is the same from the left and the right, so both hands share it.
Colours are vertex colours: one surface, one draw call.
"""
import math
import sys
from pathlib import Path

import bpy
import bmesh

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/blender"))
import kit_utils  # noqa: E402

OUT = ROOT / "assets/models/items/boxing_glove/boxing_glove.glb"
RED = (0.72, 0.035, 0.03, 1.0)
DARK = (0.30, 0.008, 0.01, 1.0)
WHITE = (0.90, 0.86, 0.80, 1.0)


def ball(at, size, turn=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, location=at, rotation=turn)
    bpy.context.object.scale = size
    return bpy.context.object


def join(objects):
    bpy.ops.object.select_all(action="DESELECT")
    for thing in objects:
        thing.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return bpy.context.object


def modify(thing, kind, **settings):
    modifier = thing.modifiers.new(kind, kind)
    for name, value in settings.items():
        setattr(modifier, name, value)
    bpy.context.view_layer.objects.active = thing
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def paint(thing, color_of):
    layer = thing.data.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
    for face in thing.data.polygons:
        for loop in face.loop_indices:
            layer.data[loop].color = color_of(thing.data.vertices[thing.data.loops[loop].vertex_index].co, face)
        face.use_smooth = True


def cuff():
    """A lathed sleeve with a white band, closed at both ends."""
    profile = [(0.0, 0.0), (0.060, 0.0), (0.068, 0.006), (0.066, 0.022), (0.069, 0.026), (0.069, 0.052), (0.064, 0.056), (0.062, 0.085), (0.0, 0.085)]
    sides = 16
    mesh = bpy.data.meshes.new("Cuff")
    build = bmesh.new()
    rings = []
    for radius, height in profile:
        if radius == 0.0:
            rings.append([build.verts.new((0.0, 0.0, height))])
        else:
            rings.append([build.verts.new((radius * math.cos(math.tau * i / sides), radius * math.sin(math.tau * i / sides), height)) for i in range(sides)])
    for low, high in zip(rings, rings[1:]):
        for i in range(sides):
            j = (i + 1) % sides
            corners = [low[i % len(low)], low[j % len(low)], high[j % len(high)], high[i % len(high)]]
            build.faces.new(list(dict.fromkeys(corners)))
    bmesh.ops.recalc_face_normals(build, faces=build.faces)
    build.to_mesh(mesh)
    build.free()
    thing = bpy.data.objects.new("Cuff", mesh)
    bpy.context.collection.objects.link(thing)
    paint(thing, lambda at, face: WHITE if 0.024 < face.center.z < 0.054 else (DARK if face.center.z < 0.01 else RED))
    return thing


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    fist = join([
        ball((0.0, 0.004, 0.165), (0.098, 0.090, 0.088)),
        ball((0.0, 0.014, 0.115), (0.078, 0.074, 0.060)),
        ball((0.0, -0.030, 0.185), (0.088, 0.066, 0.062)),
    ])
    modify(fist, "REMESH", mode="VOXEL", voxel_size=0.008)
    modify(fist, "SMOOTH", factor=0.5, iterations=10)
    modify(fist, "DECIMATE", ratio=520.0 / max(sum(len(f.vertices) - 2 for f in fist.data.polygons), 1))
    paint(fist, lambda at, face: RED)
    thumb = join([
        ball((0.0, -0.082, 0.150), (0.034, 0.032, 0.056), (math.radians(-14.0), 0.0, 0.0)),
        ball((0.0, -0.062, 0.112), (0.034, 0.034, 0.040)),
    ])
    modify(thumb, "REMESH", mode="VOXEL", voxel_size=0.006)
    modify(thumb, "SMOOTH", factor=0.5, iterations=8)
    modify(thumb, "DECIMATE", ratio=180.0 / max(sum(len(f.vertices) - 2 for f in thumb.data.polygons), 1))
    # A dark seam where the thumb lies on the fist.
    paint(thumb, lambda at, face: DARK if at.y > -0.066 else RED)
    glove = join([cuff(), fist, thumb])
    glove.name = "BoxingGlove"
    glove.data.name = "BoxingGlove"
    leather = bpy.data.materials.new("Leather")
    leather.use_nodes = True
    shader = next(n for n in leather.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Roughness"].default_value = 0.38
    color = leather.node_tree.nodes.new("ShaderNodeVertexColor")
    color.layer_name = "Color"
    leather.node_tree.links.new(color.outputs["Color"], shader.inputs["Base Color"])
    glove.data.materials.clear()
    glove.data.materials.append(leather)
    print("triangles", sum(len(f.vertices) - 2 for f in glove.data.polygons))
    kit_utils.export_glb(str(OUT))


main()
