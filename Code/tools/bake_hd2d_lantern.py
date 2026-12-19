"""Rebuild the HD-2D stone lantern stamp with Blender in background mode."""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = 28
scene.cycles.use_denoising = False
scene.render.resolution_x = scene.render.resolution_y = 80
scene.render.resolution_percentage = 100
scene.render.film_transparent = True
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.world = bpy.data.worlds.new("Cool sky")
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.45, 0.58, 0.8, 1)
scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0.48

def material(name, rgb, emission=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Roughness"].default_value = 0.83
    bsdf.inputs["Emission Color"].default_value = (*rgb, 1)
    bsdf.inputs["Emission Strength"].default_value = emission
    return m

stone = material("Slate", (0.22, 0.29, 0.30))
moss = material("Moss", (0.20, 0.29, 0.13))
metal = material("Aged copper", (0.13, 0.22, 0.19))
glass = material("Amber", (1, 0.43, 0.10), 1.3)

def box(at, size, mat, bevel=0.025):
    bpy.ops.mesh.primitive_cube_add(size=1, location=at)
    o = bpy.context.object
    o.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    o.data.materials.append(mat)
    if bevel:
        b = o.modifiers.new("Light-catching edge", "BEVEL")
        b.width = bevel
        b.segments = 1
    return o

box((0, 0, 0.13), (1.65, 1.45, 0.26), stone)
box((0, 0, 0.32), (1.30, 1.12, 0.20), moss)
box((0, 0, 0.75), (0.58, 0.58, 0.71), stone)
box((0, 0, 1.17), (1.06, 1.00, 0.18), stone)
box((0, 0, 1.53), (0.58, 0.58, 0.54), glass, 0.015)
for x in (-0.35, 0.35):
    for y in (-0.35, 0.35):
        box((x, y, 1.53), (0.11, 0.11, 0.59), metal, 0.01)
box((0, 0, 1.86), (1.02, 1.00, 0.13), metal)
bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=0.82, radius2=0.17, depth=0.40, location=(0, 0, 2.08), rotation=(0, 0, math.pi / 4))
bpy.context.object.data.materials.append(metal)
box((0, 0, 2.30), (0.19, 0.19, 0.12), stone)

def aim(obj, target):
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()

bpy.ops.object.camera_add(location=(4.2, -7.0, 5.4))
camera = bpy.context.object
aim(camera, (0, 0, 1.04))
camera.data.type = "ORTHO"
camera.data.ortho_scale = 3.45
scene.camera = camera
bpy.ops.object.light_add(type="AREA", location=(-3.5, -4, 6))
light = bpy.context.object
light.data.color = (1.0, 0.76, 0.49)
light.data.energy = 280
light.data.shape = "DISK"
light.data.size = 2.0
aim(light, (0, 0, 1))
dest = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
scene.render.filepath = str(dest)
bpy.ops.render.render(write_still=True)
