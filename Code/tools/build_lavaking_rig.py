"""Original lava turtle king. Blender 4.3, no external art; rebuild with
blender -b --factory-startup -t 2 -P Code/tools/build_lavaking_rig.py -- /output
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
obs=material("Obsidian basalt","292933",.72)
dark=material("Charred hide","4b3331")
light=material("Hot stone","795344")
claw=material("Scorched horn","d6a469")
red=material("Cooling magma","bf451c",.55)
hot=material("Molten core","ffb33d",.48)
# Emission is local material color, no additional shadow or light sources.
bs=hot.node_tree.nodes.get("Principled BSDF")
bs.inputs["Emission Color"].default_value=(1.0,.25,.035,1)
bs.inputs["Emission Strength"].default_value=.55
bs=red.node_tree.nodes.get("Principled BSDF")
bs.inputs["Emission Color"].default_value=(.65,.06,.008,1)
bs.inputs["Emission Strength"].default_value=.22
ridges=[material("Basalt face "+str(i),c,.82) for i,c in enumerate(["35333e","48404a","55505b","3c3848","644a42"])]
eye=material("Flame eye","ffe28a",.4)
bs=eye.node_tree.nodes.get("Principled BSDF");bs.inputs["Emission Color"].default_value=(1,.43,.04,1);bs.inputs["Emission Strength"].default_value=.6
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

# Broad irregular rock crown, not the Qingjia dome. Every broken ridge has
# an exposed magma foundation and a different silhouette.
def crag(name, center, radii, height, mat, bone, angle=0., n=6, lean=(0,0)):
    x,y,z=center;rx,ry=radii
    verts=[]
    for level,scale in [(0.,1.),(.33,1.04),(.8,.72),(1.,.43)]:
        for k in range(n):
            a=angle+2*pi*k/n
            uneven=1+.12*sin(2.7*k+.9*angle)
            zz=z+level*height+(0 if level==0 else .09*height*sin(k*2.2+angle))
            verts.append((x+rx*scale*uneven*cos(a)+lean[0]*level,y+ry*scale*uneven*sin(a)+lean[1]*level,zz))
    faces=[tuple(range(n-1,-1,-1))]
    for row in range(3):
        for k in range(n):faces.append((row*n+k,row*n+(k+1)%n,(row+1)*n+(k+1)%n,(row+1)*n+k))
    faces.append(tuple(3*n+k for k in range(n)))
    return mesh(name,verts,faces,mat,bone)
# Volcanic island-like body: dark underside, polygonal lava seams, broad
# octagonal crown with low centre and asymmetric high jagged peaks.
ellipsoid("Heavy chest",(0,-.04,.57),(.98,1.11,.47),dark,"body",14,7)
crag("Segmented belly",(0,-.04,.32),(.92,1.02),.28,light,"body",.19,10)
crag("Molten fracture bed",(0,-.10,.71),(1.22,1.29),.40,red,"body",.1,10)
crag("Obsidian central plateau",(0,-.13,.90),(.81,.97),.67,obs,"body",.28,8)
crag("Central molten caldera",(0,-.14,1.47),(.39,.47),.16,hot,"body",.15,8)
# Six massive outer armour islands: exposed bright seams between them.
for i in range(8):
    a=2*pi*i/8+.18;cx=.88*cos(a);cy=-.13+1.04*sin(a)
    crag("Fracture plate "+str(i),(cx,cy,.94),(.46,.41),.43+.13*(i%3),ridges[i%5],"body",a,6,(.08*cos(a),.08*sin(a)))
for i,(x,y,h,rx,ry) in enumerate([(-.72,-.50,1.04,.28,.31),(.61,-.68,.88,.33,.32),(-.12,-.96,.75,.25,.31),(.63,.26,.62,.27,.28),(-.61,.37,.47,.28,.28)]):
    crag("Magma vein "+str(i),(x,y,1.17),(rx*1.08,ry*1.08),.21,hot,"body",i*.37,5)
    crag("Jagged basalt crown "+str(i),(x,y,1.25),(rx,ry),h,ridges[(i+2)%5],"body",i*.43,5,(x*.13,-.12))
for i in range(10):
    a=2*pi*i/10+.06
    crag("Outer obsidian barb "+str(i),(1.11*cos(a),-.1+1.17*sin(a),.79),(.20,.24),.31,obs,"body",a,5,(.16*cos(a),.16*sin(a)))
# Horned broad reptilian head with an animated lower jaw, molten brow and
# two differently angled tusks. Jaw is an independently weighted bone.
limb("Armoured throat",(0,.63,.64),(0,1.35,.78),.34,dark,"neck")
crag("Neck armour",(0,.92,.65),(.38,.45),.42,obs,"neck",.3,6)
ellipsoid("Heavy skull",(0,1.49,.82),(.45,.48,.31),dark,"head",12,6)
crag("Crown brow",(0,1.48,.86),(.45,.34),.30,obs,"head",.24,6)
ellipsoid("Snout ridge",(0,1.77,.78),(.32,.29,.18),light,"head",10,5)
ellipsoid("Lower jaw",(0,1.70,.59),(.34,.36,.13),obs,"jaw",10,5)
for sign in [-1,1]:
    ellipsoid("Glowing eye",(sign*.37,1.60,.88),(.075,.12,.065),eye,"head",8,4)
    crag("Brow horn",(sign*.29,1.28,1.02),(.12,.13),.34,claw,"head",.2,5,(sign*.09,-.12))
    limb("Jaw tusk",(sign*.29,1.82,.62),(sign*.38,1.97,.85),.11,claw,"jaw")
    for j in range(3):
        crag("Jaw tooth",(sign*(.15+j*.065),1.91-j*.05,.61),(.035,.04),.11,claw,"jaw",.2,5)
limb("Tail base",(0,-.94,.57),(0,-1.63,.36),.24,dark,"tail")
limb("Tail tip",(0,-1.63,.36),(0,-2.00,.28),.18,obs,"tail_tip")
crag("Basalt tail mace",(0,-1.94,.22),(.31,.37),.40,ridges[2],"tail_tip",.2,6)
# 15 bones, including jaw and articulated mace tip, four thick jointed legs.
arm=bpy.data.armatures.new("LavaKingSkeleton");rig=bpy.data.objects.new("LavaKingRig",arm);scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active=rig;rig.select_set(True);bpy.ops.object.mode_set(mode="EDIT")
def bone(n,p,q,parent=None):
    b=arm.edit_bones.new(n);b.head=p;b.tail=q
    if parent:b.parent=arm.edit_bones[parent]
bone("root",(0,0,0),(0,0,.35))
bone("body",(0,0,.57),(0,.70,.57),"root")
bone("neck",(0,.63,.64),(0,1.35,.78),"body")
bone("head",(0,1.35,.78),(0,1.90,.82),"neck")
bone("jaw",(0,1.42,.64),(0,1.98,.59),"head")
bone("tail",(0,-.94,.57),(0,-1.63,.36),"body")
bone("tail_tip",(0,-1.63,.36),(0,-2.05,.28),"tail")
legs=[]
for tag,y in [("front",.63),("rear",-.79)]:
    for side,lab in [(-1,"L"),(1,"R")]:
        u=tag+"_"+lab+"_upper";l=tag+"_"+lab+"_lower"
        hip=(side*.78,y,.62);knee=(side*1.18,y+.03,.32);foot=(side*1.28,y+.20,.13)
        bone(u,hip,knee,"body");bone(l,knee,foot,u)
        legs.append((tag,side,u,l,hip,knee,foot))
bpy.ops.object.mode_set(mode="OBJECT")
for tag,side,u,l,hip,knee,foot in legs:
    limb("Heavy thigh",hip,knee,.31,dark,u)
    crag("Angular knee guard",(side*1.07,knee[1],.25),(.23,.25),.34,obs,u,.2,5)
    limb("Armoured shin",knee,foot,.24,light,l)
    ellipsoid("Broad foot",(foot[0],foot[1],.14),(.25,.32,.14),dark,l,10,5)
    for j in [-1,0,1]:
        limb("Basalt claw",(foot[0]+j*.13,foot[1]+.20,.11),(foot[0]+j*.14,foot[1]+.38,.045),.075,claw,l)
bpy.ops.object.select_all(action="DESELECT")
for o in parts:o.select_set(True)
bpy.context.view_layer.objects.active=parts[0];bpy.ops.object.join()
o=bpy.context.object;o.name="LavaKingSkinnedMesh";o.parent=rig
mod=o.modifiers.new("LavaKing skin","ARMATURE");mod.object=rig
bpy.ops.object.mode_set(mode="EDIT");bpy.ops.mesh.select_all(action="SELECT");bpy.ops.mesh.normals_make_consistent(inside=False);bpy.ops.object.mode_set(mode="OBJECT")
def rz(n,axis,ang):
    pb=rig.pose.bones[n];local=pb.bone.matrix_local.to_3x3().inverted()@Vector(axis)
    pb.rotation_quaternion=pb.rotation_quaternion@Quaternion(local.normalized(),ang)
def lift(v):rig.pose.bones["root"].location=rig.pose.bones["root"].bone.matrix_local.to_3x3().inverted()@Vector((0,0,v))
def pose(name,t):
    for pb in rig.pose.bones:
        pb.rotation_mode="QUATERNION";pb.rotation_quaternion=Quaternion();pb.location=(0,0,0);pb.scale=(1,1,1)
    if name in ("idle","walk"):
        wave=sin(2*pi*t);amount=1.0 if name=="walk" else 0.
        lift(.025*abs(wave)*amount)
        rz("neck",(1,0,0),.025*wave);rz("tail",(0,0,1),.12*wave);rz("tail_tip",(0,0,1),.09*wave)
        for tag,side,u,l,*_ in legs:
            sign=1 if (tag=="front")==(side==1) else -1
            rz(u,(1,0,0),sign*.23*wave*amount);rz(l,(1,0,0),-sign*.16*wave*amount)
    elif name.endswith("_windup") or name in ("stomp","sweep","eruption"):
        windup=name.endswith("_windup");move=name.replace("_windup","")
        # At the authority impact boundary, release starts in the strike pose;
        # the old world ring still owns target position, radius and hit timing.
        p=t if windup else 1-t
        a=sin(pi/2*p)
        if move=="stomp":
            rz("body",(1,0,0),.30*a if windup else -.17*a);rz("neck",(1,0,0),.24*a if windup else -.35*a)
            lift(.14*a if windup else .015*a)
            for tag,side,u,l,*_ in legs:
                if tag=="front":rz(u,(1,0,0),-.30*a if windup else .15*a);rz(l,(1,0,0),.30*a if windup else -.11*a)
        elif move=="sweep":
            rz("neck",(0,0,1),-.7*a if windup else .7*a);rz("head",(0,0,1),-.28*a if windup else .28*a)
            rz("body",(0,0,1),-.12*a if windup else .12*a);rz("jaw",(1,0,0),.24*a)
            rz("tail",(0,0,1),.32*a if windup else -.32*a)
        else:
            rz("body",(1,0,0),-.13*a);rz("neck",(1,0,0),.42*a if windup else -.21*a)
            rz("jaw",(1,0,0),.50*a);rz("tail_tip",(1,0,0),-.19*a)
    elif name=="phase_change":
        a=sin(pi*t);rz("neck",(1,0,0),.48*a);rz("jaw",(1,0,0),.60*a)
        rz("body",(1,0,0),.12*a);lift(.10*a)
        for tag,side,u,l,*_ in legs:rz(u,(0,1,0),side*.19*a)
    elif name=="hurt":
        a=sin(pi*t);rz("body",(0,1,0),-.12*a);rz("neck",(1,0,0),.18*a);rz("jaw",(1,0,0),.16*a)
    elif name=="die":
        a=min(1,t*1.3);a=a*a*(3-2*a);rz("body",(0,1,0),.48*a);lift(-.10*a)
        rz("neck",(1,0,0),-.36*a);rz("jaw",(1,0,0),.31*a);rz("tail",(0,0,1),.24*a)
        for tag,side,u,l,*_ in legs:rz(u,(0,1,0),side*.38*a);rz(l,(1,0,0),.30*a)
for name,frames in [("idle",48),("walk",36),("stomp_windup",24),("stomp",20),("sweep_windup",22),("sweep",18),("eruption_windup",30),("eruption",24),("phase_change",36),("hurt",12),("die",36)]:
    action=bpy.data.actions.new(name);action.use_fake_user=True;rig.animation_data_create();rig.animation_data.action=action
    for fr in sorted(set([1,frames+1]+list(range(1,frames+1,3)))):
        pose(name,(fr-1)/frames)
        for pb in rig.pose.bones:
            pb.keyframe_insert(data_path="rotation_quaternion",frame=fr,group=pb.name)
            pb.keyframe_insert(data_path="location",frame=fr,group=pb.name)
    rig.animation_data.action=None
pose("idle",0);scene.frame_set(1)
bpy.ops.object.select_all(action="DESELECT");rig.select_set(True);o.select_set(True);bpy.context.view_layer.objects.active=rig
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/"lavaking.blend"))
bpy.ops.export_scene.gltf(filepath=str(OUT/"lavaking.glb"),export_format="GLB",use_selection=True,export_skins=True,export_animations=True,export_animation_mode="ACTIONS",export_yup=True)
print("LAVA KING",len(arm.bones),"bones",len(o.data.vertices),"vertices",len(o.data.polygons),"polygons",len(bpy.data.actions),"actions")
