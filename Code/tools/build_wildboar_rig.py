"""Original wild boar of the plains. Pure procedural mesh and weighted bones.
Blender 4.3: blender -b --factory-startup -t 2 -P Code/tools/build_wildboar_rig.py -- /output
No external assets. +Y is forward, Z up.
"""
import bpy, sys, math, os
from mathutils import Vector, Quaternion
from math import sin,cos,pi
from pathlib import Path
OUT=Path(sys.argv[sys.argv.index('--')+1]).resolve()
OUT.mkdir(parents=True,exist_ok=True)
bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
scene=bpy.context.scene; scene.render.fps=24
def material(name,h,rough=.85):
    rgb=[int(h[i:i+2],16)/255 for i in (0,2,4)]
    rgb=[v/12.92 if v<=.04045 else ((v+.055)/1.055)**2.4 for v in rgb]
    m=bpy.data.materials.new(name);m.diffuse_color=(*rgb,1);m.use_nodes=True
    bs=m.node_tree.nodes.get('Principled BSDF');bs.inputs['Base Color'].default_value=(*rgb,1);bs.inputs['Roughness'].default_value=rough
    return m

hide=material('Warm umber coat','806451')
shadow=material('Deep hide','493b38')
belly=material('Dusty chest','ae8763')
mane=material('Charcoal bristles','362e32')
snout=material('Muted rose snout','b77f70')
nose=material('Nostril','3b2929')
hoof=material('Cloven hoof','342e30')
ivory=material('Worn ivory tusks','e2d1a9')
ear=material('Inner ear','a26059')
eye=material('Dark eye','1e2225',.35)
parts=[]
def mesh(name,verts,faces,mat,bone,weights=None):
    me=bpy.data.meshes.new(name);me.from_pydata(verts,[],faces);me.update()
    o=bpy.data.objects.new(name,me);scene.collection.objects.link(o);o.data.materials.append(mat)
    if weights:
        groups={b:o.vertex_groups.new(name=b) for b in weights}
        for b,vals in weights.items():
            for i,w in enumerate(vals):
                if w>0:groups[b].add([i],w,'REPLACE')
    else:
        g=o.vertex_groups.new(name=bone);g.add(list(range(len(verts))),1.,'REPLACE')
    parts.append(o);return o
def ellipsoid(name,center,scale,mat,bone,seg=12,rings=7):
    x,y,z=center;a,b,c=scale
    v=[(x,y,z+c)]
    for j in range(1,rings):
        t=pi*j/rings
        for k in range(seg):
            p=2*pi*k/seg
            v.append((x+a*sin(t)*cos(p),y+b*sin(t)*sin(p),z+c*cos(t)))
    bot=len(v);v.append((x,y,z-c));f=[]
    for k in range(seg):f.append((0,1+k,1+(k+1)%seg))
    for j in range(rings-2):
        for k in range(seg):
            a0=1+j*seg+k;b0=1+j*seg+(k+1)%seg
            f.append((a0,a0+seg,b0+seg,b0))
    for k in range(seg):f.append((bot,1+(rings-2)*seg+(k+1)%seg,1+(rings-2)*seg+k))
    return mesh(name,v,f,mat,bone)
def limb(name,p,q,width,mat,bone,weights=None):
    p,q=Vector(p),Vector(q);vec=q-p;axis=vec.normalized()
    s=axis.cross(Vector((0,1,0)))
    if s.length<.001:s=axis.cross(Vector((1,0,0)))
    s.normalize();t=axis.cross(s).normalized();v=[];f=[]
    for j,(u,r) in enumerate([(0,.6),(.14,1),(.48,.92),(.84,.76),(1,.52)]):
        for k in range(8):
            a=k*pi/4;v.append(tuple(p+vec*u+(s*cos(a)+t*sin(a))*width*r))
    for j in range(4):
        for k in range(8):f.append((j*8+k,j*8+(k+1)%8,(j+1)*8+(k+1)%8,(j+1)*8+k))
    f.extend([tuple(range(7,-1,-1)),tuple(32+k for k in range(8))])
    return mesh(name,v,f,mat,bone)

