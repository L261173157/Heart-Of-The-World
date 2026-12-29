## Original low-resolution pixel masonry. One tile per authoritative castle cell,
## no new nodes, bodies, navigation or collision.
extends RefCounted
const W := 32
const H := 64
const TILE_REGION := 64
const VARIANTS := 6
# 0–2 wall courses, 3 vertical run, 4 corner pillar, 5 gateway jamb.
const LAVA := ["29262f","49404a","64545b","897268","b39a7b","d8b48b","b95e36","f5b267"]
const HILL := ["292e3c","455467","5d7084","7e8f9d","aab4b3","c5d1c8","597b9c","b0cbe4"]

static func tile(lava: bool, variant: int) -> Image:
	var im:=Image.create(W,H,false,Image.FORMAT_RGBA8)
	var palette:=LAVA if lava else HILL
	var c:Array[Color]=[]
	for hex in palette:c.append(Color(hex))
	var tower:=variant>=4
	var side:=variant==3
	var top_y:=6 if tower else (16 if side else 23)
	var width:=W if not side else 29
	var left:=(W-width)/2
	# Absolutely opaque base at the existing tile footprint, plus the tall
	# shaded vertical face and a bevel; no width beyond the original cell.
	im.fill_rect(Rect2i(left,top_y,width,H-top_y),c[0])
	var rim:=2 if tower else 1
	im.fill_rect(Rect2i(left+rim,top_y+9,width-rim*2,H-top_y-10),c[1])
	# Staggered courses; stone edges are deliberately irregular by one pixel,
	# creating readable masonry without repeating a single copied block.
	var n:=0
	for y in range(top_y+11,H-2,9):
		var off:=(n%2)*7
		for x in range(left-13+off,left+width,13):
			var xr:=maxi(left+rim,x+1)
			var xe:=mini(left+width-rim,x+12)
			var ht:=mini(7,H-1-y)
			if xe<=xr or ht<=0:continue
			var v:=posmod(x*7+y*11+variant*19,13)
			var tone:=c[2].lerp(c[3],float(v)/22.0)
			if side:tone=tone.darkened(.13)
			im.fill_rect(Rect2i(xr,y,xe-xr,ht),tone)
			im.fill_rect(Rect2i(xr,y,xe-xr,1),tone.lightened(.22))
			if xe-xr>5:
				im.set_pixel(xr+2,y+2,tone.lightened(.10))
				im.set_pixel(xe-2,y+ht-2,tone.darkened(.18))
		n+=1
	# Top plane catches warm upper-left light, near edge is a darker bevel.
	im.fill_rect(Rect2i(left,top_y,width,9),c[3])
	im.fill_rect(Rect2i(left+1,top_y+1,width-2,5),c[4])
	im.fill_rect(Rect2i(left+1,top_y+1,width-2,1),c[5])
	for x in range(left+8,left+width-1,9):
		im.fill_rect(Rect2i(x,top_y+2,1,5),c[3])
	im.fill_rect(Rect2i(left,top_y+7,width,2),c[1])
	im.fill_rect(Rect2i(left,top_y+8,width,1),c[0])
	# Gate/corner piers have their own stacked coping and inset warm stone.
	if tower:
		im.fill_rect(Rect2i(0,top_y+8,32,4),c[0])
		im.fill_rect(Rect2i(1,top_y+8,30,2),c[4])
		im.fill_rect(Rect2i(3,top_y+14,2,H-top_y-16),c[3])
		im.fill_rect(Rect2i(27,top_y+15,2,H-top_y-17),c[0])
	if variant==5:
		# Inset brazier niche, an original little glowing mark on each jamb.
		im.fill_rect(Rect2i(11,top_y+23,10,15),c[0])
		im.fill_rect(Rect2i(13,top_y+27,6,8),c[6])
		im.fill_rect(Rect2i(15,top_y+29,2,4),c[7])
		im.fill_rect(Rect2i(9,top_y+38,14,3),c[3])
	# Dark contact line, not a floating silhouette.
	im.fill_rect(Rect2i(left,H-2,width,2),c[0])
	return im
