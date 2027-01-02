## Original procedurally painted forest-floor color and leaf material.
## Atlas is initialized once on the main thread; chunk worker reads it.
## No dynamic nodes, textures per stamp, collision or resource/quest state.
class_name ForestFloorArt
extends RefCounted

const TS:=16
const LEVELS:=16
# Cool woodland and warm moss. Alpha step 0 is intentionally not stored.
static var _atlas:Image

static func ensure_atlas()->void:
	if _atlas!=null:return
	_atlas=Image.create(TS*LEVELS*2,TS*4,false,Image.FORMAT_RGBA8)
	for kind in 2:
		# Larger-than-tile motif, with no opaque or raised objects. Fine
		# uneven marks simulate leaf litter instead of random flat fill.
		for phase in 4:
			var rng:=RandomNumberGenerator.new()
			rng.seed=0x4f362c+kind*191+phase*73
			var colors:=PackedColorArray()
			colors.resize(TS*TS)
			for y in TS:
				for x in TS:
					var dust:=rng.randf()
					var c:=Color("2c4936") if kind==0 else Color("95a45c")
					c=c.lightened(0.07) if dust>0.47 else c.darkened(0.04)
					if dust>0.985:
						c=Color("9a8c62") if kind==0 else Color("b5b882")
					elif dust<0.045:
						c=Color("4f5742")
					colors[y*TS+x]=c
			# Additional leaf pairs and tiny grass blades; keep these within
			# the flat ground texture, at the same pixel scale as old grass.
			for j in 3:
				var p:=Vector2i(rng.randi_range(1,TS-3),rng.randi_range(2,TS-2))
				var c:=Color("827957") if kind==0 else Color("a5b378")
				colors[p.y*TS+p.x]=c
				colors[(p.y-1)*TS+p.x+1]=c.lightened(0.12)
			for level in LEVELS:
				var alpha:=float(level+1)/LEVELS*(0.58 if kind==0 else 0.25)
				for y in TS:
					for x in TS:
						var c:=colors[y*TS+x]
						c.a=alpha
						_atlas.set_pixel((kind*LEVELS+level)*TS+x,phase*TS+y,c)

## Quantize a low-frequency material value, not geometry or shadow-collision.
static func overlay(img:Image,dst:Vector2i,phase:int,density:float,moss:float)->void:
	# Density comes from the same immutable forest-clump field used by
	# original obstacles. Darker litter under/near original canopy;
	# cleared trunks may leave litter behind, so this is not a live shadow.
	var shade:=clampf((density-0.46)/0.20,0.0,1.0)
	if shade>=0.03125:
		var level:=clampi(roundi(shade*LEVELS)-1,0,LEVELS-1)
		img.blend_rect(_atlas,Rect2i(level*TS,phase*TS,TS,TS),dst)
	# Open moss meadows modulate by deterministic broad waves, lighter
	# relief at the gaps. Keep it muted, and never recolor real liquid.
	var green:=clampf((moss-0.35)/0.36,0.0,1.0)*(1.0-shade)
	if green>=0.0625 and shade<0.50:
		var level:=clampi(roundi(green*LEVELS)-1,0,LEVELS-1)
		img.blend_rect(_atlas,Rect2i((LEVELS+level)*TS,phase*TS,TS,TS),dst)
