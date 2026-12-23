"""原创青甲龟，Blender 4.3。可重复生成蒙皮 GLB，不下载任何第三方资产。
运行: blender -b --factory-startup -t 2 -P Code/tools/build_qingjia_rig.py -- /目标目录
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
skin=material('苔青鳞皮','657f47')
skin_dark=material('暗青鳞皮','405e42')
skin_light=material('浅腹甲','b5a66b')
toes=material('角质爪','d7c9a3')
shell=material('甲缝深色','2c554c')
plates=[material('青铜甲片'+str(i),c) for i,c in enumerate(['4f8061','63966d','759b72','3c6c56','8faf78'])]
rim=material('甲缘旧金','937c49')
eye=material('眼瞳','172e27',.38)
iris=material('眼虹膜','e0b659',.6)
beak=material('喙','bdb887')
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
# 胸腹、扁宽腹甲、角质边缘。
ellipsoid('胸腹',(0,-.02,.46),(.76,1.03,.32),skin_dark,'body',16,8)
ellipsoid('腹甲',(0,-.02,.39),(.71,.99,.18),skin_light,'body',16,6)
ellipsoid('甲缘',(0,-.08,.65),(.98,1.19,.18),rim,'body',24,6)
# 背甲椭圆穹顶，先深缝基底，再独立凸起的扇状盾片。
def dome(r,a,zadd=0.):
    return (.91*r*cos(a),-.10+1.12*r*sin(a),.67+.68*math.sqrt(max(0,1-r*r))+zadd)
v=[dome(0,0)]
N=24
for r in [.30,.57,.80,.96,1.]:
    for k in range(N):v.append(dome(r,k*2*pi/N))
f=[]
for k in range(N):f.append((0,1+k,1+(k+1)%N))
for j in range(4):
    for k in range(N):f.append((1+j*N+k,1+(j+1)*N+k,1+(j+1)*N+(k+1)%N,1+j*N+(k+1)%N))
mesh('背甲基底',v,f,shell,'body')
# 物种可辨的三圈青铜盾片，中心隆脊、外圈稍深。
for ring,(r0,r1,count,off) in enumerate([(0.02,.38,5,.08),(.40,.70,9,.30),(.72,.96,12,.0)]):
    for k in range(count):
        a=(k+off)*2*pi/count;d=pi/count-.027
        vv=[dome(r0,a-d*.48,.018),dome((r0+r1)/2,a-d,.028),dome(r1,a-d*.72,.014),dome(r1,a+d*.72,.014),dome((r0+r1)/2,a+d,.028),dome(r0,a+d*.48,.018),dome((r0+r1)/2,a,.060 if ring<2 else .043)]
        mesh(f'盾片_{ring}_{k}',vv,[(j,(j+1)%6,6) for j in range(6)],plates[(ring*2+k*3)%len(plates)],'body')
for k in range(16):
    a=k*2*pi/16
    ellipsoid('甲缘结节',(.94*cos(a),-.08+1.13*sin(a),.65),(.085,.094,.085),plates[0],'body',6,4)
# 头颈前伸，轮廓避免像圆球。腿为四组可分别弯曲的双骨。
limb('喉颈',(0,.63,.47),(0,1.30,.63),.23,skin,'neck')
ellipsoid('头颅',(0,1.42,.67),(.30,.40,.24),skin,'head',12,7)
ellipsoid('下喙',(0,1.67,.56),(.22,.23,.12),beak,'head',10,5)
ellipsoid('鼻脊',(0,1.65,.69),(.20,.20,.13),skin_dark,'head',10,5)
for side in [-1,1]:
    ellipsoid('眼眶',(side*.23,1.47,.76),(.085,.12,.10),skin_dark,'head',8,5)
    ellipsoid('虹膜',(side*.283,1.49,.77),(.038,.066,.055),iris,'head',8,5)
    ellipsoid('瞳孔',(side*.309,1.51,.775),(.021,.037,.036),eye,'head',8,5)
    for k in range(3):
        ellipsoid('颊鳞',(side*(.234-.018*k),1.30-k*.06,.66),(.045,.062,.036),skin_light,'head',6,4)
limb('尾',(0,-.85,.45),(0,-1.49,.25),.15,skin_dark,'tail')
# 骨骼分层：根、身体、颈、头、尾和四肢两段，共 13。
arm=bpy.data.armatures.new('QingjiaSkeleton');rig=bpy.data.objects.new('QingjiaRig',arm);scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active=rig;rig.select_set(True);bpy.ops.object.mode_set(mode='EDIT')
def bone(n,p,q,parent=None):
    b=arm.edit_bones.new(n);b.head=p;b.tail=q
    if parent:b.parent=arm.edit_bones[parent]
    return b
bone('root',(0,0,0),(0,0,.30))
bone('body',(0,0,.45),(0,.6,.45),'root')
bone('neck',(0,.63,.47),(0,1.30,.63),'body')
bone('head',(0,1.30,.63),(0,1.74,.65),'neck')
bone('tail',(0,-.85,.45),(0,-1.49,.25),'body')
legs=[]
for tag,y in [('front',.58),('rear',-.69)]:
    for side,lab in [(-1,'L'),(1,'R')]:
        u=tag+'_'+lab+'_upper';l=tag+'_'+lab+'_lower'
        hip=(side*.57,y,.47);knee=(side*.91,y+.03,.23);foot=(side*1.00,y+.27 if tag=='front' else y+.15,.095)
        bone(u,hip,knee,'body');bone(l,knee,foot,u);legs.append((tag,side,u,l,hip,knee,foot))
bpy.ops.object.mode_set(mode='OBJECT')
for tag,side,u,l,hip,knee,foot in legs:
    limb('大腿',hip,knee,.22,skin_dark,u)
    limb('小腿',knee,foot,.16,skin,l)
    ellipsoid('脚掌',(foot[0],foot[1],.105),(.19,.25,.105),skin,l,10,6)
    for j in [-1,0,1]:
        ellipsoid('爪尖',(foot[0]+j*.095,foot[1]+.21,.075),(.043,.10,.055),toes,l,6,4)
    for j in range(2):
        ellipsoid('腿鳞',(side*(.82+j*.08),knee[1]-.06,.25-j*.04),(.070,.082,.045),plates[3],u,6,4)
# 合成一个网格 + 蒙皮，避免小物件一堆 draw calls；保留材料分区。
bpy.ops.object.select_all(action='DESELECT')
for o in parts:o.select_set(True)
bpy.context.view_layer.objects.active=parts[0];bpy.ops.object.join()
o=bpy.context.object;o.name='QingjiaSkinnedMesh';o.parent=rig
mod=o.modifiers.new('Qingjia skin','ARMATURE');mod.object=rig
# 修正所有手建网格表面法线。
bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.select_all(action='SELECT');bpy.ops.mesh.normals_make_consistent(inside=False);bpy.ops.object.mode_set(mode='OBJECT')
# 使用骨骼自身局部轴的四元数；每个 clip 保留首尾边界，非循环死亡不回弹。
def rz(n,axis,ang):
    pb=rig.pose.bones[n];local=pb.bone.matrix_local.to_3x3().inverted()@Vector(axis)
    pb.rotation_quaternion=pb.rotation_quaternion@Quaternion(local.normalized(),ang)
def pose(name,t):
    for pb in rig.pose.bones:
        pb.rotation_mode='QUATERNION';pb.rotation_quaternion=Quaternion();pb.location=(0,0,0);pb.scale=(1,1,1)
    def lift(v):rig.pose.bones['root'].location=rig.pose.bones['root'].bone.matrix_local.to_3x3().inverted()@Vector((0,0,v))
    if name in ('idle','walk','charge'):
        speed={'idle':0,'walk':1,'charge':1.6}[name];wave=sin(2*pi*t)
        lift(.018*abs(wave)*speed)
        rz('neck',(1,0,0),.05*sin(2*pi*t))
        rz('tail',(0,0,1),.10*wave)
        for tag,side,u,l,*_ in legs:
            sign=1 if (tag=='front')==(side==1) else -1
            rz(u,(1,0,0),sign*wave*.36*speed)
            rz(l,(1,0,0),-sign*wave*.22*speed)
        if name=='charge':rz('body',(1,0,0),-.16);rz('neck',(1,0,0),-.17)
    elif name=='windup':
        a=sin(pi*t*.5)
        rz('body',(1,0,0),.17*a);rz('neck',(1,0,0),.30*a);rz('head',(1,0,0),-.16*a)
        for _,side,u,l,*_ in legs:rz(u,(0,1,0),side*.17*a)
    elif name=='attack':
        a=sin(pi*t);strike=sin(pi*min(1,t*1.55))
        rz('body',(1,0,0),-.16*a);rz('neck',(1,0,0),-.42*strike);rz('head',(1,0,0),.19*strike)
        for tag,side,u,l,*_ in legs:
            rz(u,(1,0,0),(.25 if tag=='front' else -.17)*a)
    elif name=='hurt':
        a=sin(pi*t);rz('body',(0,1,0),-.16*a);rz('neck',(1,0,0),.23*a);rz('tail',(0,0,1),.25*a)
    elif name=='die':
        a=min(1,t*1.3);a=a*a*(3-2*a)
        rz('body',(0,1,0),.44*a);rz('neck',(1,0,0),-.45*a);rz('head',(1,0,0),-.18*a);lift(-.08*a)
        for _,side,u,l,*_ in legs:rz(u,(0,1,0),side*.40*a);rz(l,(1,0,0),.48*a)
for name,frames in [('idle',48),('walk',24),('charge',18),('windup',16),('attack',22),('hurt',12),('die',30)]:
    action=bpy.data.actions.new(name);action.use_fake_user=True;rig.animation_data_create();rig.animation_data.action=action
    for fr in sorted(set([1,frames+1]+list(range(1,frames+1,3)))):
        pose(name,(fr-1)/frames)
        for pb in rig.pose.bones:
            pb.keyframe_insert(data_path='rotation_quaternion',frame=fr,group=pb.name)
            pb.keyframe_insert(data_path='location',frame=fr,group=pb.name)
    rig.animation_data.action=None
pose('idle',0)
scene.frame_set(1)
bpy.ops.object.select_all(action='DESELECT');rig.select_set(True);o.select_set(True);bpy.context.view_layer.objects.active=rig
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'qingjia.blend'))
bpy.ops.export_scene.gltf(filepath=str(OUT/'qingjia.glb'),export_format='GLB',use_selection=True,export_skins=True,export_animations=True,export_animation_mode='ACTIONS',export_yup=True)
print('QINGJIA',len(arm.bones),'bones',len(o.data.vertices),'vertices',len(o.data.polygons),'polygons',len(bpy.data.actions),'actions')
