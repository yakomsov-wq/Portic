"""Обложки Portic. Все сцены собраны из примитивов прямо здесь, без сторонних моделей и текстур.

    python art/covers.py <сцена|all> <папка> [ширина в процентах]

Для каждой сцены выходят два кадра: tall (айфон, 1170x2532) и wide (айпад, 2048x1436).
"""
import bpy, math, random, sys, os
from mathutils import Vector


def srgb(h, a=1.0):
    h = h.lstrip('#')
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple((x / 12.92 if x <= .04045 else ((x + .055) / 1.055) ** 2.4) for x in c) + (a,)


def mat(color, rough=.4, metal=0., emit=0., coat=0., glass=0., name='m'):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = srgb(color)
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal
    b.inputs['Coat Weight'].default_value = coat
    b.inputs['Coat Roughness'].default_value = .08
    b.inputs['Transmission Weight'].default_value = glass
    if emit:
        b.inputs['Emission Color'].default_value = srgb(color)
        b.inputs['Emission Strength'].default_value = emit
    return m


def bands(m, stops, axis=2, noise=0., scale=1.):
    """Цвет полосами вдоль оси объекта: маяк, кольца, планета, небо."""
    nt = m.node_tree
    co = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    src = co.outputs['Generated']
    if noise:
        tex = nt.nodes.new('ShaderNodeTexNoise')
        tex.inputs['Scale'].default_value = scale
        mix = nt.nodes.new('ShaderNodeVectorMath')
        mul = nt.nodes.new('ShaderNodeVectorMath')
        mul.operation = 'SCALE'
        mul.inputs['Scale'].default_value = noise
        nt.links.new(src, tex.inputs['Vector'])
        nt.links.new(tex.outputs['Color'], mul.inputs[0])
        nt.links.new(src, mix.inputs[0])
        nt.links.new(mul.outputs[0], mix.inputs[1])
        src = mix.outputs[0]
    nt.links.new(src, sep.inputs[0])
    nt.links.new(sep.outputs[axis], ramp.inputs[0])
    r = ramp.color_ramp
    while len(r.elements) > 1:
        r.elements.remove(r.elements[0])
    r.elements[0].position, r.elements[0].color = stops[0][0], srgb(stops[0][1])
    for p, c in stops[1:]:
        r.elements.new(p).color = srgb(c)
    nt.links.new(ramp.outputs[0], nt.nodes['Principled BSDF'].inputs['Base Color'])
    return ramp


def add(op, m=None, smooth=True, bevel=0., **kw):
    op(**kw)
    o = bpy.context.object
    if m:
        o.data.materials.append(m)
    if bevel:
        b = o.modifiers.new('b', 'BEVEL')
        b.width, b.segments = bevel, 6
    if smooth and o.type == 'MESH':
        for p in o.data.polygons:
            p.use_smooth = True
    return o


M = bpy.ops.mesh


def box(loc, size, m, rot=(0, 0, 0), bevel=.12):
    o = add(M.primitive_cube_add, None, size=1, location=loc, rotation=rot)
    o.scale = size if hasattr(size, '__len__') else (size,) * 3
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    b = o.modifiers.new('b', 'BEVEL')
    b.width, b.segments = bevel, 8
    o.data.materials.append(m)
    return o


def ball(loc, r, m, scale=(1, 1, 1)):
    o = add(M.primitive_uv_sphere_add, m, radius=r, location=loc, segments=96, ring_count=48)
    o.scale = scale
    return o


def ring(loc, R, r, m, rot=(0, 0, 0)):
    return add(M.primitive_torus_add, m, location=loc, major_radius=R, minor_radius=r, rotation=rot,
               major_segments=128, minor_segments=32)


def rod(a, b, r, m):
    a, b = Vector(a), Vector(b)
    o = add(M.primitive_cylinder_add, m, radius=r, depth=(b - a).length, location=(a + b) / 2, vertices=48)
    o.rotation_euler = (b - a).to_track_quat('Z', 'Y').to_euler()
    return o


