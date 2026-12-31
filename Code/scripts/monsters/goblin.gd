## 火把哥布林：群体围攻——任意一只受击，侦测圈外的邻近同伴也会闻声赶来（仇恨连锁），
## 数量是它们的武器；单独引怪是对付群体的基本打法。
## 支援半径读 SpeciesData（火把哥布林/蜥蜴刀客/白骨兵/巨蝠/小魔鬼共用本原型，可按物种调参）
class_name Goblin
extends MonsterBase


func setup(p_inst: MonsterInstance) -> void:
	super(p_inst)
	if inst.species.species_name == "山猪" and DisplayServer.get_name() != "headless" \
			and get_node_or_null("WildBoarRig") == null:
		add_child(load("res://scripts/main/hd2d/rig/wildboar_rig.gd").new())


## 山猪原待机/行走条带没有 hurt 帧。仅在已有权威受击事件后通知表现，
## 不能让骨骼动画触发伤害、改变仇恨或延长实际硬直。
func _on_taken_damage(amount: float, _from_position: Vector2) -> void:
	if inst.species.species_name != "山猪" or amount <= 0.0 or current_hp <= 0.0:
		return
	var rig := get_node_or_null("WildBoarRig")
	if is_instance_valid(rig):
		rig.on_actual_hit()


func ally_assist_radius() -> float:
	return inst.species.assist_radius


## 围攻原型的近圈择侧幅度，保持各物种的移动性格。
func _pressure_flank_mult() -> float:
	return 1.0