# Broad shoulders higher than hips. A sloping bristled back and long wedge
# snout distinguish a wild pig from the turtle and from the old chicken.
ellipsoid('胸肩',(0,.32,.89),(.50,.68,.62),hide,'body',14,8)
ellipsoid('后躯',(0,-.46,.79),(.43,.70,.48),hide,'body',14,8)
ellipsoid('腹',(0,-.05,.53),(.38,.72,.26),belly,'body',12,6)
ellipsoid('颈项',(0,.83,.93),(.34,.45,.36),shadow,'body',12,7)
ellipsoid('头',(0,1.05,.91),(.35,.43,.35),hide,'head',14,7)
ellipsoid('长吻',(0,1.39,.76),(.24,.41,.20),hide,'head',12,6)
ellipsoid('鼻盘',(0,1.72,.77),(.24,.105,.16),snout,'head',12,6)
ellipsoid('下颚',(0,1.42,.60),(.22,.32,.11),shadow,'jaw',12,5)
for side in [-1,1]:
    ellipsoid('鼻孔',(side*.105,1.816,.80),(.060,.020,.037),nose,'head',8,4)
    ellipsoid('眼窝',(side*.295,1.13,1.00),(.080,.11,.08),shadow,'head',8,5)
    ellipsoid('眼',(side*.353,1.15,1.01),(.026,.055,.035),eye,'head',8,5)
    ellipsoid('眼光',(side*.372,1.17,1.027),(.011,.019,.014),ivory,'head',6,4)
    # Tusk tapers from jaw forwards then upwards, visibly ivory at 96px.
    pts=[(side*.18,1.42,.57),(side*.29,1.50,.58),(side*.32,1.60,.69),(side*.30,1.63,.80)]
    for j in range(len(pts)-1):
        limb('獠牙',pts[j],pts[j+1],(.061,.045,.029)[j],ivory,'jaw')
    # Faceted, independently posed pointed ears.
    x=side*.22
    vertices=[(x,.83,1.12),(side*.44,.77,1.45),(side*.31,1.04,1.42),(side*.13,1.04,1.15),(side*.18,.88,1.19)]
    mesh('尖耳',vertices,[(0,1,4),(1,2,4),(2,3,4),(3,0,4),(0,3,2,1)],hide,'ear_'+('L' if side<0 else 'R'))
    inner=[(side*.24,.87,1.21),(side*.395,.81,1.39),(side*.31,1.00,1.34)]
    mesh('耳内',inner,[(0,1,2)],ear,'ear_'+('L' if side<0 else 'R'))
# Jagged strip of individually shaped bristles along the shoulder spine.
for i in range(11):
    y=-.70+i*.145
    z=1.20+.24*math.exp(-((y-.25)/.48)**2)
    w=.10+.028*sin(i*1.8)
    v=[(-w,y-.07,z-.13),(w,y-.07,z-.13),(w,y+.075,z-.13),(-w,y+.075,z-.13),(0,y-.12,z+.19+.055*sin(i*2))]
    mesh('脊鬃',v,[(0,1,4),(1,2,4),(2,3,4),(3,0,4),(0,3,2,1)],mane,'body')
limb('短尾',(0,-1.02,.90),(0,-1.40,.98),.065,shadow,'tail')
ellipsoid('尾梢',(0,-1.42,.98),(.085,.11,.065),mane,'tail',8,4)

arm=bpy.data.armatures.new('WildBoarSkeleton');rig=bpy.data.objects.new('WildBoarRig',arm);scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active=rig;rig.select_set(True);bpy.ops.object.mode_set(mode='EDIT')
def bone(n,p,q,parent=None):
    b=arm.edit_bones.new(n);b.head=p;b.tail=q
    if parent:b.parent=arm.edit_bones[parent]
    return b
bone('root',(0,0,0),(0,0,.30))
bone('body',(0,0,.80),(0,.65,.82),'root')
bone('head',(0,.79,.93),(0,1.47,.78),'body')
bone('jaw',(0,1.04,.67),(0,1.67,.60),'head')
bone('tail',(0,-1.02,.90),(0,-1.40,.98),'body')
bone('ear_L',(-.22,.91,1.14),(-.37,.81,1.43),'head')
bone('ear_R',(.22,.91,1.14),(.37,.81,1.43),'head')
legs=[]
for tag,y,z in [('front',.44,.69),('rear',-.65,.65)]:
    for side,lab in [(-1,'L'),(1,'R')]:
        u=tag+'_'+lab+'_upper';l=tag+'_'+lab+'_lower'
        hip=(side*.31,y,z);knee=(side*.30,y-(.07 if tag=='front' else -.10),.34);foot=(side*.31,y+.07,.09)
        bone(u,hip,knee,'body');bone(l,knee,foot,u);legs.append((tag,side,u,l,hip,knee,foot))