def lathe(profile, m, loc=(0, 0, 0), steps=96, subdiv=2):
    """Тело вращения по профилю [(радиус, высота), ...]."""
    v, f, n = [], [], len(profile)
    for i in range(steps):
        a = 2 * math.pi * i / steps
        v += [(r * math.cos(a), r * math.sin(a), z) for r, z in profile]
    for i in range(steps):
        for j in range(n - 1):
            k = (i + 1) % steps
            f.append((i * n + j, k * n + j, k * n + j + 1, i * n + j + 1))
    me = bpy.data.meshes.new('lathe')
    me.from_pydata(v, [], f)
    o = bpy.data.objects.new('lathe', me)
    o.location = loc
    bpy.context.collection.objects.link(o)
    me.materials.append(m)
    for p in me.polygons:
        p.use_smooth = True
    if subdiv:
        s = o.modifiers.new('s', 'SUBSURF')
        s.levels = s.render_levels = subdiv
    return o


def text(s, loc, size, m, rot=(math.pi / 2, 0, 0), depth=.05):
    bpy.ops.object.text_add(location=loc, rotation=rot)
    o = bpy.context.object
    o.data.body = s
    o.data.font = bpy.data.fonts.load('/font.ttf')
    o.data.size = size
    o.data.align_x, o.data.align_y = 'CENTER', 'CENTER'
    o.data.extrude, o.data.bevel_depth, o.data.bevel_resolution = depth, .012, 3
    o.data.materials.append(m)
    return o


def area(loc, target, size, power, color='#ffffff'):
    bpy.ops.object.light_add(type='AREA', location=loc)
    o = bpy.context.object
    o.data.size, o.data.energy, o.data.color = size, power, srgb(color)[:3]
    o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    return o


def sun(rot, power, color='#ffffff', angle=.05):
    bpy.ops.object.light_add(type='SUN', rotation=rot)
    d = bpy.context.object.data
    d.energy, d.color, d.angle = power, srgb(color)[:3], angle


def world(stops, strength=1.):
    """Вертикальный градиент неба: 0 это горизонт, 1 это зенит."""
    w = bpy.data.worlds.new('w')
    bpy.context.scene.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = nt.nodes['Background']
    co = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    nt.links.new(co.outputs['Generated'], sep.inputs[0])
    nt.links.new(sep.outputs['Z'], ramp.inputs[0])
    nt.links.new(ramp.outputs[0], bg.inputs[0])
    bg.inputs[1].default_value = strength
    r = ramp.color_ramp
    r.elements[0].position, r.elements[0].color = stops[0][0], srgb(stops[0][1])
    r.elements[1].position, r.elements[1].color = stops[-1][0], srgb(stops[-1][1])
    for p, c in stops[1:-1]:
        r.elements.new(p).color = srgb(c)


def floor(m, z=0, size=400):
    return add(M.primitive_plane_add, m, size=size, location=(0, 0, z))


def rough_mesh(o, strength, scale, levels=5, kind='CLOUDS'):
    s = o.modifiers.new('s', 'SUBSURF')
    s.subdivision_type = 'SIMPLE'
    s.levels = s.render_levels = levels
    t = bpy.data.textures.new('t', kind)
    t.noise_scale = scale
    if kind == 'CLOUDS':
        t.noise_depth = 5
    d = o.modifiers.new('d', 'DISPLACE')
    d.texture, d.strength, d.texture_coords = t, strength, 'GLOBAL'


def water(color, rough=.12, bump=.25, scale=1.2):
    m = mat(color, rough=rough, coat=.4)
    nt = m.node_tree
    n = nt.nodes.new('ShaderNodeTexNoise')
    n.inputs['Scale'].default_value, n.inputs['Detail'].default_value = scale, 6
    co = nt.nodes.new('ShaderNodeTexCoord')
    b = nt.nodes.new('ShaderNodeBump')
    b.inputs['Strength'].default_value = bump
    nt.links.new(co.outputs['Object'], n.inputs['Vector'])
    nt.links.new(n.outputs[0], b.inputs['Height'])
    nt.links.new(b.outputs[0], nt.nodes['Principled BSDF'].inputs['Normal'])
    return m


