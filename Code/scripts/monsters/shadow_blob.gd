## 实体落地阴影（纯表现）：椭圆软阴影垫在脚下，消除像素精灵的"贴纸悬浮感"。
## 挂为怪物/玩家身体的子节点（z_index -1，画在身体之下、地面之上）；
## 尺寸随实体缩放由宿主在 setup/_ready 时设置 shadow_scale。
class_name ShadowBlob
extends Node2D

var shadow_scale := Vector2.ONE:
	set(v):
		shadow_scale = v
		queue_redraw()

## 默认保留怪物既有表现。玩家单独开启随脚步深浅变化的接触核心。
var contact_core_enabled := false
var contact_strength := 1.0:
	set(value):
		var strength := clampf(value, 0.0, 1.0)
		if is_equal_approx(contact_strength, strength):
			return
		contact_strength = strength
		queue_redraw()


func _draw() -> void:
	# 椭圆 = 先压扁 y 再画圆；黑色低透明，不抢主体
	draw_set_transform(Vector2.ZERO, 0.0, shadow_scale * Vector2(1.0, 0.42))
	if not contact_core_enabled:
		draw_circle(Vector2.ZERO, 6.5, Color(0.0, 0.0, 0.0, 0.30))
		return
	draw_circle(Vector2(2.4, 0.6), 7.1, Color(0.09, 0.13, 0.24, 0.19))
	draw_circle(Vector2.ZERO, 6.5, Color(0.05, 0.07, 0.12, 0.21))
	draw_circle(Vector2.ZERO, 4.4, Color(0.0, 0.0, 0.0, 0.29 * contact_strength))
