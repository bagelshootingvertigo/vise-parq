"""Parq's barrier, flat (2D) in Blender: its box, the red and white arm in one piece, the yellow hub. Renders the arm
going up in 16 frames, 256 x 256 each, transparent: blender -b --factory-startup -P barrier_blend.py -- <out folder>
Frame i shows the arm turned ANGLES[i] degrees up from level (a little past upright at the end, for the bounce).
In every frame the pivot is at pixel (56, 196)."""
import bpy, sys, os, math

OUT = sys.argv[sys.argv.index('--') + 1]
N = 16
ANGLES = [96 * i / (N - 1) for i in range(N)]
PX, PY = 56, 196          # pivot, pixels from the top left
ARM_L, ARM_T = 182, 22    # arm length and thickness, pixels
STRIPES = 6

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = 'BLENDER_WORKBENCH'
scene.display.shading.light = 'FLAT'
scene.display.shading.color_type = 'MATERIAL'
scene.render.film_transparent = True
scene.render.resolution_x = scene.render.resolution_y = 256
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGBA'
scene.view_settings.view_transform = 'Standard'
scene.display.render_aa = '32'

# world units = pixels; y up in Blender, so a pixel row r sits at y = 256 - r
def at(px, py):
    return (px, 256 - py)


def mat(name, rgb):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*[(c / 255) ** 2.2 for c in rgb], 1)
    return m


RED, WHITE, YELLOW, BOX, DARK = (mat('red', (232, 62, 62)), mat('white', (246, 246, 246)), mat('yellow', (255, 201, 40)),
                                 mat('box', (52, 50, 58)), mat('dark', (30, 26, 18)))


def box(name, x0, y0, x1, y1, z, m, bevel=0.0, parent=None):
    """A flat box from pixel (x0, y0) to (x1, y1), round corners of `bevel` pixels."""
    bpy.ops.mesh.primitive_plane_add(size=1)
    o = bpy.context.object
    o.name = name
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    o.scale = (abs(x1 - x0), abs(y1 - y0), 1)
    bx, by = at(cx, cy)
    o.location = (bx, by, z)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0:
        mod = o.modifiers.new('round', 'BEVEL')
        mod.affect = 'VERTICES'
        mod.width = bevel
        mod.segments = 10
    o.data.materials.append(m)
    if parent is not None:
        o.parent = parent
        o.matrix_parent_inverse = parent.matrix_world.inverted()
    return o


def disc(name, px, py, r, z, m, parent=None):
    bpy.ops.mesh.primitive_circle_add(vertices=64, radius=r, fill_type='NGON')
    o = bpy.context.object
    o.name = name
    x, y = at(px, py)
    o.location = (x, y, z)
    o.data.materials.append(m)
    if parent is not None:
        o.parent = parent
        o.matrix_parent_inverse = parent.matrix_world.inverted()
    return o


# the box under the pivot, with a yellow band
box('box', PX - 26, PY - 18, PX + 26, 252, 0, BOX, bevel=8)
box('band', PX - 26, PY + 32, PX + 26, PY + 40, 0.5, YELLOW)

# the arm: one piece turning round the pivot (an empty), its stripes joined, a round tip
pivot = bpy.data.objects.new('pivot', None)
scene.collection.objects.link(pivot)
pivot.location = (*at(PX, PY), 0)
seg = ARM_L / STRIPES
for i in range(STRIPES):
    x0 = PX + i * seg
    box('arm%d' % i, x0 - (0.5 if i else 0), PY - ARM_T / 2, x0 + seg + 0.5, PY + ARM_T / 2, 1, RED if i % 2 == 0 else WHITE,
        parent=pivot)
disc('tip', PX + ARM_L, PY, ARM_T / 2, 1.0, RED if (STRIPES - 1) % 2 == 0 else WHITE, parent=pivot)

# the hub over the arm's root
disc('hub', PX, PY, 19, 2, YELLOW)
disc('hub_in', PX, PY, 7, 3, DARK)

cam_data = bpy.data.cameras.new('cam')
cam_data.type = 'ORTHO'
cam_data.ortho_scale = 256
cam = bpy.data.objects.new('cam', cam_data)
scene.collection.objects.link(cam)
cam.location = (128, 128, 50)
scene.camera = cam

os.makedirs(OUT, exist_ok=True)
for i, a in enumerate(ANGLES):
    pivot.rotation_euler = (0, 0, math.radians(a))
    scene.render.filepath = os.path.join(OUT, 'barrier_%02d.png' % i)
    bpy.ops.render.render(write_still=True)
print('barrier frames:', N, ANGLES)