def stars(n, seed, spread=60, depth=70, z=20, size=(.03, .09)):
    random.seed(seed)
    m = mat('#ffffff', emit=3)
    for _ in range(n):
        add(M.primitive_ico_sphere_add, m, radius=random.uniform(*size), subdivisions=1,
            location=(random.uniform(-spread, spread), depth, random.uniform(-spread, spread) + z))


# --- Сцены. Возвращают: точка взгляда, позиция камеры, ширина кадра (м) для tall и высота для wide.

def scene_2048():
    world([(0, '#f6b04e'), (.25, '#f08a3c'), (1, '#c9452c')], 1.0)
    floor(mat('#e8863a', rough=.35, coat=.3))
    cream, sand, orange = mat('#f3e7d3', .3, coat=.5), mat('#f1d3a0', .3, coat=.5), mat('#ef8447', .3, coat=.5)
    red, gold = mat('#e4553a', .28, coat=.6), mat('#f2bf35', .22, coat=.8)
    white, brown = mat('#fffaf0', .35), mat('#6f5d50', .4)
    def tile(s, x, y, z, a, m, tm, rz, rx=0, ts=None):
        o = box((x, y, z), a, m, (rx, 0, rz), bevel=a * .13)
        t = text(s, (0, 0, 0), ts or a * .62, tm)
        t.parent = o
        t.location = (0, -a / 2 - .005, a * .06 if len(s) > 3 else 0)
    tile('2048', 0, 0, 1.15, 2.3, gold, white, -.22, ts=.86)
    tile('8', -1.72, -1.0, .55, 1.1, orange, white, .32)
    tile('4', 1.35, -1.35, .5, 1.0, sand, brown, -.5)
    tile('16', -.35, .1, 2.98, 1.35, red, white, .2, ts=.74)
    tile('2', .72, -.1, 2.66, .72, cream, brown, -.55)
    tile('2', -.25, -2.2, .33, .66, cream, brown, .12)
    area((-6, -7, 9), (0, 0, 1), 5, 1300, '#fff0d8')
    area((7, -3, 4), (0, 0, 1), 4, 380, '#ffb27a')
    return (0, 0, 1.6), (0, -14, 3.6), 5.4, 7.0


