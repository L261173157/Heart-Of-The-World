"""Original forest mountain goat. Pure procedural mesh and weighted bones.
Blender 4.3: blender -b --factory-startup -t 2 -P Code/tools/build_mountain_goat_rig.py -- /output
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


coat=material('Cloud grey coat','b4ab95')
dark=material('Weathered charcoal wool','665e55')
ruff=material('Cream chest and muzzle','d9cbb1')
socks=material('Dark socks','4d4642')
horn=material('Warm ridged horn','837668')
horn_tip=material('Deep horn tip','4b443e')
hoof=material('Slate cloven hoof','363432')
ear=material('Ear interior','aa8370')
nose=material('Slate nose','3a3431')
eye=material('Amber iris','967038',.45)
pupil=material('Dark pupil','262120',.3)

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


# Long-legged sure-footed forest goat with narrow hips, sloped neck, beard
# and the distinctive paired sweeping horns. Different proportions/topology
# and silhouette from a boar; limbs and horns are independently built.
ellipsoid('ribcage',(0,.01,1.12),(.37,.66,.44),coat,'body',14,8)
ellipsoid('haunch',(0,-.53,1.08),(.30,.43,.40),dark,'body',12,7)
ellipsoid('shoulder',(0,.44,1.15),(.34,.37,.43),coat,'body')
ellipsoid('belly',(0,-.03,.88),(.30,.56,.24),ruff,'body')
limb('rising neck',(0,.39,1.16),(0,.82,1.61),.265,coat,'body')
ellipsoid('throat',(0,.60,1.29),(.23,.28,.33),ruff,'body')
ellipsoid('angular skull',(0,.88,1.64),(.23,.28,.27),coat,'head')
ellipsoid('slender muzzle',(0,1.10,1.49),(.18,.28,.16),ruff,'head',12,6)
ellipsoid('nose leather',(0,1.33,1.49),(.153,.08,.095),nose,'head',10,5)
ellipsoid('lower jaw',(0,1.11,1.39),(.15,.205,.095),dark,'jaw',10,5)
# A tapered ragged beard is actual geometry. It moves with the jaw.
for i in range(3):
    x=(i-1)*.055
    limb('beard',(x,1.10,1.38),(x*0.60,1.03,1.06+.055*abs(i-1)),.069-abs(i-1)*.010,dark,'jaw')
for side,lab in [(-1,'L'),(1,'R')]:
    # Long ear, distinctly spread horizontally, with folded inner surface.
    v=[(side*.15,.78,1.75),(side*.49,.61,1.84),(side*.56,.71,1.76),(side*.27,.91,1.71),(side*.30,.73,1.72)]
    mesh('folded ear',v,[(0,1,4),(1,2,4),(2,3,4),(3,0,4),(0,3,2,1)],coat,'ear_'+lab)
    mesh('ear inner',[(side*.25,.78,1.755),(side*.49,.66,1.81),(side*.48,.73,1.76)],[(0,1,2)],ear,'ear_'+lab)
    ellipsoid('eye socket',(side*.198,.94,1.70),(.045,.075,.048),dark,'head',8,5)
    ellipsoid('eye',(side*.237,.96,1.70),(.025,.042,.031),eye,'head',8,5)
    ellipsoid('horizontal pupil',(side*.258,.969,1.70),(.012,.027,.009),pupil,'head',8,4)
    # Ridged backward sweeping horn, single tapered continuous ring mesh.
    points=[(side*.142,.76,1.81),(side*.17,.68,1.98),(side*.22,.52,2.14),(side*.24,.31,2.25),(side*.27,.095,2.27)]
    radii=[.108,.093,.070,.045,.009]
    verts=[]; faces=[]
    for j,p in enumerate(points):
        tangent=Vector(points[min(j+1,len(points)-1)])-Vector(points[max(0,j-1)])
        u=tangent.normalized().cross(Vector((1,0,0))).normalized(); v=tangent.normalized().cross(u)
        for k in range(12):
            angle=k*pi/6; radius=radii[j]*(1+.08*cos(3*angle))
            verts.append(tuple(Vector(p)+(u*cos(angle)+v*sin(angle))*radius))
    for j in range(len(points)-1):
        for k in range(12):faces.append((12*j+k,12*j+(k+1)%12,12*(j+1)+(k+1)%12,12*(j+1)+k))
    faces.append(tuple(range(11,-1,-1)));faces.append(tuple(48+k for k in range(12)))
    mesh('sweeping horn',verts,faces,horn,'head')
    for j in range(1,4):
        # Narrow shadow ridges follow curved horn tangent.
        p=Vector(points[j]); tangent=(Vector(points[j+1])-Vector(points[j-1])).normalized()
        limb('horn ridge',p-tangent*.018,p+tangent*.018,radii[j]*1.08,horn_tip,'head')
limb('upright tail',(0,-.82,1.22),(0,-1.07,1.47),.096,coat,'tail')
ellipsoid('tail tip',(0,-1.06,1.46),(.09,.095,.10),dark,'tail',8,5)

arm=bpy.data.armatures.new('MountainGoatSkeleton');rig=bpy.data.objects.new('MountainGoatRig',arm);scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active=rig;rig.select_set(True);bpy.ops.object.mode_set(mode='EDIT')
def bone(n,p,q,parent=None):
    b=arm.edit_bones.new(n);b.head=p;b.tail=q
    if parent:b.parent=arm.edit_bones[parent]
    return b
bone('root',(0,0,0),(0,0,.3))
bone('body',(0,0,1.08),(0,.52,1.13),'root')
bone('head',(0,.68,1.52),(0,1.20,1.48),'body')
bone('jaw',(0,.95,1.40),(0,1.27,1.38),'head')
bone('tail',(0,-.82,1.22),(0,-1.07,1.47),'body')
bone('ear_L',(-.18,.80,1.74),(-.50,.70,1.78),'head')
bone('ear_R',(.18,.80,1.74),(.50,.70,1.78),'head')
legs=[]
for tag,y,z in [('front',.40,1.05),('rear',-.50,1.01)]:
    for side,lab in [(-1,'L'),(1,'R')]:
        u=tag+'_'+lab+'_upper';l=tag+'_'+lab+'_lower'
        hip=(side*.23,y,z)
        knee=(side*.205,y+(-.055 if tag=='front' else .09),.51)
        foot=(side*.21,y+(.01 if tag=='front' else -.12),.095)
        bone(u,hip,knee,'body');bone(l,knee,foot,u);legs.append((tag,side,u,l,hip,knee,foot))
bpy.ops.object.mode_set(mode='OBJECT')
for tag,side,u,l,hip,knee,foot in legs:
    limb('lean upper leg',hip,knee,.102 if tag=='front' else .14,coat,u)
    limb('slender shin',knee,foot,.057,socks,l)
    ellipsoid('fetlock',(foot[0],foot[1],.15),(.071,.082,.10),coat,l,8,5)
    for j in [-1,1]:
        ellipsoid('split hoof',(foot[0]+j*.035,foot[1]+.025,.053),(.037,.080,.053),hoof,l,8,5)
bpy.ops.object.select_all(action='DESELECT')
for o in parts:o.select_set(True)
bpy.context.view_layer.objects.active=parts[0];bpy.ops.object.join()
o=bpy.context.object;o.name='MountainGoatSkinnedMesh';o.parent=rig
mod=o.modifiers.new('Mountain goat skin','ARMATURE');mod.object=rig
bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.select_all(action='SELECT');bpy.ops.mesh.normals_make_consistent(inside=False);bpy.ops.object.mode_set(mode='OBJECT')
def rz(n,axis,ang):
    pb=rig.pose.bones[n];local=pb.bone.matrix_local.to_3x3().inverted()@Vector(axis)
    pb.rotation_quaternion=pb.rotation_quaternion@Quaternion(local.normalized(),ang)

def pose(name,t):
    for pb in rig.pose.bones:
        pb.rotation_mode='QUATERNION';pb.rotation_quaternion=Quaternion();pb.location=(0,0,0);pb.scale=(1,1,1)
    def lift(v):rig.pose.bones['root'].location=rig.pose.bones['root'].bone.matrix_local.to_3x3().inverted()@Vector((0,0,v))
    if name in ('idle','walk'):
        wave=sin(2*pi*t);walking=name=='walk'
        if walking:
            lift(.04*abs(wave))
            rz('head',(1,0,0),.028*wave)
            for tag,side,u,l,*_ in legs:
                sign=1 if (tag=='front')==(side==1) else -1
                rz(u,(1,0,0),sign*wave*.45)
                # More flex of each swing leg, rather than a rigid pendulum.
                rz(l,(1,0,0),-.36*max(0,sign*wave))
        else:
            # Browsing, then looking up; no movement state changes.
            rz('head',(1,0,0),-.26*(.5-.5*cos(2*pi*t)))
            rz('jaw',(1,0,0),.06*sin(8*pi*t))
        rz('tail',(0,0,1),.11*wave)
        rz('ear_L',(0,1,0),.12*sin(2*pi*t));rz('ear_R',(0,1,0),-.09*sin(2*pi*t+.4))
    elif name=='windup':
        a=sin(pi*t*.5);rz('head',(1,0,0),-.40*a);rz('body',(1,0,0),-.08*a)
    elif name=='attack':
        a=sin(pi*t);rz('head',(1,0,0),-.52*a);rz('body',(1,0,0),-.13*a)
    elif name=='hurt':
        a=sin(pi*t);rz('body',(0,1,0),-.16*a);rz('head',(1,0,0),.14*a);rz('ear_R',(0,1,0),.24*a)
    elif name=='die':
        a=min(1,t*1.3);a=a*a*(3-2*a)
        rz('body',(0,1,0),1.36*a);lift(-.64*a);rz('head',(1,0,0),-.21*a)
        for tag,side,u,l,*_ in legs:rz(u,(0,1,0),side*.32*a);rz(l,(1,0,0),.80*a)
for name,frames in [('idle',72),('walk',24),('windup',16),('attack',22),('hurt',12),('die',30)]:
    action=bpy.data.actions.new(name);action.use_fake_user=True;rig.animation_data_create();rig.animation_data.action=action
    for fr in sorted(set([1,frames+1]+list(range(1,frames+1,3)))):
        pose(name,(fr-1)/frames)
        for pb in rig.pose.bones:
            pb.keyframe_insert(data_path='rotation_quaternion',frame=fr,group=pb.name)
            pb.keyframe_insert(data_path='location',frame=fr,group=pb.name)
    rig.animation_data.action=None
pose('idle',0);scene.frame_set(1)
bpy.ops.object.select_all(action='DESELECT');rig.select_set(True);o.select_set(True);bpy.context.view_layer.objects.active=rig
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'mountain_goat.blend'))
bpy.ops.export_scene.gltf(filepath=str(OUT/'mountain_goat.glb'),export_format='GLB',use_selection=True,export_skins=True,export_animations=True,export_animation_mode='ACTIONS',export_yup=True)
print('MOUNTAIN_GOAT',len(arm.bones),'bones',len(o.data.vertices),'vertices',len(o.data.polygons),'polygons',len(bpy.data.actions),'actions')
