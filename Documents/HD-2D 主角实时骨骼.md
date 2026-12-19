# HD-2D 主角实时骨骼

正式主场景支持上一版 Compact A 角色：65 个骨骼、蒙皮模型、同源走跑和架盾资源，以及正手剑重挂与姿态修正。不是方向预渲染序列。一个 128×128 透明 3D 视口把当前蒙皮姿势以最近邻方式合成到原玩家脚点。试验开关位于主菜单和暂停菜单的「设置 → 冒险 → 3D 骨骼」；关闭时停止此视口的更新，并继续采用所选像素皮肤。老存档缺少此设置时默认关闭。

移动取实际的身体位移、不取摇杆要求的位移；传送重建位置基线。慢走、跑步、转向、举盾、收盾、普攻和重击从正式控制器读取。抗性、伤害、技能窗口、碰撞、坐标和存档版本不变。刀光继续使用正式版的墙体裁切。3D 正手剑自身暂未做场景网格的刀身防穿。独立样板的竖直地形、台阶 IK、敌人骨骼和新技能动作不在本次迁移中。

## 校验

    GODOT=godot python3 Code/tests/run_headless.py --only hd2d_live_rig,camp_courtyard,directional_attack,hero_combat_timing,guard_counter

测试在正式主场景验证源模型、正手重挂、关停回退、走跑、命中窗口映射、传送和盾状态。无图形测试不会显示或校验合成像素；真机画质、耗时和温度仍需测量。导出配置显式带上 JSON 和二进制动作。资源来源见 assets/hd2d/live_compact/PROVENANCE.md 和 assets/hd2d/live_forehand/PROVENANCE.md。