def scene_breaklock():
    world([(0, '#3a2f8f'), (.3, '#4a38a8'), (1, '#1c1650')], .9)
    floor(mat('#3b2f92', rough=.3, coat=.4))
    body, chrome = mat('#ec5f97', .28, coat=.7), mat('#e9e6f2', .14, metal=1)
    dot, glow = mat('#fff4ea', .3, coat=.6), mat('#2fdcf2', .4, emit=1.5)
    box((0, 0, 1.7), (3.2, 1.25, 2.9), body, bevel=.42)
    for x in (-1, 1):
        rod((x, 0, 3.0), (x, 0, 4.1), .2, chrome)
    arc = ring((0, 0, 4.1), 1.0, .2, chrome, rot=(math.pi / 2, 0, 0))
    b = arc.modifiers.new('cut', 'BOOLEAN')
    cutter = box((0, 0, 2.9), (4, 2, 2.4), chrome, bevel=0)
    cutter.hide_render = True
    b.object = cutter
    pos = lambda i: ((i % 3 - 1) * .82, -.68, 1.7 - (i // 3 - 1) * .82)
    path = [0, 1, 4, 3, 6, 7, 8]
    for i in range(9):
        ball(pos(i), .19 if i not in path else .24, glow if i in path else dot)
    for a, c in zip(path, path[1:]):
        rod(pos(a), pos(c), .095, glow)
    ball((-2.15, -1.3, .42), .42, mat('#ffd15c', .25, coat=.7))
    ball((2.1, -1.0, .3), .3, dot)
    area((-6, -7, 9), (0, 0, 2), 4, 1100, '#ffe6f2')
    area((7, -2, 5), (0, 0, 2), 4, 500, '#8fb7ff')
    return (0, 0, 2.45), (1.6, -15, 3.6), 5.3, 8.2


def scene_radius():
    world([(0, '#0d1236'), (.45, '#0a0c26'), (1, '#04050f')], 1.0)
    stars(420, 7, size=(.04, .11))
    white, cyan = mat('#ffffff', .3, coat=.6, emit=.25), mat('#22d9ee', .3, emit=2.2)
    pink, lime = mat('#ff4f8b', .3, emit=2.0), mat('#b7f04a', .3, emit=1.6)
    shot = mat('#fff3c4', emit=7)
    d = Vector((.62, -.25, .74)).normalized()
    for k in range(3):
        a = math.atan2(d.z, d.x) + k * 2 * math.pi / 3
        box((.52 * math.cos(a), 0, .52 * math.sin(a)), .86, white, (0, -a + math.pi / 4, 0), bevel=.1)
    ball((0, 0, 0), .52, white)
    for t in (1.7, 2.7, 3.7):
        p = d * t
        rod(p, p + d * .55, .07, shot)
    def enemy(x, y, z, r, m, tilt):
        ring((x, y, z), r, r * .13, m, (math.pi / 2 + tilt, 0, tilt))
        ball((x, y, z), r * .34, m)
    enemy(2.05, 3.0, 3.6, .9, pink, .35)
    enemy(-1.9, 2.0, 1.9, .72, cyan, -.4)
    enemy(-1.5, -1.5, -1.75, .6, cyan, .5)
    enemy(1.75, 1.0, -1.5, .5, lime, -.3)
    enemy(-3.2, 7, 4.6, .8, lime, .2)
    enemy(3.6, 8, -4.2, .9, cyan, .3)
    ball((-5.5, 26, -9), 6.5, mat('#3b3fb5', .6))
    area((-5, -7, 6), (0, 0, 0), 4, 900, '#dfe6ff')
    area((5, -2, -4), (0, 0, 0), 3, 500, '#ff6fa5')
    return (0, 0, .7), (0, -15, .2), 5.6, 7.6


# --- Сцены демо-каталога: только для скриншот-тестов, в приложение не попадают.

def scene_lighthouse():
    world([(0, '#e8a866'), (.05, '#dd8f68'), (.14, '#a572a4'), (.26, '#4f66b4'), (1, '#223c86')], 1.0)
    floor(water('#4a2f2a', .16, .5, .9))
    m = mat('#ffffff', .45)
    r = bands(m, [(0, '#e8502f'), (.249, '#e8502f'), (.25, '#efe6df'), (.499, '#efe6df'), (.5, '#e04b34'),
                  (.749, '#e04b34'), (.75, '#efe6df')])
    r.color_ramp.interpolation = 'CONSTANT'
    lathe([(.86, 0), (.8, 1), (.72, 2.4), (.64, 3.9), (.6, 4.6)], m, (0, 0, 1.3), subdiv=1)
    red = mat('#c23b43', .35, coat=.4)
    lathe([(0, 0), (.82, 0), (.86, .12), (.8, .22), (0, .22)], red, (0, 0, 5.88), subdiv=0)
    ring((0, 0, 6.45), .82, .03, red)
    lathe([(.36, 0), (.36, .75)], mat('#fff4d6', emit=9), (0, 0, 6.08), subdiv=0)
    lathe([(.62, 0), (.02, .85)], red, (0, 0, 6.8), subdiv=0)
    box((.1, -.72, 3.95), (.2, .16, .38), mat('#2b2433', .5), bevel=.02)
    rock = add(M.primitive_ico_sphere_add, mat('#5d3d31', .9), radius=1.9, subdivisions=4, location=(0, .2, .15))
    rock.scale = (1.75, 1.2, .78)
    rough_mesh(rock, .7, .8, 3)
    beam = mat('#fff0d0', emit=.55)
    nt = beam.node_tree
    mix, tr, lw = nt.nodes.new('ShaderNodeMixShader'), nt.nodes.new('ShaderNodeBsdfTransparent'), nt.nodes.new('ShaderNodeLayerWeight')
    lw.inputs[0].default_value = .35
    nt.links.new(lw.outputs['Facing'], mix.inputs[0])
    em = nt.nodes.new('ShaderNodeEmission'); em.inputs[0].default_value = srgb('#e9dcc8'); em.inputs[1].default_value = .7
    nt.links.new(em.outputs[0], mix.inputs[1]); nt.links.new(tr.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], nt.nodes['Material Output'].inputs[0])
    for sx in (-1, 1):
        c = add(M.primitive_cone_add, beam, radius1=1.7, radius2=.12, depth=9, location=(sx * 4.8, -.3, 6.45 + sx * -.25), vertices=96, end_fill_type='NOTHING')
        c.rotation_euler = (0, -sx * math.pi / 2 + .06, 0)
    sun((math.radians(62), 0, math.radians(-42)), 2.6, '#ffd2a0', .1)
    return (0, 0, 4.2), (0, -19, 3.4), 6.6, 10.6


def scene_pawns():
    world([(0, '#1f5a3d'), (.4, '#1d5238'), (1, '#0f2e20')], 1.0)
    m = mat('#ffffff', .22, coat=.3)
    nt = m.node_tree
    ch, co = nt.nodes.new('ShaderNodeTexChecker'), nt.nodes.new('ShaderNodeTexCoord')
    ch.inputs['Color1'].default_value, ch.inputs['Color2'].default_value = srgb('#1c7350'), srgb('#e9e3d4')
    ch.inputs['Scale'].default_value = 1 / 1.3
    nt.links.new(co.outputs['Object'], ch.inputs['Vector'])
    nt.links.new(ch.outputs[0], nt.nodes['Principled BSDF'].inputs['Base Color'])
    f = floor(m, size=60)
    f.location = (.65, 0, 0)
    prof = [(0, 0), (1.0, 0), (1.08, .12), (1.02, .3), (.72, .55), (.5, 1.1), (.36, 1.9), (.32, 2.2), (.62, 2.3), (.62, 2.38), (.3, 2.45), (0, 2.45)]
    def pawn(x, y, mm):
        lathe(prof, mm, (x, y, 0), subdiv=1)
        ball((x, y, 2.95), .58, mm)
    pawn(0, 0, mat('#eee6d6', .3, coat=.4))
    red = mat('#a8232c', .16, coat=.9)
    for x, y in ((-1.75, 3), (1.75, 3), (-4.6, 5.5), (4.6, 5.5)):
        pawn(x, y, red)
    area((-6, -5, 9), (0, 0, 1.5), 1.5, 1500, '#fff1da')
    area((6, -6, 4), (0, 0, 1), 4, 200, '#cfffe6')
    return (0, 0, 1.7), (0, -13, 3.1), 4.9, 6.2


def scene_planet():
    world([(0, '#050507'), (1, '#050507')], 1.0)
    stars(260, 3, size=(.05, .13))
    m = mat('#ffffff', .7)
    bands(m, [(0, '#8a5a3a'), (.2, '#d8a878'), (.32, '#f3d9b0'), (.42, '#d99a68'), (.5, '#f6e2c0'), (.6, '#e0ab7c'), (.72, '#f7e6cb'), (.85, '#cf9468'), (1, '#8c6246')], noise=.05, scale=2)
    p = ball((0, 0, 0), 1.75, m)
    p.rotation_euler = (.2, -.34, 0)
    cols = ['#cfe3f2', '#7fa9c9', '#a9c8de', '#5b7f9d', '#c3d6e4', '#2a2f38', '#b8a99c', '#8f8078', '#d6c9bd', '#6f655f']
    R = 2.35
    for i in range(30):
        w = .045 + .035 * ((i * 7) % 3)
        if i in (15, 16):
            R += .05
        a = add(M.primitive_circle_add, None, vertices=256, radius=R, fill_type='NOTHING')
        s = a.modifiers.new('sk', 'SCREW'); s.angle = 0; s.screw_offset = 0
        bpy.data.objects.remove(a)
        o = lathe([(R, 0), (R + w * .9, 0)], mat(cols[(i // 3) % len(cols)], .7), steps=256, subdiv=0)
        o.rotation_euler = (.2, -.36, 0)
        R += w
    sun((math.radians(60), 0, math.radians(-48)), 4.2, '#fff3e0', .02)
    return (0, 0, 0), (0, -15, 4.2), 7.4, 7.4


def scene_stones():
    world([(0, '#e6d9c6'), (.06, '#1f7f7c'), (.4, '#17706e'), (1, '#0d4a4a')], 1.0)
    sand = floor(mat('#d9c8b2', .85), size=60)
    rough_mesh(sand, .25, 2.5, 7)
    z = .1
    random.seed(4)
    for r, h, c in ((1.55, .62, '#2f9ea3'), (1.2, .5, '#b5a24a'), (.85, .42, '#c9b8b6'), (.48, .42, '#c25a4a')):
        o = ball((random.uniform(-.12, .12), 0, z + h), 1, mat(c, .55), (r, r * .85, h))
        o.rotation_euler = (0, random.uniform(-.09, .09), random.random())
        z += 2 * h * .93
    area((-6, -6, 8), (0, 0, 1), 3, 1100, '#fff3df')
    area((6, -4, 4), (0, 0, 1), 4, 250, '#bfeaea')
    return (0, 0, 1.9), (0, -13, 2.6), 4.9, 6.8


def scene_dunes():
    world([(0, '#e9c98f'), (.1, '#d9c3a0'), (.35, '#7fa3b8'), (1, '#3f6f93')], 1.0)
    d = floor(mat('#d9a860', .8), size=90)
    rough_mesh(d, 2.6, 7, 8)
    box((0, 0, 2.2), (.9, .5, 5.2), mat('#3a2a22', .25, coat=.5), bevel=.05)
    sun((math.radians(66), 0, math.radians(-55)), 4.2, '#ffdca8', .02)
    return (0, 0, 2.2), (0, -22, 4.5), 9.5, 9


SCENES = {k[6:]: v for k, v in list(globals().items()) if k.startswith('scene_')}


def render(name, out, percent):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    look, cam, tall_w, wide_h = SCENES[name]()
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples, sc.cycles.use_denoising = 128, True
    sc.cycles.use_adaptive_sampling, sc.cycles.adaptive_threshold = True, .02
    sc.view_settings.view_transform = 'Standard'
    sc.render.resolution_percentage = percent
    sc.render.image_settings.file_format = 'PNG'
    data = bpy.data.cameras.new('c')
    c = bpy.data.objects.new('c', data)
    sc.collection.objects.link(c)
    sc.camera = c
    c.location = cam
    v = Vector(look) - Vector(cam)
    c.rotation_euler = v.to_track_quat('-Z', 'Y').to_euler()
    data.sensor_width = data.sensor_height = 36
    data.clip_end = 500
    for kind, (w, h) in (('tall', (1170, 2532)), ('wide', (2048, 1436))):
        sc.render.resolution_x, sc.render.resolution_y = w, h
        if kind == 'tall':      # предмет чуть выше середины: снизу ляжет панель с текстом
            data.sensor_fit, data.lens = 'HORIZONTAL', 36 * v.length / tall_w
            data.shift_x, data.shift_y = 0, -.12 * h / w
        else:                   # предмет справа: слева сайдбар и название
            data.sensor_fit, data.lens = 'VERTICAL', 36 * v.length / wide_h
            data.shift_x, data.shift_y = -.15 * w / h, -.13
        sc.render.filepath = os.path.join(out, f'{name}-{kind}.png')
        bpy.ops.render.render(write_still=True)


if __name__ == '__main__':
    what, out = sys.argv[1], sys.argv[2]
    percent = int(sys.argv[3]) if len(sys.argv) > 3 else 100
    for n in (SCENES if what == 'all' else what.split(',')):
        print('render', n, flush=True)
        render(n, out, percent)