bpy.ops.object.mode_set(mode='OBJECT')
for tag,side,u,l,hip,knee,foot in legs:
    limb('腿上段',hip,knee,.145 if tag=='front' else .17,hide,u)
    limb('腿下段',knee,foot,.092,shadow,l)
    for j in [-1,1]:
        ellipsoid('分趾',(foot[0]+j*.047,foot[1]+.035,.065),(.050,.12,.065),hoof,l,8,5)
bpy.ops.object.select_all(action='DESELECT')
for o in parts:o.select_set(True)
bpy.context.view_layer.objects.active=parts[0];bpy.ops.object.join()
o=bpy.context.object;o.name='WildBoarSkinnedMesh';o.parent=rig
mod=o.modifiers.new('Wild boar skin','ARMATURE');mod.object=rig
bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.select_all(action='SELECT');bpy.ops.mesh.normals_make_consistent(inside=False);bpy.ops.object.mode_set(mode='OBJECT')
def rz(n,axis,ang):
    pb=rig.pose.bones[n];local=pb.bone.matrix_local.to_3x3().inverted()@Vector(axis)
    pb.rotation_quaternion=pb.rotation_quaternion@Quaternion(local.normalized(),ang)
def pose(name,t):
    for pb in rig.pose.bones:
        pb.rotation_mode='QUATERNION';pb.rotation_quaternion=Quaternion();pb.location=(0,0,0);pb.scale=(1,1,1)
    def lift(v):rig.pose.bones['root'].location=rig.pose.bones['root'].bone.matrix_local.to_3x3().inverted()@Vector((0,0,v))
    if name in ('idle','walk'):
        wave=sin(2*pi*t);amount=1.0 if name=='walk' else 0.
        lift(.026*abs(wave)*amount)
        rz('head',(1,0,0),.12*sin(2*pi*t) if name=='idle' else .045*wave)
        rz('tail',(0,0,1),.15*wave)
        rz('ear_L',(0,1,0),.09*sin(2*pi*t));rz('ear_R',(0,1,0),-.07*sin(2*pi*t))
        for tag,side,u,l,*_ in legs:
            sign=1 if (tag=='front')==(side==1) else -1
            rz(u,(1,0,0),sign*wave*.48*amount)
            rz(l,(1,0,0),-sign*wave*.27*amount)
    elif name=='windup':
        a=sin(pi*t*.5);rz('head',(1,0,0),-.20*a);rz('jaw',(1,0,0),.15*a);rz('body',(1,0,0),.10*a)
    elif name=='attack':
        a=sin(pi*t);strike=sin(pi*min(1,t*1.8))
        rz('head',(1,0,0),-.32*strike);rz('jaw',(1,0,0),.24*strike);rz('body',(1,0,0),-.14*a)
    elif name=='hurt':
        a=sin(pi*t);rz('body',(0,1,0),-.12*a);rz('head',(1,0,0),.20*a);rz('ear_L',(0,1,0),.18*a)
    elif name=='die':
        a=min(1,t*1.3);a=a*a*(3-2*a)
        rz('body',(0,1,0),.72*a);lift(-.24*a);rz('head',(1,0,0),-.18*a);rz('jaw',(1,0,0),.16*a)
        for tag,side,u,l,*_ in legs:rz(u,(0,1,0),side*.23*a);rz(l,(1,0,0),.45*a)
for name,frames in [('idle',48),('walk',24),('windup',16),('attack',22),('hurt',12),('die',30)]:
    action=bpy.data.actions.new(name);action.use_fake_user=True;rig.animation_data_create();rig.animation_data.action=action
    for fr in sorted(set([1,frames+1]+list(range(1,frames+1,3)))):
        pose(name,(fr-1)/frames)
        for pb in rig.pose.bones:
            pb.keyframe_insert(data_path='rotation_quaternion',frame=fr,group=pb.name)
            pb.keyframe_insert(data_path='location',frame=fr,group=pb.name)
    rig.animation_data.action=None
pose('idle',0);scene.frame_set(1)
bpy.ops.object.select_all(action='DESELECT');rig.select_set(True);o.select_set(True);bpy.context.view_layer.objects.active=rig
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'wildboar.blend'))
bpy.ops.export_scene.gltf(filepath=str(OUT/'wildboar.glb'),export_format='GLB',use_selection=True,export_skins=True,export_animations=True,export_animation_mode='ACTIONS',export_yup=True)
print('WILD_BOAR',len(arm.bones),'bones',len(o.data.vertices),'vertices',len(o.data.polygons),'polygons',len(bpy.data.actions),'actions')
