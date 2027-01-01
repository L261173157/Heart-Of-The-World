## HUD：血/蓝/经验条、等级金币区域、属性点分配按钮、击杀提示、
## 小地图、生态监测面板。纯订阅 EventBus，不主动查询玩法系统。
extends CanvasLayer

const TOAST_DURATION := 2.0
const TOAST_FADE := 0.5
## toast 短窗合并：显示后 0.4s 内到达的新播报拼行而非覆盖——
## 跨区域的同一帧常连发 [进入提示/引导词/高危警告]，单通道后到者会吞掉前者
const TOAST_MERGE_WINDOW := 0.4
## toast 拼行上限（同帧三连发是设计内的最多情形；不封顶时持续事件流会
## 链式拼行无限增高，溢出覆盖下方 UI）
const TOAST_MAX_LINES := 3
const COMBAT_TOAST_DURATION := 1.2
const COMBAT_TOAST_FADE := 0.3
## 平滑血条：事件目标值（0.25s 节流推送）指数逼近，消除阶梯跳变；
## 白色残影条在掉血后按住片刻再缓慢追回——受击损耗量一眼可读（ACT 标配）
const BAR_SMOOTH := 14.0
const GHOST_HOLD := 0.35
const GHOST_DRAIN_FRAC := 0.55
## 昼夜 toast 只播前 2 个游戏日（4 次）：之后画面压暗/夜幕层自明，
## 固定播报在长局里是噪音源；"夜行者"成就走结构化信号不受影响
const DAY_TOAST_MAX := 4

@onready var hp_bar: ProgressBar = %HPBar
@onready var mp_bar: ProgressBar = %MPBar
@onready var xp_bar: ProgressBar = %XPBar
@onready var stats_label: Label = %StatsLabel
@onready var stat_buttons: Control = %StatButtons
@onready var toast_label: Label = %ToastLabel
@onready var ecology_label: Label = %EcologyContent
@onready var ecology_panel: Control = %EcologyPanel
@onready var bounty_label: Label = %BountyLabel
@onready var quest_label: Label = %QuestLabel
@onready var shop_panel: Control = %ShopPanel
@onready var shop_gold_label: Label = %GoldLabel
@onready var guard_button: Button = %ShieldBtn
## 强化三按钮引用在 reparent 进页签前缓存：% 唯一名查找在 reparent 到
## 代码构建容器后不可靠（金币行能刷新而按钮行静默失败的根因）
@onready var shop_upgrade_btns: Array = [%BtnWeapon, %BtnStaff, %BtnVigor]
@onready var skill_cds: Array = [
	{"panel": %SlotDash, "label": %SlotDash/VB/Cd, "button": %DashBtn,
			"name": "冲刺", "mp": CharacterStats.DASH_COST},
	{"panel": %SlotHeavy, "label": %SlotHeavy/VB/Cd, "button": %HeavyBtn,
			"name": "重击", "mp": CharacterStats.HEAVY_COST},
	{"panel": %SlotBolt, "label": %SlotBolt/VB/Cd, "button": %BoltBtn,
			"name": "法弹", "mp": CharacterStats.BOLT_COST},
	# 治疗满血也置灰（按了不消耗，但玩家需要知道为什么没反应）
	{"panel": %SlotHeal, "label": %SlotHeal/VB/Cd, "button": %HealBtn,
			"name": "治疗", "mp": CharacterStats.HEAL_COST, "needs_hp": true},
	{"panel": %SlotEmpower, "label": %SlotEmpower/VB/Cd, "button": %EmpowerBtn,
			"name": "强化", "mp": CharacterStats.EMPOWER_COST},
]
@onready var threat_rect: ColorRect = %ThreatRect
@onready var death_label: Label = %DeathLabel
@onready var pause_layer: Control = %PauseLayer
@onready var pause_settings_layer: Control = %PauseSettingsLayer
@onready var codex_layer: Control = %CodexLayer
@onready var codex_content: Label = %CodexContent
@onready var ach_content: Label = %AchContent
@onready var passive_layer: Control = %PassiveLayer
@onready var passive_cards: Array = [%PassiveCard0, %PassiveCard1, %PassiveCard2]

var _toast_timer := 0.0
var _toast_is_receipt := false
var _toast_is_reading := false
var _toast_backlog: Array[Dictionary] = []
var _receipt_backdrop: StyleBoxFlat
## 战斗播报位（击杀/商店反馈专用通道）
var _combat_toast: Label = Label.new()
var _combat_toast_timer := 0.0
var _region_name := ""
## 生态面板趋势：上一次 tick 的各区域总数与物种构成（对比出 ↑↓＋✕）
var _last_totals := {}
var _last_species := {}
## 技能冷却显示：最近一次推送的剩余值 + 本地流逝（订阅后本地衰减，不轮询玩法系统）
var _cd_values := [0.0, 0.0, 0.0, 0.0, 0.0]
var _cd_elapsed := 0.0
## 记录每次施放的实际冷却总长，包含被动/装备减冷却；圆环不能拿裸常量做分母。
var _cd_durations := [0.0, 0.0, 0.0, 0.0, 0.0]
## 最近已知蓝量（技能槽"蓝不足"置灰用）
var _mp_now := 0.0
var _mp_max_cache := 1.0
var _hp_known := false
var _mp_known := false
## 是否满血（治疗槽"满血无效"置灰用）
var _hp_full := false
## 三选一点击去重：下一帧才接受下一张，避免同帧重复按钮事件连领。
var _passive_pick_locked := false
var _passive_press_tokens: Dictionary = {}
var _death_tween: Tween
var _day_toast_count := 0
## 平滑条目标值（事件写入，_process 逼近）
var _hp_target := 0.0
var _mp_target := 0.0
var _xp_target := 0.0
## 血条白色残影（受击前血量的慢速追随显示）
var _hp_ghost := 0.0
var _hp_ghost_hold := 0.0
var _hp_max_cache := 1.0
var _hp_ghost_bar: ProgressBar
## Boss 顶部血条（代码构建，避免 .tscn 手术）
var _boss_layer: VBoxContainer
var _boss_name_label: Label
var _boss_bar: ProgressBar
# --- 物品系统（玩法 v7 P0） ---
## 商店页签容器（强化/补给/收购）与两页数据驱动按钮
var _supply_btns: Dictionary = {}
var _sell_btns: Dictionary = {}
## 物品栏弹层（阅读型：打开暂停世界，照图鉴口径）
var _inv_layer: Control
var _equipment_badge: Label
var _task_layer: Control
var _task_rows: VBoxContainer
var _task_snapshot: Array = []
var _tracked_quest_id := ""
var _pending_abandon_id := ""
var _task_details_open: Dictionary = {}
var _pending_items_hint_shown := false
var _guard_state := "idle"
var _guard_charge := 0
var _guard_strength := 0.0
var _guard_break_remaining := 0.0
var _guard_caption: Label
var _guard_dead := false
var _return_active := false
var _return_panel: VBoxContainer
var _return_label: Label
var _return_bar: ProgressBar
var _return_caption: Label
var _stat_layer: Control
var _stat_preview: Label
var _stat_owned: Label
var _stat_confirm: Button
var _stat_attribute := ""
var _passive_owned: Label
## 显式恢复预设；不因血量、精力或物品耗尽自动改用另一种资源。
const RECOVERY_ITEMS := ["life-pot", "medipack", "sushi", "onigiri", "water-pot"]
var _quick_btn: Button
var _quick_icon: TextureRect
var _quick_badge: Label
var _quick_id := ""
## 帧率显示（真机性能优化 2026-09-19 附赠）：settings.show_fps 控制，
## 4Hz 刷新（Engine.get_frames_per_second 本身是均值，快刷无意义）
var _fps_label: Label
var _fps_accum := 0.0
var _hud_plate: Panel
var _hp_value: Label
var _mp_value: Label

# --- 触控按钮图标（美术 v6 · TS 烘焙/合成图标，bake_structures 产线） ---
const ICON_ATTACK := preload("res://assets/ts/icons/attack.png")
const ICON_DASH := preload("res://assets/ts/icons/dash.png")
const ICON_HEAVY := preload("res://assets/ts/icons/heavy.png")
const ICON_BOLT := preload("res://assets/ts/icons/bolt.png")
const ICON_HEAL := preload("res://assets/ts/icons/heal_pot_red.png")
const ICON_EMPOWER := preload("res://assets/ts/icons/empower.png")
const ICON_ECO := preload("res://assets/ts/icons/eco.png")
const ICON_SHOP := preload("res://assets/ts/icons/shop.png")
const ICON_CODEX := preload("res://assets/ts/icons/cdr.png")
const ICON_COIN := preload("res://assets/ts/icons/coin.png")
const ICON_HEART := preload("res://assets/ts/icons/heart.png")
## 武器图标对位（TS Tools 件）：katana=武器磨刀（刀）、fork=法杖赋能
## （三叉法器）、sai=蛮力被动（叉手）
const ICON_KATANA := preload("res://assets/ts/icons/katana.png")
const ICON_FORK := preload("res://assets/ts/icons/fork.png")
const ICON_SAI := preload("res://assets/ts/icons/sai.png")
## 物品栏按钮（v7）：TS 皮袋 = 收纳意象
const ICON_BAG := preload("res://assets/ts/icons/bag.png")
## 升级三选一：被动 id → 图标（缺省用空卷轴）
const PASSIVE_ICONS := {
	"lifesteal": ICON_HEART, "atk_speed": ICON_DASH, "move": ICON_BOLT,
	"cdr": preload("res://assets/ts/icons/cdr.png"),
	"hp": preload("res://assets/ts/icons/hp_pot_blue.png"),
	"mp_regen": preload("res://assets/ts/icons/mp_pot_green.png"),
		"phys": ICON_SAI, "magic": ICON_BOLT, "gold": ICON_COIN,
	"xp": preload("res://assets/ts/icons/star_gold.png"),
	"heal_power": ICON_HEAL,
	"knock": preload("res://assets/ts/icons/knock_axe.png"),
	"sword_sweep": ICON_KATANA, "bolt_seek": ICON_BOLT, "bolt_split": ICON_FORK,
}
const PASSIVE_ICON_DEFAULT := preload("res://assets/ts/icons/cdr.png")


func _ready() -> void:
	EventBus.player_hp_changed.connect(_on_hp_changed)
	EventBus.player_mp_changed.connect(_on_mp_changed)
	EventBus.player_progress_changed.connect(_on_progress_changed)
	EventBus.gold_changed.connect(_on_gold_changed)
	EventBus.monster_killed_by_player.connect(_on_kill)
	EventBus.player_entered_region.connect(_on_region_entered)
	EventBus.sim_tick_completed.connect(_on_sim_tick)
	EventBus.hint_requested.connect(func(text: String) -> void: _toast(text))
	EventBus.exploration_read_requested.connect(_read_toast)
	_setup_fps_label()

	%BtnStrength.pressed.connect(_open_stat_preview.bind("strength"))
	%BtnAgility.pressed.connect(_open_stat_preview.bind("agility"))
	%BtnIntellect.pressed.connect(_open_stat_preview.bind("intellect"))

	%AttackBtn.button_down.connect(_queue_mobile_skill.bind("attack"))
	%DashBtn.button_down.connect(_queue_mobile_skill.bind("dash"))
	%HeavyBtn.button_down.connect(_queue_mobile_skill.bind("heavy"))
	%BoltBtn.button_down.connect(_queue_mobile_skill.bind("bolt"))
	%HealBtn.button_down.connect(_queue_mobile_skill.bind("heal"))
	%EmpowerBtn.button_down.connect(_queue_mobile_skill.bind("empower"))
	%BtnEco.pressed.connect(_toggle_ecology)
	%BtnShop.pressed.connect(_toggle_shop)
	%BtnShopClose.pressed.connect(func() -> void: _pop_modal(shop_panel))
	%BtnWeapon.pressed.connect(func() -> void: _try_buy("weapon"))
	%BtnStaff.pressed.connect(func() -> void: _try_buy("staff"))
	%BtnVigor.pressed.connect(func() -> void: _try_buy("vigor"))
	%BtnBag.pressed.connect(_toggle_inventory)
	# v7 物品：拾取播报 + 背包变化刷新快捷槽/物品栏（lambda 无捕获，安全）
	EventBus.item_reward_received.connect(_on_item_reward_received)
	EventBus.equipment_offer_changed.connect(_on_equipment_offer_changed)
	EventBus.inventory_changed.connect(func() -> void:
		_refresh_quick_slot()
		if _inv_layer != null and _inv_layer.visible:
			_refresh_inventory())
	EventBus.world_event.connect(func(text: String) -> void: _toast(text))
	EventBus.bounty_updated.connect(_on_bounty_updated)
	# 任务行（世界 v5 地标 NPC 委托）：空串隐藏（无任务时不占行高）
	EventBus.quest_updated.connect(_on_quest_updated)
	EventBus.quest_completed.connect(_on_quest_completed)
	# 任务行只打开小列表，跟踪与放弃为两个明确动作。
	EventBus.quest_list_changed.connect(_on_quest_list_changed)
	quest_label.mouse_filter = Control.MOUSE_FILTER_STOP
	quest_label.gui_input.connect(_on_quest_label_input)
	EventBus.bounty_completed.connect(func(text: String) -> void: _toast(text))
	EventBus.player_skills_changed.connect(_on_skills_changed)
	EventBus.player_guard_changed.connect(_on_player_guard_changed)
	EventBus.player_respawned.connect(_on_guard_respawned)
	EventBus.achievement_unlocked.connect(func(title: String) -> void: _toast("🏆 成就解锁：%s" % title))
	EventBus.region_threat_warning.connect(_on_threat_warning)
	EventBus.day_phase_changed.connect(_on_day_phase)
	EventBus.player_died.connect(_on_player_died)
	GameState.stats.leveled_up.connect(_on_leveled_up)

	%PauseBtn.pressed.connect(func() -> void:
		SfxManager.play("menu")
		_toggle_pause())
	%ResumeBtn.pressed.connect(_resume_game)
	%SaveBtn.pressed.connect(_save_progress)
	%PauseSettingsBtn.pressed.connect(_open_pause_settings)
	%PauseSettingsClose.pressed.connect(_close_pause_settings)
	%MenuBtn.pressed.connect(_back_to_menu)
	%BtnCodex.pressed.connect(_toggle_codex)
	# 关闭按钮必须与 C/ESC 走同一路径：图鉴打开时世界处于暂停态，
	# 只隐藏弹层会留下“画面恢复但整个世界永久停住”的触屏死锁。
	%CodexClose.pressed.connect(_close_codex)
	for i in 3:
		passive_cards[i].button_down.connect(_begin_passive_pick.bind(i))
		passive_cards[i].pressed.connect(_submit_passive_pick.bind(i))
	EventBus.touch_input_reset.connect(_cancel_passive_presses)
	GameState.stats.leveled_up.connect(func(new_level: int, _levels: int) -> void:
		_toast("升级！Lv.%d   属性点 +1" % new_level)
	)

	# 面板底 TS 化（美术 v6 §8 收口）：木桌=交易/收纳（游商/物品栏），
	# SpecialPaper=阅读/系统（暂停/图鉴/生态）——阅读类浅字在深纸上保对比
	HotwTheme.paper_panel(get_node("Root/PauseLayer/PausePanel"), HotwTheme.PAPER_SPECIAL)
	HotwTheme.paper_panel(shop_panel, HotwTheme.WOOD_TILE, 40)
	HotwTheme.paper_panel(get_node("Root/CodexLayer/CodexPanel"), HotwTheme.PAPER_SPECIAL)
	HotwTheme.paper_panel(ecology_panel, HotwTheme.PAPER_SPECIAL)
	# 升级三选一赐福卡：WoodTable_Slots 木瓦底
	for card: Button in passive_cards:
		HotwTheme.style_wood_card(card)
	# 面板标题换 TS 丝带签（原 Label 隐藏保留，场景结构/路径引用不动）
	_swap_title_ribbon("Root/PauseLayer/PausePanel/Margin/VB/Title", 4)
	_swap_title_ribbon("Root/ShopPanel/Margin/VB/Title", 2)
	_swap_title_ribbon("Root/CodexLayer/CodexPanel/Margin/VB/Title", 0)
	_swap_title_ribbon("Root/PassiveLayer/PassiveVB/PassiveTitle", 3, 360.0)

	toast_label.modulate.a = 0.0
	_setup_combat_toast()
	_setup_hp_ghost_bar()
	_setup_boss_bar()
	_setup_dialogue_bubble()
	_setup_shop_tabs()
	_setup_inventory_layer()
	_setup_choice_layers()
	_setup_quick_slot()
	_apply_theme()
	_setup_icon_buttons()
	_setup_stats_row()
	_setup_hud_hierarchy()
	_setup_mobile_controls()
	_setup_guard_control()
	_setup_six_button_hud()
	_equipment_badge = HotwTheme.add_badge(%BtnBag, "")
	_on_equipment_offer_changed()
	_apply_vignette()
	# 初值用真源实值：读档进世界（如 Lv.7 带 3 待分配点）时 HUD 不再闪显 Lv.1 空经验条
	_on_progress_changed(GameState.stats.level, GameState.stats.xp,
			GameState.stats.xp_to_next(), GameState.stats.pending_points)
	_on_gold_changed(GameState.gold)
	# 读档/菜单往返不再等待下一次升级信号；立即续接角色尚未领取的赐福。
	_refresh_menu_badge()


## 战斗播报位：与顶部世界事件/引导提示分离的第二条 toast 通道。
## 击杀与商店反馈高频而轻量（密集战斗时每秒数条），原单通道会被它们
## 反复覆盖，生态事件/引导词一闪即逝——拆开后各走各位互不打架。
func _setup_combat_toast() -> void:
	_combat_toast.anchor_left = toast_label.anchor_left
	_combat_toast.anchor_right = toast_label.anchor_right
	_combat_toast.offset_left = toast_label.offset_left
	_combat_toast.offset_right = toast_label.offset_right
	_combat_toast.offset_top = toast_label.offset_top + 52.0
	_combat_toast.offset_bottom = toast_label.offset_bottom + 52.0
	_combat_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_combat_toast.add_theme_font_size_override("font_size", 20)
	_combat_toast.add_theme_color_override("font_color", Color(1, 0.95, 0.8, 0.9))
	_combat_toast.modulate.a = 0.0
	toast_label.get_parent().add_child(_combat_toast)
	_place_below_modal_layers(_combat_toast)


## 追加生成的常驻浮层（战斗播报/Boss 血条）压到模态弹层（暂停/设置/图鉴/
## 三选一）之下：add_child 默认排到 Root 末尾，会画在弹层上面——升级选卡
## 瞬间顶部悬着一条冻结的 Boss 血条很出戏
func _place_below_modal_layers(node: Control) -> void:
	var root := get_node("Root") as Control
	var modal_idx: int = root.get_node("PauseLayer").get_index()
	root.move_child(node, modal_idx)


## 标题 Label 换 TS 丝带签：同容器同位插入、横向收缩居中（全屏面板不拉通整幅）；
## 原 Label 仅隐藏不删——场景树结构与其余代码的路径引用全部保持
func _swap_title_ribbon(node_path: String, color_idx: int, min_width := 240.0) -> void:
	var title := get_node_or_null(node_path) as Label
	if title == null:
		return
	var tag := HotwTheme.ribbon_tag(title.text, color_idx, min_width)
	tag.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var parent: Control = title.get_parent()
	parent.add_child(tag)
	parent.move_child(tag, title.get_index())
	title.visible = false


# ==================== NPC 对话气泡（美术 v6，TS RegularPaper 纸面） ====================
## RegularPaper 九宫格底 + 合成金边头像框 + TS 方钮 yes/no + 丝带名牌。
## 独立交互入口打开阅读层；攻击永远不承担打开或确认对话。
## 确认接单经 dialogue_confirmed 信号回到 QuestManager 结算
var _dialogue_panel: Control
var _dialogue_tag: Control
var _dialogue_text: Label
var _dialogue_text_scroll: ScrollContainer
var _dialogue_name: Label
var _dialogue_faceset: TextureRect
var _dialogue_yes: Button
var _dialogue_no: Button
var _dialogue_yes_label: Label
var _dialogue_no_label: Label
var _dialogue_quest: Dictionary = {}
var _dialogue_kind := ""
var _dialogue_timer := 0.0
## 对话发起 NPC 的世界位置（走开自动关气泡用；INF = 载荷未带位置不判距）
var _dialogue_origin := Vector2.INF
## 心形五帧条带（TS 色板合成件 heart_strip）：条带 80×16，帧 0-4 = 空→满
const HEART_STRIP := preload("res://assets/ts/icons/heart_strip.png")
var _heart_icon: TextureRect
var _heart_cache: Array[AtlasTexture] = []


func _heart_frame(idx: int) -> AtlasTexture:
	if _heart_cache.is_empty():
		for i in 5:
			var at := AtlasTexture.new()
			at.atlas = HEART_STRIP
			at.region = Rect2(i * 16.0, 0.0, 16.0, 16.0)
			_heart_cache.append(at)
	return _heart_cache[clampi(idx, 0, 4)]
const DIALOGUE_INFO_SECONDS := 3.5
const DIALOGUE_OFFER_SECONDS := 12.0
## 旧气泡时间/距离常量仅保留给既有外部引用；新阅读层暂停且由玩家关闭。
const DIALOGUE_WALKAWAY_RADIUS := 180.0


func _setup_dialogue_bubble() -> void:
	EventBus.npc_dialogue.connect(_open_dialogue)
	EventBus.dialogue_action.connect(_on_dialogue_action)
	var root := get_node("Root") as Control
	_dialogue_panel = Control.new()
	_dialogue_panel.name = "DialogueBubble"
	_dialogue_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_dialogue_panel.anchor_top = 0.5
	_dialogue_panel.anchor_bottom = 0.5
	# 给新增持盾钮留出空隙；1160×680 安全区下仍不遮挡右下战斗区。
	_dialogue_panel.position = Vector2(-300, -146)
	_dialogue_panel.size = Vector2(600, 252)
	_dialogue_panel.visible = false
	_dialogue_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_dialogue_panel)
	_place_below_modal_layers(_dialogue_panel)

	var bubble := NinePatchRect.new()
	# TS RegularPaper 拼合后的连续纸面，24px边饰保持清晰。
	bubble.name = "DialoguePaper"
	bubble.texture = _dialogue_paper_texture()
	bubble.patch_margin_left = 24
	bubble.patch_margin_top = 24
	bubble.patch_margin_right = 24
	bubble.patch_margin_bottom = 24
	bubble.set_anchors_preset(Control.PRESET_FULL_RECT)
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialogue_panel.add_child(bubble)

	var box := TextureRect.new()
	# v6：TS 无现成头像框 → 金边深底合成件（icon_frame）
	box.name = "PortraitFrame"
	box.texture = preload("res://assets/ts/icons/icon_frame.png")
	box.position = Vector2(20, 40)
	box.size = Vector2(96, 96)
	box.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	box.stretch_mode = TextureRect.STRETCH_SCALE
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialogue_panel.add_child(box)
	_dialogue_faceset = TextureRect.new()
	_dialogue_faceset.position = Vector2(32, 52)
	_dialogue_faceset.size = Vector2(72, 72)
	_dialogue_faceset.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_dialogue_faceset.stretch_mode = TextureRect.STRETCH_SCALE
	_dialogue_faceset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialogue_panel.add_child(_dialogue_faceset)

	# 名牌（v6 TS 丝带）：蓝青签横在气泡上缘，RibbonLabel 即名牌文本位；
	# 宽度随名字长度撑开（九宫 128 边距下带宽 = 宽 - 256）
	var name_tag := HotwTheme.ribbon_tag("", 0, 340.0)
	name_tag.position = Vector2(126, 4)
	name_tag.size = Vector2(340, 44)
	_dialogue_panel.add_child(name_tag)
	_dialogue_tag = name_tag
	_dialogue_name = name_tag.get_node("RibbonLabel")
	_dialogue_name.add_theme_font_size_override("font_size", 19)

	_dialogue_text = Label.new()
	_dialogue_text.position = Vector2(130, 52)
	_dialogue_text.size = Vector2(432, 112)
	_dialogue_text.add_theme_font_size_override("font_size", 18)
	_dialogue_text.add_theme_color_override("font_color", Color(0.16, 0.11, 0.06))
	# 浅羊皮纸面上深墨字（v6 收口：白字对比不足改墨色，禁改回浅色）
	_dialogue_text.add_theme_color_override("font_outline_color", Color(1.0, 0.97, 0.9, 0.35))
	_dialogue_text.add_theme_constant_override("outline_size", 3)
	_dialogue_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialogue_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_dialogue_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialogue_text_scroll = ScrollContainer.new()
	_dialogue_text_scroll.name = "DialogueTextScroll"
	_dialogue_text_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_dialogue_text_scroll.follow_focus = true
	_dialogue_panel.add_child(_dialogue_text_scroll)
	_dialogue_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dialogue_text.size = Vector2.ZERO
	_dialogue_text_scroll.add_child(_dialogue_text)
	# 无操作透明表面复用已验证的独立触点/滚动取消，不依赖单指鼠标模拟。
	var reading_surface := DialogueScrollSurface.new()
	reading_surface.name = "DialogueReadingSurface"
	reading_surface.disabled = true
	reading_surface.focus_mode = Control.FOCUS_NONE
	reading_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reading_surface.input_allowed = _can_use_reading_control
	for state_name: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		reading_surface.add_theme_stylebox_override(state_name, StyleBoxEmpty.new())
	_dialogue_text.add_child(reading_surface)
	reading_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 明确的文字按钮取代无字方块；正文和操作各占一行，不把标签挤在纸面外。
	_dialogue_yes = Button.new()
	_dialogue_yes.position = Vector2(260, 178)
	_dialogue_yes.size = Vector2(144, 56)
	HotwTheme.style_ts_square_button(_dialogue_yes)
	_dialogue_yes.pressed.connect(_on_dialogue_action.bind("confirm"))
	_dialogue_panel.add_child(_dialogue_yes)
	_dialogue_no = Button.new()
	_dialogue_no.position = Vector2(420, 178)
	_dialogue_no.size = Vector2(144, 56)
	HotwTheme.style_ts_square_button(_dialogue_no)
	_dialogue_no.pressed.connect(_on_dialogue_action.bind("decline"))
	_dialogue_panel.add_child(_dialogue_no)
	_dialogue_yes_label = _dialogue_action_label(_dialogue_yes, "接取委托")
	_dialogue_no_label = _dialogue_action_label(_dialogue_no, "暂时离开")


## RegularPaper 是三行三列的独立64px切片，片间留64px透明槽；
## 先拼成连续纸面再九宫拉伸，不能把透明槽当正文背景。
func _dialogue_paper_texture() -> Texture2D:
	var source := preload("res://assets/ts/UI Elements/UI Elements/Papers/RegularPaper.png").get_image()
	if source.is_compressed():
		source.decompress()
	var paper := Image.create(192, 192, false, Image.FORMAT_RGBA8)
	for row in 3:
		for column in 3:
			paper.blit_rect(source, Rect2i(column * 128, row * 128, 64, 64),
					Vector2i(column * 64, row * 64))
	return ImageTexture.create_from_image(paper.get_region(paper.get_used_rect()))


func _dialogue_action_label(button: Button, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", HotwTheme.TEXT)
	label.add_theme_color_override("font_outline_color", Color("17232c"))
	label.add_theme_constant_override("outline_size", 3)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(label)
	return label


func _open_dialogue(payload: Dictionary) -> void:
	GameState.dialogue_open = true
	SfxManager.play("voice%d" % (1 + randi() % 4))
	_dialogue_kind = str(payload.get("kind", ""))
	_dialogue_action_name = str(payload.get("action", ""))
	_dialogue_back_action_name = str(payload.get("back_action", ""))
	var origin: Variant = payload.get("origin", Vector2.INF)
	_dialogue_origin = origin if origin is Vector2 else Vector2.INF
	_dialogue_quest = payload.get("quest", {}) if _dialogue_kind in ["quest", "claim"] else {}
	_dialogue_options = payload.get("options", []).duplicate(true)
	_dialogue_questions = QuestPresentation.dialogue_questions(payload)
	_dialogue_rules = QuestPresentation.dialogue_rules(payload)
	_dialogue_reading_page = ""
	_dialogue_question_index = -1
	_dialogue_selected_option = {}
	_dialogue_name.text = str(payload.get("giver", ""))
	_dialogue_text.text = QuestPresentation.action_prompt(payload)
	_dialogue_text.set_meta("opening_text", _dialogue_text.text)
	_dialogue_text_scroll.scroll_vertical = 0
	var face_path := str(payload.get("faceset", ""))
	_dialogue_faceset.texture = load(face_path) if not face_path.is_empty() and ResourceLoader.exists(face_path) else null
	var has_offer := not _dialogue_quest.is_empty() or _dialogue_kind in ["shop", "camp_action", "story_result"]
	_dialogue_has_offer = has_offer
	_dialogue_yes.visible = has_offer
	_dialogue_no.visible = true
	_dialogue_yes_label.visible = true
	_dialogue_no_label.visible = true
	_dialogue_yes_label.text = str(payload.get("confirm_text", "交付领奖" if _dialogue_kind == "claim" else ("进入商店" if _dialogue_kind == "shop" else ("继续委托" if _dialogue_kind == "camp_action" else "接取委托"))))
	_dialogue_confirm_text = _dialogue_yes_label.text
	_dialogue_no_label.text = "返回上一层" if not _dialogue_back_action_name.is_empty() else "返回 / 关闭"
	_show_dialogue_options()
	_push_modal(_dialogue_panel)
	if _gesture_gate != null:
		_gesture_gate.require_release()
	_layout_dialogue()


func _on_dialogue_action(action: String) -> void:
	if not _dialogue_panel.visible:
		return
	if action != "confirm":
		if not _dialogue_reading_page.is_empty():
			_return_dialogue_reading()
		elif not _dialogue_selected_option.is_empty():
			_dialogue_selected_option = {}
			_show_dialogue_options()
		else:
			var back_action := _dialogue_back_action_name
			_close_dialogue()
			if not back_action.is_empty():
				EventBus.camp_quest_action_requested.emit(back_action)
		return
	if _gesture_gate != null and not _gesture_gate.armed:
		return
	if _dialogue_kind == "camp_choice" and (_dialogue_selected_option.is_empty() or not bool(_dialogue_selected_option.get("enabled", true))):
		return
	var kind := _dialogue_kind
	var quest := _dialogue_quest.duplicate(true)
	var choice_action := str(_dialogue_selected_option.get("action", _dialogue_action_name))
	_close_dialogue()
	SfxManager.play("menu")
	if kind in ["camp_choice", "camp_action"]:
		EventBus.emit_signal("camp_quest_action_requested", choice_action)
	elif kind == "claim" and not quest.is_empty():
		EventBus.quest_claim_requested.emit(str(quest.get("id", "")))
	elif not quest.is_empty():
		EventBus.dialogue_confirmed.emit(quest)
	elif kind == "shop":
		_toggle_shop()


func _close_dialogue() -> void:
	_pop_modal(_dialogue_panel)
	_dialogue_panel.hide()
	_dialogue_quest = {}
	_dialogue_kind = ""
	_dialogue_action_name = ""
	_dialogue_back_action_name = ""
	_dialogue_options.clear()
	_dialogue_questions.clear()
	_dialogue_rules = ""
	_dialogue_reading_page = ""
	_dialogue_question_index = -1
	_dialogue_has_offer = false
	_dialogue_confirm_text = ""
	_dialogue_selected_option.clear()
	_dialogue_origin = Vector2.INF
	GameState.dialogue_open = false
	_release_gameplay_touches()


func _exit_tree() -> void:
	# 回菜单/退场景兜底：对话开关残留 true 会永久吞掉攻击键路由
	GameState.dialogue_open = false


func _process_dialogue(_delta: float) -> void:
	# Reading is user-paced. No expiry, walking timeout, or combat confirmation.
	pass


func _toast_combat(message: String) -> void:
	_combat_toast.text = message
	_combat_toast.modulate.a = 1.0
	_combat_toast_timer = COMBAT_TOAST_DURATION


## 血条白色残影层：残影条占血条原有的 VBox 槽位（自带最小尺寸），
## 血条本体改挂到残影条内部、满锚随动——红填充画在白填充之上，只露出
## "刚掉的那截"白色；底色由残影条的 background 提供（血条本体背景透明，
## 见 _apply_theme）。两个兄弟槽在 VBox 里是上下堆叠不重叠的，白条会整条
## 露在红条上方——此前残影无最小尺寸（槽位高度 0）+ 被血条不透明背景盖住，
## 功能完全不可见；嵌套方案让两层真正同几何
func _setup_hp_ghost_bar() -> void:
	_hp_ghost_bar = ProgressBar.new()
	_hp_ghost_bar.name = "HPGhostBar"
	_hp_ghost_bar.custom_minimum_size = hp_bar.custom_minimum_size
	_hp_ghost_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_ghost_bar.show_percentage = false
	_hp_ghost_bar.add_theme_stylebox_override("fill", _bar_fill(Color(1.0, 0.92, 0.85, 0.9)))
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.06, 0.08, 0.85)
	bg.set_corner_radius_all(4)
	_hp_ghost_bar.add_theme_stylebox_override("background", bg)
	var parent: Control = hp_bar.get_parent()
	parent.add_child(_hp_ghost_bar)
	parent.move_child(_hp_ghost_bar, hp_bar.get_index())
	# 血条本体入住残影条（reparent 不改 owner，%HPBar 引用不受影响）
	hp_bar.reparent(_hp_ghost_bar)
	hp_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hp_bar.custom_minimum_size = Vector2.ZERO
	hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE


## Boss status stays in the top chrome when there is room. A compact,
## readable name and real health bar replace the large ribbon over the arena.
func _setup_boss_bar() -> void:
	var name_tag := PanelContainer.new()
	name_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_tag.custom_minimum_size = Vector2(240, 24)
	var name_bg := StyleBoxFlat.new()
	name_bg.bg_color = Color(0.075, 0.11, 0.14, 0.91)
	name_bg.border_color = Color("a78a61")
	name_bg.set_border_width_all(1)
	name_bg.set_corner_radius_all(3)
	name_bg.content_margin_top=1.0
	name_bg.content_margin_bottom=1.0
	name_tag.add_theme_stylebox_override("panel", name_bg)
	_boss_name_label = Label.new()
	_boss_name_label.name="BossName"
	_boss_name_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	_boss_name_label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	_boss_name_label.add_theme_font_size_override("font_size", 17)
	_boss_name_label.add_theme_color_override("font_color", Color("f5e4c1"))
	_boss_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_tag.add_child(_boss_name_label)
	_boss_layer = VBoxContainer.new()
	_boss_layer.add_theme_constant_override("separation", 1)
	_boss_layer.add_child(name_tag)
	_boss_bar = ProgressBar.new()
	_boss_bar.custom_minimum_size = Vector2(240, 16)
	_boss_bar.show_percentage = false
	_boss_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Retain the continuous source slot and red fill. Compact vertical margins
	# keep a positive stretchable center at the lower height.
	var fill := StyleBoxTexture.new()
	fill.texture = HotwTheme.cropped_texture(HotwTheme.TS_UI + "/Bars/BigBar_Fill.png")
	fill.texture_margin_left = 14.0
	fill.texture_margin_top = 3.0
	fill.texture_margin_right = 14.0
	fill.texture_margin_bottom = 3.0
	fill.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	_boss_bar.add_theme_stylebox_override("fill", fill)
	var boss_bg := StyleBoxTexture.new()
	boss_bg.texture = HotwTheme.big_bar_base_texture()
	boss_bg.texture_margin_left = 16.0
	boss_bg.texture_margin_top = 3.0
	boss_bg.texture_margin_right = 16.0
	boss_bg.texture_margin_bottom = 3.0
	_boss_bar.add_theme_stylebox_override("background", boss_bg)
	_boss_layer.add_child(_boss_bar)
	_boss_layer.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_boss_layer.visible = false
	_boss_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(get_node("Root") as Control).add_child(_boss_layer)
	_place_below_modal_layers(_boss_layer)
	_boss_layer.resized.connect(_layout_world_toast)
	EventBus.boss_tracked.connect(_on_boss_tracked)
	EventBus.boss_hp_changed.connect(_on_boss_hp)


func _on_boss_tracked(active: bool, boss_name: String) -> void:
	_boss_layer.visible = active
	if active:
		_boss_name_label.text = "⚔ %s" % boss_name
		_layout_boss_hud()
		# Region, tutorial and threat notices can arrive before the tracking
		# signal. Keep the newest one visible and play the rest sequentially.
		if not _toast_is_receipt and not _toast_is_reading and _toast_timer > 0.0 and toast_label.text.contains("\n"):
			var lines := toast_label.text.split("\n", false)
			var chosen := lines.size()-1
			for i in lines.size():
				if _boss_priority_notice(lines[i]):
					chosen=i
			var selected := lines[chosen]
			lines.remove_at(chosen)
			if not lines.is_empty():
				_queue_normal_toast("\n".join(lines))
			_show_toast(selected, false)
	_layout_world_toast()


func _layout_world_toast() -> void:
	var top := 154.0
	var fighting := _boss_layer != null and _boss_layer.visible
	if fighting:
		var boss_height := maxf(_boss_layer.size.y, _boss_layer.get_combined_minimum_size().y)
		top = maxf(106.0, _boss_layer.position.y + boss_height + 12.0)
	toast_label.add_theme_font_size_override("font_size", 18 if fighting else 20)
	var root := get_node("Root") as Control
	if (fighting or _toast_is_reading) and not _toast_is_receipt:
		# Ordinary notices belong near the status panel, out of the central
		# view of the target and ground warning. Receipts retain their full
		# center presentation instead of being squeezed into this lane.
		toast_label.offset_left = -root.size.x*0.5+24.0
		toast_label.offset_right = toast_label.offset_left+minf(392.0,root.size.x*0.35)
		toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	else:
		toast_label.offset_left = -246.0
		toast_label.offset_right = 246.0
		toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.offset_top = top
	toast_label.offset_bottom = top + 68.0


func _layout_boss_hud() -> void:
	if _boss_layer == null:
		return
	var root: Control = get_node("Root")
	var right: float = %Minimap.position.x - 12.0
	var left: float = maxf(_hud_plate.position.x + _hud_plate.size.x,
		_tracked_plate.position.x + _tracked_plate.size.x) + 12.0
	var gap := right - left
	var width := 0.0
	var x := 0.0
	var y := 0.0
	if gap >= 240.0:
		width = minf(gap, 320.0)
		x = clampf((root.size.x-width)*0.5, left, right-width)
		y = 16.0
	else:
		# An expanded quest log or a narrower safe area occupies the upper
		# lane. Drop only the short status strip beneath it, not the action UI.
		width = clampf((right-root.size.x*0.5)*2.0, 180.0, 280.0)
		x = minf((root.size.x-width)*0.5, right-width)
		y = maxf(106.0, _tracked_plate.position.y + _tracked_plate.size.y + 6.0)
	_boss_bar.custom_minimum_size.x = width
	(_boss_layer.get_child(0) as Control).custom_minimum_size.x = width
	_boss_layer.reset_size()
	_boss_layer.size.x = width
	_boss_layer.position = Vector2(x, y)
	_layout_world_toast()


func _on_boss_hp(current: float, maximum: float) -> void:
	_boss_bar.max_value = maximum
	_boss_bar.value = current


## iOS 刘海/Home 指示条的安全区内收已统一由 Root 上的 SafeAreaRoot
## 组件承担（hud.tscn），主菜单同一套——hud 不再自带 _apply_safe_area。


# --- 视觉主题（深色玻璃拟态 + 金色强调，代码生成免维护 .tres） ---

func _apply_theme() -> void:
	(get_node("Root") as Control).theme = HotwTheme.glass_theme()

	# 进度条三色（血/蓝/经验）：TS BigBar_Fill 烘色平铺纹理（v6）
	hp_bar.add_theme_stylebox_override("fill", _ts_bar_fill("bar_fill_red"))
	mp_bar.add_theme_stylebox_override("fill", _ts_bar_fill("bar_fill_blue"))
	xp_bar.add_theme_stylebox_override("fill", _ts_bar_fill("bar_fill_gold"))
	for bar: ProgressBar in [mp_bar, xp_bar]:
		bar.add_theme_stylebox_override("background", _ts_bar_base())
	# 血条本体背景透明：底色由其后绘制的白色残影条携带（_setup_hp_ghost_bar），
	# 不透明背景会把残影整条盖住——"刚掉的白截"永远不可见
	var hp_bg := StyleBoxFlat.new()
	hp_bg.bg_color = Color(0, 0, 0, 0)
	hp_bg.set_corner_radius_all(4)
	hp_bar.add_theme_stylebox_override("background", hp_bg)


func _bar_fill(c: Color) -> StyleBoxFlat:
	var fill := StyleBoxFlat.new()
	fill.bg_color = c
	fill.set_corner_radius_all(4)
	return fill


## TS 条填充纹理（BigBar_Fill 烘色件，横向平铺）
func _ts_bar_fill(tex_name: String) -> StyleBoxFlat:
	# 原烘色条含绿色底半帧，缩小时会混成黄白；语义色直接绘制，保留硬边像素轮廓。
	var colors := {"bar_fill_red": Color("d96a62"), "bar_fill_blue": Color("659cc9"),
		"bar_fill_gold": Color("d6b66e")}
	var sb := StyleBoxFlat.new()
	sb.bg_color = colors.get(tex_name, HotwTheme.GOLD)
	sb.border_color = sb.bg_color.lightened(0.28)
	sb.border_width_top = 2
	sb.set_corner_radius_all(2)
	return sb


## TS 条框（SmallBar_Base 九宫：端帽保留、上下窄边）
func _ts_bar_base() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("0c1721")
	sb.border_color = Color("64797e")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	return sb


## 触控按钮图形化（MOBA 布局）：攻击大圆钮 + 五技能圆钮 + 冷却遮罩/数字/
## 蓝耗角标，右上功能钮改小圆图标钮。节点名与 button_down 触发全保留，
## 只换视觉层——图标/遮罩子节点全部鼠标穿透，不挡按钮命中。
## 底座 v6 起为 TS 圆钮两态（攻击=红、技能/功能=蓝），替代玻璃拟态圆。
func _setup_icon_buttons() -> void:
	HotwTheme.style_ts_round_button(%AttackBtn, true)
	HotwTheme.add_icon(%AttackBtn, ICON_ATTACK, 28.0)
	_add_button_caption(%AttackBtn, "攻击")
	var skill_btns: Array = [%DashBtn, %HeavyBtn, %BoltBtn, %HealBtn, %EmpowerBtn]
	var skill_icons: Array = [ICON_DASH, ICON_HEAVY, ICON_BOLT, ICON_HEAL, ICON_EMPOWER]
	for i in skill_btns.size():
		var btn: Button = skill_btns[i]
		HotwTheme.style_ts_round_button(btn)
		var icon := HotwTheme.add_icon(btn, skill_icons[i], 22.0)
		_add_button_caption(btn, str(skill_cds[i]["name"]))
		var cd_parts := HotwTheme.add_cd_overlay(btn)
		var cost := HotwTheme.add_badge(btn, str(int(skill_cds[i]["mp"])))
		cost.offset_top = -39
		cost.offset_bottom = -21
		skill_cds[i]["icon"] = icon
		skill_cds[i]["overlay"] = cd_parts["overlay"]
		skill_cds[i]["cd_label"] = cd_parts["cd"]
	# 右上功能钮行（小地图正下方）：圆形小图标钮（生态/图鉴/商店/物品），暂停保留 ‖ 字形
	for pair: Array in [[%BtnEco, ICON_ECO], [%BtnCodex, ICON_CODEX], [%BtnShop, ICON_SHOP],
			[%BtnBag, ICON_BAG]]:
		var btn: Button = pair[0]
		HotwTheme.style_ts_round_button(btn)
		btn.text = ""
		HotwTheme.add_icon(btn, pair[1], 18.0)
	HotwTheme.style_ts_round_button(%PauseBtn)
	# 暂停面板/商店/三选一的图标走 Button.icon（文字说明保留，图标辅助扫读）
	%ResumeBtn.icon = preload("res://assets/ts/icons/play.png")
	%SaveBtn.icon = preload("res://assets/ts/icons/save.png")
	%PauseSettingsBtn.icon = preload("res://assets/ts/icons/star_gold.png")
	%MenuBtn.icon = preload("res://assets/ts/UI Elements/UI Elements/Swords/Swords.png")
	%ResumeBtn.expand_icon = true
	%SaveBtn.expand_icon = true
	%PauseSettingsBtn.expand_icon = true
	%MenuBtn.expand_icon = true


## 顶部资源行图形化：金币行加金币图标（等级/区域文字保留），血条左侧挂心形。
func _setup_stats_row() -> void:
	# 金币行：StatsLabel 移入 HBox，前置金币图标（reparent 不改 owner，%引用不受影响）
	var row := HBoxContainer.new()
	row.name = "StatsRow"
	row.add_theme_constant_override("separation", 6)
	var coin := TextureRect.new()
	coin.texture = ICON_COIN
	coin.custom_minimum_size = Vector2(16, 16)
	coin.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	coin.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(coin)
	var parent: Control = stats_label.get_parent()
	parent.add_child(row)
	parent.move_child(row, stats_label.get_index())
	stats_label.reparent(row)
	# 血条前的心形：TopLeft 左移让位，图标绝对定位贴条头；
	# TS 合成心形五帧条带（80×16）按血量比例换帧（0=空心 … 4=满心）
	parent.offset_left += 30.0
	var heart := TextureRect.new()
	heart.texture = _heart_frame(4)
	heart.position = Vector2(11, 12)
	heart.custom_minimum_size = Vector2(26, 26)
	heart.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	heart.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	heart.size = Vector2(26, 26)
	heart.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.get_parent().add_child(heart)
	_place_below_modal_layers(heart)
	_heart_icon = heart
	# MP 条头标记（v6 TS 蓝药图标）：贴条左侧作蓝量标识
	var kunai := TextureRect.new()
	kunai.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	kunai.texture = preload("res://assets/ts/icons/mp_pot_green.png")
	kunai.position = Vector2(-28, -1)
	kunai.custom_minimum_size = Vector2(20, 20)
	kunai.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	kunai.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	kunai.size = Vector2(20, 20)
	kunai.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mp_bar.add_child(kunai)


## 常驻信息只占两个角：深色阅读底与细色条给角色/战场留出视觉中心。
func _setup_hud_hierarchy() -> void:
	var root := get_node("Root") as Control
	var top := get_node("Root/TopLeft") as VBoxContainer
	top.position = Vector2(52, 26)
	top.size = Vector2(286, 150)
	top.add_theme_constant_override("separation", 7)
	_hud_plate = Panel.new()
	_hud_plate.name = "StatusPlate"
	_hud_plate.position = Vector2(14, 14)
	_hud_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := HotwTheme.panel_style()
	style.bg_color = Color(0.065, 0.105, 0.14, 0.91)
	style.border_color = Color("607b80")
	_hud_plate.add_theme_stylebox_override("panel", style)
	root.add_child(_hud_plate)
	root.move_child(_hud_plate, top.get_index())
	top.resized.connect(_resize_status_plate)
	var eco_vb := ecology_panel.get_node("EcoMargin/EcoVB") as VBoxContainer
	var eco_scroll := ScrollContainer.new()
	eco_scroll.name = "EcoScroll"
	eco_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	eco_scroll.custom_minimum_size = Vector2(364, 168)
	eco_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	eco_vb.add_child(eco_scroll)
	ecology_label.reparent(eco_scroll)
	ecology_label.custom_minimum_size.x = 352
	ecology_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(ecology_panel.get_node("EcoMargin/EcoVB/EcologyTitle") as Label).add_theme_font_size_override("font_size", 16)
	_resize_status_plate()
	_heart_icon.position = Vector2(22, 27)
	_heart_icon.size = Vector2(22, 22)
	_hp_ghost_bar.custom_minimum_size = Vector2(286, 24)
	mp_bar.custom_minimum_size = Vector2(286, 18)
	xp_bar.custom_minimum_size = Vector2(286, 6)
	_hp_value = _bar_value_label(hp_bar)
	_mp_value = _bar_value_label(mp_bar)
	stats_label.add_theme_font_size_override("font_size", 18)
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_label.custom_minimum_size.x = 252
	for label: Label in [bounty_label, quest_label]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 286
		label.add_theme_font_size_override("font_size", 16)
		label.add_theme_color_override("font_outline_color", Color("16242d"))
		label.add_theme_constant_override("outline_size", 2)
	toast_label.add_theme_font_size_override("font_size", 20)
	toast_label.add_theme_color_override("font_outline_color", Color("16242d"))
	toast_label.add_theme_constant_override("outline_size", 5)
	toast_label.offset_left = -246
	toast_label.offset_right = 246
	toast_label.offset_top = 24
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_toast.add_theme_color_override("font_outline_color", Color("16242d"))
	_combat_toast.add_theme_constant_override("outline_size", 4)
	%BtnEco.position = Vector2(362, 18)
	%BtnEco.size = Vector2(80, 80)
	_add_button_caption(%BtnEco, "生态")
	for pair: Array in [[%BtnBag, "背包"], [%BtnCodex, "图鉴"], [%BtnShop, "商店"], [%PauseBtn, "暂停"]]:
		_add_button_caption(pair[0], pair[1])
	%Minimap.offset_top = 24
	%Minimap.offset_bottom = 144
	for i in 4:
		var button: Button = [%BtnBag, %BtnCodex, %BtnShop, %PauseBtn][i]
		button.offset_left = -352 + i * 84
		button.offset_right = button.offset_left + 80
		button.offset_top = 156
		button.offset_bottom = 236
	stat_buttons.offset_top = 248
	stat_buttons.offset_bottom = 302
	# 无补给时保留可识别的空槽，而不是只剩一块无义图标。
	_add_button_caption(_quick_btn, "补给")
	# 战斗控件有独立键位；不进入Tab链，避免暂停后键盘焦点绕到遮罩背后。
	for name: String in ["AttackBtn", "DashBtn", "HeavyBtn", "BoltBtn", "HealBtn", "EmpowerBtn", "ShieldBtn", "QuickSlotBtn", "BtnEco", "BtnBag", "BtnCodex", "BtnShop", "PauseBtn"]:
		(root.get_node(name) as Button).focus_mode = Control.FOCUS_NONE
	for button: Button in stat_buttons.get_children():
		button.focus_mode = Control.FOCUS_NONE
	death_label.add_theme_color_override("font_outline_color", Color("16242d"))
	death_label.add_theme_constant_override("outline_size", 6)


## 先绑定既有动作与回城事件；六键布局随后将低频项归入菜单。
## 全部保留 Root 安全区锚点与原输入动作，不缩放触摸区来迁就平板。
func _setup_mobile_controls() -> void:
	for node_name: String in ["AttackBtn", "DashBtn", "HeavyBtn", "BoltBtn", "HealBtn", "EmpowerBtn", "QuickSlotBtn", "ReturnTownBtn"]:
		var button: Button = get_node("Root/" + node_name)
		button.focus_mode = Control.FOCUS_NONE
		button.set("input_allowed", _can_use_mobile_controls)
		button.tooltip_text = {"AttackBtn": "攻击 · 只出招，不与居民交互", "DashBtn": "冲刺 · Shift / K", "HeavyBtn": "重击 · L", "BoltBtn": "法弹 · I", "HealBtn": "治疗 · H", "EmpowerBtn": "强化 · U", "QuickSlotBtn": "使用预设恢复方式；不会自动替换资源", "ReturnTownBtn": "返回出生城镇；移动、出招或受击将取消"}[node_name]
	HotwTheme.style_ts_round_button(%ReturnTownBtn)
	HotwTheme.add_icon(%ReturnTownBtn, preload("res://assets/ts/structures_baked/ts_house1.png"), 18)
	_add_button_caption(%ReturnTownBtn, "回城")
	_return_caption = %ReturnTownBtn.get_node("Caption")
	%ReturnTownBtn.pressed.connect(func() -> void:
		if _can_use_mobile_controls():
			EventBus.return_to_town_requested.emit())
	EventBus.return_to_town_progress.connect(_on_return_to_town_progress)
	_return_panel = VBoxContainer.new()
	_return_panel.name = "ReturnTownProgress"
	_return_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_return_panel.offset_left = -714
	_return_panel.offset_right = -442
	_return_panel.offset_top = -184
	_return_panel.offset_bottom = -126
	_return_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_return_panel.visible = false
	get_node("Root").add_child(_return_panel)
	_place_below_modal_layers(_return_panel)
	_return_label = _readable_label("", 16)
	_return_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_return_label.add_theme_constant_override("outline_size", 4)
	_return_label.add_theme_color_override("font_outline_color", Color("17232c"))
	_return_panel.add_child(_return_label)
	_return_bar = ProgressBar.new()
	_return_bar.custom_minimum_size = Vector2(0, 10)
	_return_bar.show_percentage = false
	_return_bar.add_theme_stylebox_override("background", _ts_bar_base())
	_return_bar.add_theme_stylebox_override("fill", _bar_fill(HotwTheme.GOLD))
	_return_panel.add_child(_return_bar)
	quest_label.custom_minimum_size.y = 44
	quest_label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_on_quest_updated(quest_label.text)


## 盾是独立的持续动作，不占用或重排原来的五个技能槽。
func _setup_guard_control() -> void:
	var button: Button = guard_button
	button.set("input_allowed", _can_use_guard_control)
	HotwTheme.style_ts_round_button(button)
	var title := _readable_label("盾 · F", 13)
	title.name = "GuardTitle"
	title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 2
	title.offset_bottom = 22
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_constant_override("outline_size", 3)
	title.add_theme_color_override("font_outline_color", Color("17232c"))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(title)
	_add_button_caption(button, "按住举盾")
	_guard_caption = button.get_node("Caption")
	_guard_caption.add_theme_font_size_override("font_size", 14)
	_guard_caption.offset_top = -22
	_guard_caption.offset_bottom = 0
	_guard_strength = GameState.stats.guard_strength()
	_on_player_guard_changed(_guard_state, _guard_charge, _guard_strength, _guard_break_remaining)


func _can_use_guard_control() -> bool:
	return _can_use_mobile_controls() and not GameState.dialogue_open and not _guard_dead


func _on_guard_respawned() -> void:
	_guard_dead = false
	if is_instance_valid(guard_button):
		guard_button.disabled = false
	_refresh_guard_caption()


func _on_player_guard_changed(state: String, charge: int, strength: float, break_remaining: float) -> void:
	# 盾控件退树会同步取消输入并收到最后一次快照；此时 owner 查找已经失效。
	if is_queued_for_deletion() or not is_instance_valid(guard_button) \
			or not guard_button.is_inside_tree() or guard_button.is_queued_for_deletion():
		return
	_guard_state = state
	_guard_charge = clampi(charge, 0, CharacterStats.GUARD_MAX_CHARGE)
	_guard_strength = strength
	_guard_break_remaining = maxf(break_remaining, 0.0)
	var button: Button = guard_button
	button.call("set_guard_feedback", state, _guard_charge)
	button.tooltip_text = "按住 F / 按钮举盾，松手反击；滑出取消\n正面%d° · 挡击蓄力（最多%d格）\n承受%.0f强度 · 强攻或精力耗尽会破防\n每秒%.0f精力且停止回复 · 移速%d%%" % [
		roundi(rad_to_deg(CharacterStats.GUARD_HALF_ARC) * 2.0), CharacterStats.GUARD_MAX_CHARGE,
		strength, CharacterStats.GUARD_DRAIN_PER_SEC, roundi(CharacterStats.GUARD_MOVE_MULT * 100.0)]
	_refresh_guard_caption()


func _refresh_guard_caption() -> void:
	if not is_instance_valid(_guard_caption) or not _guard_caption.is_inside_tree():
		return
	var caption := "按住举盾"
	var color := HotwTheme.TEXT
	match _guard_state:
		"raising":
			caption = "举盾中"
			color = Color("a3daec")
		"guarding":
			caption = "松手反击" if _guard_charge > 0 else "正面格挡"
			color = HotwTheme.GOLD if _guard_charge > 0 else Color("a3daec")
		"counter":
			caption = "反击"
			color = HotwTheme.GOLD
		"broken":
			caption = "破防 %.1f" % _guard_break_remaining
			color = Color("f18c78")
	if _guard_dead:
		caption = "重生中"
	if _guard_caption.text != caption:
		_guard_caption.text = caption
	if _guard_caption.get_theme_color("font_color") != color:
		_guard_caption.add_theme_color_override("font_color", color)


func _can_use_mobile_controls() -> bool:
	return not get_tree().paused and not shop_panel.visible and not GameState.dialogue_open


func _release_gameplay_touches() -> void:
	TouchInput.reset()


func _on_return_to_town_progress(active: bool, remaining: float, total: float) -> void:
	_return_active = active
	_return_panel.visible = active
	_return_caption.text = "取消回城" if active else "回城"
	var menu_recall := pause_layer.find_child("MenuRecall", true, false) as Button
	if menu_recall != null:
		menu_recall.text = "取消回城" if active else "回城"
	if active:
		var text := "回城中 %.1f秒 · 再点取消\n移动、出招或受击也会取消" % remaining
		if _return_label.text != text:
			_return_label.text = text
		_return_bar.max_value = maxf(total, 0.01)
		_return_bar.value = clampf(total - remaining, 0, total)


func _resize_status_plate() -> void:
	if _hud_plate != null:
		_hud_plate.size = Vector2(292, 88) if _shortcut_btn != null else Vector2(338, 150)


func _bar_value_label(bar: ProgressBar) -> Label:
	var label := Label.new()
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color("fcf4e0"))
	label.add_theme_color_override("font_outline_color", Color("17232c"))
	label.add_theme_constant_override("outline_size", 3)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(label)
	return label


func _add_button_caption(button: Button, caption: String) -> void:
	var label := Label.new()
	label.name = "Caption"
	label.text = caption
	label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -19
	label.offset_bottom = 1
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", HotwTheme.TEXT)
	label.add_theme_color_override("font_outline_color", Color("17232c"))
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(label)


## 全屏暗角：程序生成径向渐变纹理，弱化边缘聚焦画面中心。
## 128² 生成后拉伸铺屏——暗角本就是模糊渐变，低分辨率无可感差异，
## 避免 512² 双重循环 26 万次 set_pixel 的移动端启动卡顿
func _apply_vignette() -> void:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size, size) / 2.0
	for y in size:
		for x in size:
			var d: float = Vector2(x, y).distance_to(center) / (size * 0.72)
			var a: float = clampf((d - 0.55) / 0.45, 0.0, 1.0) * 0.38
			img.set_pixel(x, y, Color(0, 0, 0, a))
	var tex := ImageTexture.create_from_image(img)
	var sprite := TextureRect.new()
	sprite.texture = tex
	sprite.stretch_mode = TextureRect.STRETCH_SCALE
	sprite.anchor_right = 1.0
	sprite.anchor_bottom = 1.0
	sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sprite)
	move_child(sprite, 0)


func _process(delta: float) -> void:
	# 暂停/选卡期间 toast 计时同步冻结（HUD 是 ALWAYS，_process 仍在走）——
	# 否则暂停前 1 秒出现的引导词/生态播报会在菜单背后悄悄淡没，恢复后已读不到
	if not get_tree().paused:
		if _toast_timer > 0.0:
			_toast_timer -= delta
			toast_label.modulate.a = clampf(_toast_timer / TOAST_FADE, 0.0, 1.0)
		if _toast_timer <= 0.0 and not _toast_backlog.is_empty():
			# Receipts retain FIFO priority over interrupted readings.  A
			# newer receipt must not wait through a long story replay.
			var next_index := 0
			for i in _toast_backlog.size():
				if _toast_backlog[i]["receipt"]:
					next_index = i
					break
			var next_toast: Dictionary = _toast_backlog.pop_at(next_index)
			_show_toast(str(next_toast["message"]), bool(next_toast["receipt"]), bool(next_toast.get("reading", false)))
		if _combat_toast_timer > 0.0:
			_combat_toast_timer -= delta
			_combat_toast.modulate.a = clampf(_combat_toast_timer / COMBAT_TOAST_FADE, 0.0, 1.0)
		# 暂停/选卡期间真实冷却随玩家节点冻结（PAUSABLE），显示侧同步冻结——
		# 否则暂停数秒后技能槽显示"就绪"而实际 CD 未到，恢复后手感错乱
		_cd_elapsed += delta
		_refresh_skill_bar()
	if not get_tree().paused and _guard_break_remaining > 0.0:
		_guard_break_remaining = maxf(0.0, _guard_break_remaining - delta)
		_refresh_guard_caption()
	_process_dialogue(delta)
	_refresh_six_action_feedback()
	_update_smooth_bars(delta)
	# 帧率显示（4Hz）：FPS + 每帧绘制调用数（定位 GPU/CPU 侧用——真机卡顿
	# 时 DC 高而 FPS 低指向 GPU，DC 低而 FPS 低指向 CPU）
	_fps_accum += delta
	if _fps_accum >= 0.25:
		_fps_accum = 0.0
		var want_visible := bool(GameState.settings.get("show_fps", false))
		if _fps_label.visible != want_visible:
			_fps_label.visible = want_visible
		if want_visible:
			_fps_label.text = "%d FPS · DC %d" % [Engine.get_frames_per_second(),
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)]


## 底部居中帧率小字（默认隐藏；joystick 在左下、技能钮在右下，中间空）
func _setup_fps_label() -> void:
	_fps_label = Label.new()
	_fps_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_fps_label.offset_left = -46.0
	_fps_label.offset_right = 46.0
	_fps_label.offset_top = -34.0
	_fps_label.offset_bottom = -12.0
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fps_label.add_theme_font_size_override("font_size", 16)
	_fps_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7, 0.85))
	_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fps_label.visible = false
	add_child(_fps_label)


## 三条平滑逼近 + 血条白色残影的慢速追随。
## 收敛阈值 0.1%：lerp 尾部每帧都在微量变值，会让 ProgressBar 永久每帧
## 重绘不止；收敛后吸附到目标值即停（真机性能优化 2026-09-19）
func _update_smooth_bars(delta: float) -> void:
	var t := 1.0 - exp(-BAR_SMOOTH * delta)
	_snap_lerp(hp_bar, _hp_target, t)
	_snap_lerp(mp_bar, _mp_target, t)
	_snap_lerp(xp_bar, _xp_target, t)
	if _hp_ghost > _hp_target:
		_hp_ghost_hold = maxf(0.0, _hp_ghost_hold - delta)
		if _hp_ghost_hold <= 0.0:
			_hp_ghost = maxf(_hp_target, _hp_ghost - _hp_max_cache * GHOST_DRAIN_FRAC * delta)
	if _hp_ghost_bar != null:
		if not is_equal_approx(_hp_ghost_bar.max_value, _hp_max_cache):
			_hp_ghost_bar.max_value = _hp_max_cache
		if not is_equal_approx(_hp_ghost_bar.value, _hp_ghost):
			_hp_ghost_bar.value = _hp_ghost


## 平滑逼近一个 ProgressBar，近目标吸附、值未变不赋（赋值触发重绘）
func _snap_lerp(bar: ProgressBar, target: float, t: float) -> void:
	var v := lerpf(bar.value, target, t)
	if absf(v - target) <= maxf(1.0, bar.max_value) * 0.001:
		v = target
	if not is_equal_approx(v, bar.value):
		bar.value = v


## 键盘开关生态面板（Tab）/ 图鉴（C）/ 商店（B）/ 背包（O）/ 暂停（ESC）；触屏走按钮
func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed("toggle_ecology"):
		_toggle_ecology()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_codex"):
		_toggle_codex()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_shop"):
		_toggle_shop()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_inventory"):
		_toggle_inventory()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("pause"):
		_close_top_layer_or_toggle_pause()
		get_viewport().set_input_as_handled()


## ESC 先关最上层弹层（设置→图鉴→物品栏→商店），全关后才切暂停——
## 否则世界解除暂停恢复战斗，设置层却还悬浮在画面上挡操作
func _close_top_layer_or_toggle_pause() -> void:
	if _more_panel != null and _more_panel.visible:
		_more_panel.hide()
		return
	if _dialogue_panel.visible and not _dialogue_reading_page.is_empty():
		_return_dialogue_reading()
		return
	if _dialogue_panel.visible and not _dialogue_selected_option.is_empty():
		_dialogue_selected_option = {}
		_show_dialogue_options()
		return
	if not _pending_abandon_id.is_empty():
		_pending_abandon_id = ""
		_refresh_task_list()
		return
	if not _modal_stack.is_empty():
		var layer: Control = _modal_stack.back()["layer"]
		if layer == _inv_layer and bool(_inv_layer.call("cancel_confirmation")):
			return
		if layer == _dialogue_panel:
			_on_dialogue_action("decline")
		else:
			_pop_modal(layer)
		return
	_toggle_pause()


func _on_skills_changed(dash_cd: float, heavy_cd: float, bolt_cd: float, heal_cd: float,
		empower_cd: float, mp: float, _max_mp: float) -> void:
	var incoming := [dash_cd, heavy_cd, bolt_cd, heal_cd, empower_cd]
	for i in incoming.size():
		var previous := maxf(0.0, _cd_values[i] - _cd_elapsed)
		if incoming[i] > previous + 0.05:
			_cd_durations[i] = incoming[i]
	_cd_values = incoming
	_cd_elapsed = 0.0
	_mp_now = mp
	_refresh_skill_bar()


func _refresh_skill_bar() -> void:
	for i in skill_cds.size():
		var slot: Dictionary = skill_cds[i]
		var left: float = maxf(0.0, _cd_values[i] - _cd_elapsed)
		var label: Label = slot["label"]
		# quit/换场景的销毁中途子节点可能已释放
		if label == null or not is_instance_valid(label):
			continue
		if left > 0.05:
			# 文本差分：%.1f 粒度下约 0.1s 才变一次，避免每帧字符串格式化；
			# modulate 同理脏检查——无条件赋值会让 10 个 UI 控件每帧强制重绘
			var text := "%.1f" % left
			if label.text != text:
				label.text = text
			if not slot.get("cd_on", false):
				slot["cd_on"] = true
				label.modulate = Color(1, 0.6, 0.5)
		else:
			if label.text != "就绪":
				label.text = "就绪"
			if slot.get("cd_on", true):
				slot["cd_on"] = false
				label.modulate = Color(0.7, 0.95, 0.7)
		# 蓝不足/满血治疗置灰整格：技能按了没反应时玩家需要知道原因
		var blocked := _mp_now < float(slot["mp"])
		if not blocked and slot.get("needs_hp", false) and _hp_full:
			blocked = true
		# 触控按钮已图形化：冷却 = 半透明遮罩 + 中央秒数；受阻 = 图标置灰 +
		# 遮罩位显示原因（"蓝不足"/"生命满"）。文字脏检查沿用（避免每帧重绘）
		var button: Button = slot["button"]
		if button != null and is_instance_valid(button):
			var overlay: Control = slot.get("overlay")
			var cd_label: Label = slot.get("cd_label")
			var icon: TextureRect = slot.get("icon")
			var hint := ""
			var text := ""
			if left > 0.05:
				text = "%.1f" % left
			elif blocked:
				hint = "生命已满" if slot.get("needs_hp", false) else "蓝不足"
			if cd_label != null:
				var want_text: String = text if left > 0.05 else hint
				if cd_label.text != want_text:
					cd_label.text = want_text
				# 字号覆盖只在 26↔16 档位切换时调：每次调用都会重建主题覆盖
				# 并排队重绘，每帧×5 槽是纯浪费（真机性能优化 2026-09-19）
				var size_want := 26 if left > 0.05 else 16
				if cd_label.get_theme_font_size("font_size") != size_want:
					cd_label.add_theme_font_size_override("font_size", size_want)
				cd_label.visible = want_text != ""
			if overlay != null:
				overlay.visible = left > 0.05 or hint != ""
				var duration := maxf(float(_cd_durations[i]), left)
				overlay.set("fraction", clampf(left / duration, 0.0, 1.0) if left > 0.05 else 1.0)
			if icon != null and blocked != slot.get("blocked", false):
				icon.modulate = Color(0.45, 0.45, 0.5) if blocked else Color.WHITE
			button.disabled = left > 0.05 or blocked
		if blocked != slot.get("blocked", false):
			slot["blocked"] = blocked
			var panel: Control = slot["panel"]
			if panel != null and is_instance_valid(panel):
				panel.modulate = Color(0.5, 0.5, 0.55) if blocked else Color.WHITE


# --- 暂停 / 主菜单 ---

func _toggle_pause() -> void:
	if not _modal_stack.is_empty():
		_close_top_layer_or_toggle_pause()
		return
	_push_modal(pause_layer)
	_refresh_menu_badge()


func _open_pause_settings() -> void:
	if pause_layer.visible:
		_push_modal(pause_settings_layer)


func _close_pause_settings() -> void:
	_pop_modal(pause_settings_layer)
	_sync_modal_focus(%PauseSettingsBtn)


func _sync_modal_focus(preferred: Control = null) -> void:
	var active: Control = null
	var fallback: Control = null
	if passive_layer.visible:
		active = passive_layer
		fallback = passive_cards[0]
	elif _stat_layer != null and _stat_layer.visible:
		active = _stat_layer
		fallback = _stat_layer.find_child("ChoiceClose", true, false)
	elif _task_layer != null and _task_layer.visible:
		active = _task_layer
		fallback = _task_layer.find_child("ChoiceClose", true, false)
	elif pause_settings_layer.visible:
		active = pause_settings_layer
		fallback = %PauseSettingsClose
	elif _inv_layer != null and _inv_layer.visible:
		active = _inv_layer
		fallback = _inv_layer.find_child("InventoryClose", true, false) as Control
	elif codex_layer.visible:
		active = codex_layer
		fallback = %CodexClose
	elif pause_layer.visible:
		active = pause_layer
		fallback = %ResumeBtn
	if not _modal_stack.is_empty():
		active = _modal_stack.back()["layer"]
		fallback = active.find_child("ChoiceClose", true, false)
		if active == _dialogue_panel:
			fallback = _dialogue_no
		elif active == pause_layer:
			fallback = %ResumeBtn
		elif active == pause_settings_layer:
			fallback = %PauseSettingsClose
		elif active == codex_layer:
			fallback = %CodexClose
		elif active == _inv_layer:
			fallback = _inv_layer.find_child("InventoryClose", true, false)
			if bool(_inv_layer.call("confirmation_active")):
				active = _inv_layer.find_child("BagConfirmation", true, false)
				fallback = active.find_child("BagConfirmCancel", true, false)
		elif active == shop_panel:
			fallback = %BtnShopClose
	for node: Node in get_node("Root").find_children("*", "Control", true, false):
		var control := node as Control
		if not control.has_meta("hud_focus_mode"):
			control.set_meta("hud_focus_mode", control.focus_mode)
		var eligible := active == null or control == active or active.is_ancestor_of(control)
		control.focus_mode = int(control.get_meta("hud_focus_mode")) if eligible else Control.FOCUS_NONE
	if active == null:
		return
	_bind_reading_buttons(active)
	_release_gameplay_touches()
	if preferred != null and preferred.is_visible_in_tree() \
			and active.is_ancestor_of(preferred) and preferred.focus_mode != Control.FOCUS_NONE:
		preferred.grab_focus()
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null or not active.is_ancestor_of(focused):
		if fallback != null:
			fallback.grab_focus()


## 关闭动作必须幂等：同帧重复点击不能把刚收起的面板重新打开。
func _resume_game() -> void:
	_pop_modal(pause_layer)


func _close_codex() -> void:
	_pop_modal(codex_layer)


func _close_inventory() -> void:
	if _inv_layer != null and _inv_layer.call("cancel_confirmation"):
		return
	_pop_modal(_inv_layer)


func _save_progress() -> void:
	var saved := GameState.save_now()
	_toast("已保存" if saved else ("存档已禁用" if not GameState.save_enabled else "保存失败，请重试"))


func _back_to_menu() -> void:
	get_tree().paused = false
	GameState.save_now()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


# --- 死亡信息 ---

func _on_player_died() -> void:
	_guard_dead = true
	if is_instance_valid(guard_button):
		guard_button.disabled = true
	_refresh_guard_caption()
	var player := get_tree().get_first_node_in_group("player") as Player
	var killer: String = player.last_killed_by if player != null and player.last_killed_by != "" else "荒野"
	# 掉金详情由玩家侧 toast 单独播报（0 金时不误导），这里只报死因与战绩
	death_label.text = "被 %s 终结\n本局击杀 %d\n正在重生…" % [killer, GameState.session_kills]
	death_label.modulate.a = 1.0
	# 快速二次死亡时旧 tween（总时长 2.7s）可能仍在跑，先杀避免淡入淡出互抢 alpha
	if _death_tween != null and _death_tween.is_valid():
		_death_tween.kill()
	_death_tween = death_label.create_tween()
	_death_tween.tween_interval(2.2)
	_death_tween.tween_property(death_label, "modulate:a", 0.0, 0.5)


# --- 图鉴与成就 ---

func _toggle_codex() -> void:
	if codex_layer.visible:
		_pop_modal(codex_layer)
	else:
		_refresh_codex()
		_push_modal(codex_layer)


func _refresh_codex() -> void:
	codex_content.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var lines: Array[String] = []
	var investigation_notes := CampaignDynamic.completed_investigation_notes(GameState.campaign_quest)
	# 物种清单取自运行中的模拟（= data/species/*.tres 真源）：
	# 新增种族后图鉴自动收录，与成就判定同口径，不再手抄清单漂移
	var species_names: Array = []
	if WorldSim.sim != null:
		for species: SpeciesData in WorldSim.sim.species_list:
			species_names.append(species.species_name)
	for i in species_names.size():
		var kills: int = int(GameState.codex.get(species_names[i], 0))
		if kills > 0 or investigation_notes.has(species_names[i]):
			var species: SpeciesData = WorldSim.sim.species_list[i]
			var status := WorldEventDetector.species_status_text(species_names[i],
					WorldSim.sim.alive_count_of_species(species_names[i]), WorldSim.sim.player_extinct,
					species.is_boss, WorldSim.sim.reintroduction_enabled)
			var heading := "✓ %s  累计猎杀 %d" % [species_names[i],kills] if kills>0 else "%s  调查记录（未曾猎杀）" % species_names[i]
			lines.append("%s\n    当前状态（第%d刻）：%s" % [heading,WorldSim.sim.tick_count,status])
			for note: String in investigation_notes.get(species_names[i],[]): lines.append(note)
		else:
			# 未猎杀隐藏名字（收集悬念），但给序号让玩家能感知收集进度
			lines.append("？ #%02d 未曾猎杀" % [i + 1])
	if GameState.stats.equips.is_empty():
		lines.append("— 未装备（猎杀精英/Boss 有几率掉落）")
	else:
		for slot in GameState.EQUIP_SLOTS:
			var item: Dictionary = GameState.stats.equips.get(slot, {})
			if item.is_empty():
				lines.append("— %s：空" % GameState.SLOT_NAMES[slot])
			else:
				lines.append("— %s：%s" % [GameState.SLOT_NAMES[slot], GameState.equip_description(item)])
	# 寿命：剩余不多时给出衰老警示（升级延长/倒下缩短）
	var left_days: float = GameState.stats.lifespan_remaining()
	var life_line := "— 寿命：剩 %d / %d 天" % [int(ceil(maxf(left_days, 0.0))), int(GameState.stats.lifespan_days)]
	if GameState.stats.aging_decay() < 1.0:
		life_line += "（风烛残年：上限 ×%.0f%%）" % (GameState.stats.aging_decay() * 100.0)
	lines.append(life_line)
	lines.append(_owned_passive_text())
	codex_content.text = "\n".join(lines)
	var ach_lines: Array[String] = []
	for id in AchievementManager.ACHIEVEMENTS:
		var info: Dictionary = AchievementManager.ACHIEVEMENTS[id]
		var mark := "★" if GameState.achievements.has(id) else "☆"
		ach_lines.append("%s %s — %s" % [mark, info["title"], info["desc"]])
	ach_content.text = "\n".join(ach_lines)


# --- 三选一被动（升级赐福） ---

func _on_leveled_up(_new_level: int, _levels_gained: int) -> void:
	# Combat never interrupts itself with a reading/choice modal.
	_refresh_menu_badge()


func _open_passive_pick() -> void:
	if GameState.stats.pending_passive_picks <= 0:
		_pop_modal(passive_layer)
		return
	GameState.stats.ensure_passive_choices()
	# 同一层原地刷新也代表全新选择；先取消旧触点，再替换卡片身份。
	_release_gameplay_touches()
	if _gesture_gate != null:
		_gesture_gate.require_release()
	var chosen: Array[String] = GameState.stats.passive_choices
	for i in 3:
		var btn: Button = passive_cards[i]
		if i < chosen.size():
			var entry: Dictionary = {}
			for candidate: Dictionary in CharacterStats.PASSIVE_POOL:
				if candidate["id"] == chosen[i]:
					entry = candidate
			var lv: int = GameState.stats.passive_level(entry["id"])
			btn.icon = PASSIVE_ICONS.get(entry["id"], PASSIVE_ICON_DEFAULT)
			btn.expand_icon = true
			var rank_text := "%d → %d 级" % [lv, lv + 1]
			if entry["id"] in CharacterStats.WEAPON_PASSIVES:
				rank_text = "%d → %d 阶（上限1）" % [lv, lv + 1]
			btn.text = "%s  %s\n%s" % [entry["name"], rank_text,
					_benefit_text(GameState.stats.preview_passive(entry["id"]))]
			btn.set_meta("passive_id", entry["id"])
			btn.set_meta("passive_offer_id", GameState.stats.passive_offer_id)
			btn.visible = true
		else:
			btn.visible = false
	_passive_owned.text = _owned_passive_text()
	_push_modal(passive_layer)


func _begin_passive_pick(index: int) -> void:
	var btn: Button = passive_cards[index]
	_passive_press_tokens[index] = {
		"id": str(btn.get_meta("passive_id", "")),
		"offer": int(btn.get_meta("passive_offer_id", -1)),
	}


func _cancel_passive_presses() -> void:
	_passive_press_tokens.clear()


func _submit_passive_pick(index: int) -> void:
	# 真实按钮的提交只能使用按下时看见的身份，不按释放时的位置重新取卡。
	if not _passive_press_tokens.has(index):
		return
	var token: Dictionary = _passive_press_tokens[index]
	_passive_press_tokens.erase(index)
	_pick_passive(index, token)


func _pick_passive(index: int, token: Dictionary = {}) -> void:
	if _passive_pick_locked or not passive_layer.visible or index < 0 or index >= passive_cards.size():
		return
	var btn: Button = passive_cards[index]
	var id := str(token.get("id", btn.get_meta("passive_id", "")))
	var offer_id := int(token.get("offer", btn.get_meta("passive_offer_id", -1)))
	_passive_pick_locked = true
	if GameState.stats.claim_passive(id, offer_id):
		SfxManager.play("passive")
		_open_passive_pick()
	await get_tree().process_frame
	_passive_pick_locked = false


# --- 氛围 ---

func _on_threat_warning(_threat: float) -> void:
	_toast("⚠ 高危区域：敌人更强，奖励更丰厚")
	threat_rect.color.a = 0.0
	var tween := threat_rect.create_tween()
	tween.tween_property(threat_rect, "color:a", 0.18, 0.25)
	tween.tween_property(threat_rect, "color:a", 0.0, 0.5)


func _on_quest_updated(_text: String) -> void:
	quest_label.visible = true
	for quest: Dictionary in _task_snapshot:
		if str(quest.get("id", "")) != _tracked_quest_id:
			continue
		var objective := QuestPresentation.next_action(quest)
		var progress := str(quest.get("step_progress", "%d/%d" % [int(quest.get("progress", 0)), int(quest.get("need", 1))]))
		_set_quest_hud("%s  %s\n%s" % [quest.get("ui_title", quest.get("title", "当前委托")), progress, objective], true)
		return
	if _task_snapshot.is_empty():
		var campaign_summary := CampaignQuest.completed_summary(GameState.campaign_quest, true)
		if not campaign_summary.is_empty():
			_set_quest_hud(campaign_summary, true)
			return
		if GameState.outpost_quest.get("stage", "") == "completed" and GameState.outpost_quest.get("last_summary", false):
			# 保留明确的前哨交接，不将其误当作空面板。
			var handoff := "前哨已恢复 · 与留守巡守交流后续线索" if not GameState.outpost_quest.get("evidence", {}).get("next_clue_received", false) else "区域线索已记录 · 可以自由探索"
			_set_quest_hud("失联的前哨  3/3\n" + handoff, true)
			return
	_set_quest_hud("冒险日志", false)


func _set_quest_hud(label: String, wide: bool) -> void:
	_quest_hud_wide = wide
	quest_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if wide else HORIZONTAL_ALIGNMENT_CENTER
	quest_label.text = label
	_layout_quest_hud()


func _layout_quest_hud() -> void:
	var root := get_node("Root") as Control
	if not is_instance_valid(_tracked_plate):
		return
	_tracked_plate.position = Vector2(320, 14)
	_tracked_plate.size = Vector2(clampf(root.size.x - 650, 230, 500), 86) if _quest_hud_wide else Vector2(132, 48)
	quest_label.position = _tracked_plate.position + Vector2(16, 10 if _quest_hud_wide else 0)
	quest_label.custom_minimum_size = Vector2.ZERO
	quest_label.size = _tracked_plate.size - Vector2(32, 20 if _quest_hud_wide else 0)
	if _boss_layer != null and _boss_layer.visible:
		_layout_boss_hud()


func _on_quest_completed(receipt: String) -> void:
	# 完成信号必须抵达真实 HUD；任务列表刷新不能吞掉自动结算收据。
	_toast_receipt(receipt)


func _on_quest_label_input(event: InputEvent) -> void:
	var clicked: bool = event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT
	var touched: bool = event is InputEventScreenTouch and event.pressed
	if clicked or touched:
		quest_label.accept_event()
		_open_task_list()


func _on_day_phase(night: bool) -> void:
	# 昼夜视觉（压暗/提灯）由 VisionLighting 按连续曲线驱动，这里只做播报
	# （限前 2 个游戏日，见 DAY_TOAST_MAX 注释）
	if _day_toast_count < DAY_TOAST_MAX:
		_day_toast_count += 1
		if night:
			_toast("夜幕降临——怪物的感官变得敏锐…")
		else:
			_toast("黎明到来")


# --- 游商营地 ---

func _toggle_shop() -> void:
	if shop_panel.visible:
		_pop_modal(shop_panel)
	else:
		_refresh_shop()
		_push_modal(shop_panel)


func _refresh_shop() -> void:
	shop_gold_label.text = "金币 %d" % GameState.gold
	_refresh_shop_btn(shop_upgrade_btns[0], "weapon", "武器磨刀", "物理攻击", ICON_KATANA)
	_refresh_shop_btn(shop_upgrade_btns[1], "staff", "法杖赋能", "魔法攻击", ICON_FORK)
	_refresh_shop_btn(shop_upgrade_btns[2], "vigor", "体质淬炼", "生命上限", ICON_HEART)
	_refresh_supply()
	_refresh_sellout()


func _refresh_shop_btn(btn: Button, kind: String, display: String, effect: String,
		icon: Texture2D) -> void:
	if btn.icon != icon:
		btn.icon = icon
		btn.expand_icon = true
	var level: int = GameState.upgrade_level(kind)
	# 每级幅度读 CharacterStats 真源（UPGRADE_BONUS=0.15），不再手抄 15 魔法数
	var pct := CharacterStats.UPGRADE_BONUS * 100.0
	if level >= GameState.UPGRADE_MAX_LEVEL:
		btn.text = "%s 已满级（%s +%.0f%%）" % [display, effect, level * pct]
		btn.disabled = true
		return
	btn.disabled = GameState.gold < GameState.upgrade_cost(kind)
	btn.text = "%s Lv.%d → +%.0f%% ｜ %d 金币" % [display, level, (level + 1) * pct, GameState.upgrade_cost(kind)]


func _try_buy(kind: String) -> void:
	if GameState.buy_upgrade(kind):
		SfxManager.play("levelup")
		_toast_combat("%s 强化成功！" % GameState.UPGRADE_NAMES[kind])
	elif GameState.upgrade_level(kind) >= GameState.UPGRADE_MAX_LEVEL:
		_toast_combat("%s 已满级" % GameState.UPGRADE_NAMES[kind])
	else:
		_toast_combat("金币不足（需要 %d）" % GameState.upgrade_cost(kind))
	_refresh_shop()


# --- 物品系统（玩法 v7 P0）：商店三分区 + 物品栏弹层 + 战斗快捷槽 ---

## 商店页签化：强化页收编既有三按钮（reparent 不改 owner，%引用不受影响——
## 与 _setup_stats_row 的 StatsLabel 同款手法）；补给/收购两页的商品按钮
## 从 EconomyMath 价格表数据驱动生成，增删物品零 UI 改动
func _setup_shop_tabs() -> void:
	var vb: VBoxContainer = shop_panel.get_node("Margin/VB")
	var tabs := TabContainer.new()
	tabs.name = "ShopTabs"
	tabs.custom_minimum_size = Vector2(0, 336)
	tabs.add_theme_font_size_override("font_size", 18)
	# 页签木色化（配合木桌面板底）：选中亮木金边、未选暗木；内容区透明浮于木桌
	var tab_un := StyleBoxFlat.new()
	tab_un.bg_color = Color(0.24, 0.17, 0.12, 0.95)
	tab_un.border_color = Color(0.5, 0.37, 0.24, 0.9)
	tab_un.set_border_width_all(1)
	tab_un.set_corner_radius_all(4)
	tab_un.set_content_margin_all(10)
	var tab_sel := tab_un.duplicate()
	tab_sel.bg_color = Color(0.38, 0.27, 0.15, 0.98)
	tab_sel.border_color = Color(1.0, 0.82, 0.45, 0.9)
	tabs.add_theme_stylebox_override("tab_unselected", tab_un)
	tabs.add_theme_stylebox_override("tab_selected", tab_sel)
	tabs.add_theme_color_override("font_selected_color", Color(1, 0.95, 0.8))
	tabs.add_theme_color_override("font_unselected_color", Color(0.82, 0.76, 0.66))
	var tabs_panel := StyleBoxFlat.new()
	tabs_panel.bg_color = Color(0, 0, 0, 0)
	tabs.add_theme_stylebox_override("panel", tabs_panel)

	var tab_up := VBoxContainer.new()
	tab_up.name = "强化"
	tabs.add_child(tab_up)
	for btn: Button in shop_upgrade_btns:
		btn.reparent(tab_up)

	var tab_supply := VBoxContainer.new()
	tab_supply.name = "补给"
	tabs.add_child(tab_supply)
	for id: String in EconomyMath.ITEM_BUY:
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 52)
		b.icon = ItemCatalog.icon_of(id)
		b.expand_icon = true
		b.pressed.connect(_buy_item.bind(id))
		tab_supply.add_child(b)
		_supply_btns[id] = b

	var tab_sell := VBoxContainer.new()
	tab_sell.name = "收购"
	tabs.add_child(tab_sell)
	for id: String in EconomyMath.ITEM_SELL:
		# 钥匙不进收购页（凭证非商品）：金钥匙仅收集委托可得，误卖整叠会锁死
		# 城塞宝箱闭环（ITEM_SELL 表保留钥匙 id 以过 knows_item 存档消毒认证）
		if ItemCatalog.kind_of(id) == "key":
			continue
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 52)
		b.icon = ItemCatalog.icon_of(id)
		b.expand_icon = true
		b.pressed.connect(_sell_item.bind(id))
		tab_sell.add_child(b)
		_sell_btns[id] = b

	vb.add_child(tabs)
	vb.move_child(tabs, 2)  # GoldLabel 之后、关闭按钮之前


func _refresh_supply() -> void:
	for id: String in _supply_btns:
		var btn: Button = _supply_btns[id]
		var price := EconomyMath.item_price(id)
		btn.text = "%s %s ｜ %d 金币" % [ItemCatalog.name_of(id), ItemCatalog.desc_of(id), price]
		btn.disabled = GameState.gold < price or GameState.count_item(id) >= GameState.ITEM_MAX


func _refresh_sellout() -> void:
	for id: String in _sell_btns:
		var btn: Button = _sell_btns[id]
		var n := GameState.count_item(id)
		btn.text = "%s ×%d ｜ 售 %d 金/个" % [ItemCatalog.name_of(id), n,
			EconomyMath.item_sell_price(id)]
		btn.disabled = n <= 0


func _buy_item(id: String) -> void:
	if GameState.buy_item(id):
		SfxManager.play("levelup")
		_toast_combat("购入 %s" % ItemCatalog.name_of(id))
	else:
		SfxManager.play("menu")
		_toast_combat("金币不足或背包已满")
	_refresh_shop()


func _sell_item(id: String) -> void:
	var n := GameState.sell_material(id)
	if n > 0:
		SfxManager.play("levelup")
		_toast_combat("售出 %s ×%d（+%d 金）" % [ItemCatalog.name_of(id), n,
			n * EconomyMath.item_sell_price(id)])
	_refresh_shop()


## 拾取播报：主 toast 通道（与装备掉落同位——战斗播报位留给击杀行，
## 0.4s 短窗合并让连杀+连拾自然拼行）
func _on_item_gained(item_id: String, count: int, total: int) -> void:
	_on_item_reward_received(item_id, count, 0, total)


func _on_item_reward_received(item_id: String, stored_count: int, pending_count: int, total: int) -> void:
	var show_hint := pending_count > 0 and not _pending_items_hint_shown
	var message := _item_reward_message(item_id, stored_count, pending_count, total, show_hint)
	if show_hint:
		_pending_items_hint_shown = true
	if not message.is_empty():
		if pending_count > 0:
			_toast_receipt(message, {"item_id":item_id, "stored_count":stored_count,
				"pending_count":pending_count, "total":total, "show_hint":show_hint})
		else:
			_toast(message)


func _item_reward_message(item_id: String, stored_count: int, pending_count: int, total: int, show_hint: bool) -> String:
	var item_name := ItemCatalog.name_of(item_id)
	var message := "已入背包：%s ×%d（共%d）" % [item_name, stored_count, total] if stored_count > 0 else ""
	if pending_count > 0:
		message += ("；待领取 ×%d" % pending_count) if stored_count > 0 else ("已存待领取：%s ×%d" % [item_name, pending_count])
		if show_hint:
			message += "\n菜单→背包→待领取"
	return message


## 物品栏弹层（阅读型，照图鉴口径：打开暂停世界 + 清触屏队列；
## 全代码构建避免 .tscn 手术，结构同 CodexLayer：Dim → Panel → VB → Scroll → Grid）
func _setup_inventory_layer() -> void:
	_inv_layer = preload("res://scripts/ui/equipment_bag.gd").new()
	_inv_layer.name = "InventoryLayer"
	_inv_layer.visible = false
	_inv_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_inv_layer.set("input_allowed", _can_use_reading_control)
	get_node("Root").add_child(_inv_layer)
	_inv_layer.connect("close_requested", _close_inventory)
	_inv_layer.connect("controls_rebuilt", _inventory_controls_rebuilt)
	_inv_layer.connect("input_barrier_requested", _inventory_input_barrier)
	_inv_layer.connect("feedback", _toast_combat)


func _toggle_inventory() -> void:
	if _inv_layer.visible:
		if _inv_layer.call("cancel_confirmation"):
			return
		_pop_modal(_inv_layer)
	else:
		_refresh_inventory()
		_push_modal(_inv_layer)


func _refresh_inventory() -> void:
	if _inv_layer != null:
		_inv_layer.call("refresh")


func _inventory_controls_rebuilt() -> void:
	if _inv_layer != null and _inv_layer.visible:
		_sync_modal_focus()


func _inventory_input_barrier() -> void:
	_release_gameplay_touches()
	if _gesture_gate != null:
		_gesture_gate.require_release()


## 恢复键只使用明确选定的治疗技能或消耗品。
## 显示精力成本/持有数及不可用原因，绝不自动替换资源。
func _setup_quick_slot() -> void:
	_quick_btn = %QuickSlotBtn
	HotwTheme.style_ts_round_button(_quick_btn)
	_quick_icon = HotwTheme.add_icon(_quick_btn, ICON_HEART, 18.0)
	_quick_badge = HotwTheme.add_badge(_quick_btn, "")
	_quick_btn.pressed.connect(_on_quick_slot)
	_refresh_quick_slot()


func _refresh_quick_slot() -> void:
	if _quick_btn == null:
		return
	var preset := str(GameState.settings.get("mobile_recovery", "heal"))
	_quick_id = preset.trim_prefix("item:") if preset.begins_with("item:") else "heal"
	_quick_btn.disabled = false
	_quick_icon.texture = ICON_HEAL if _quick_id == "heal" else ItemCatalog.icon_of(_quick_id)
	var caption := _quick_btn.get_node_or_null("Caption") as Label
	if caption != null:
		caption.text = "治疗" if _quick_id == "heal" else ItemCatalog.name_of(_quick_id)
	var reason := _recovery_unavailable_reason()
	_quick_badge.text = str(int(CharacterStats.HEAL_COST)) + "MP" if _quick_id == "heal" else "×%d" % GameState.count_item(_quick_id)
	_quick_btn.tooltip_text = ("预设：治疗技能" if _quick_id == "heal" else "预设：" + ItemCatalog.name_of(_quick_id)) + (" · " + reason if not reason.is_empty() else "")
	_quick_icon.modulate = Color.WHITE if reason.is_empty() else Color(0.5, 0.5, 0.55)
	if _recovery_status != null:
		_recovery_status.text = reason


func _on_quick_slot() -> void:
	if not _can_use_mobile_controls():
		return
	_refresh_quick_slot()
	var reason := _recovery_unavailable_reason()
	if not reason.is_empty():
		_toast_combat(reason + " · 可在更多中更换预设")
		return
	if _quick_id == "heal":
		TouchInput.queue_heal()
	else:
		EventBus.item_use_requested.emit(_quick_id)


func _on_hp_changed(current: float, maximum: float) -> void:
	_hp_known = true
	if _hp_value != null:
		_hp_value.text = "%d / %d" % [ceili(current), ceili(maximum)]
	hp_bar.max_value = maximum
	_hp_max_cache = maximum
	_hp_full = current >= maximum - 0.5
	# 心形图标按血量换帧（TS 合成条带：0=空心 … 4=满心）
	if _heart_icon != null and maximum > 0.0:
		_heart_icon.texture = _heart_frame(int(round(
			clampf(current / maximum, 0.0, 1.0) * 4.0)))
	# 平滑条：事件只写目标，_process 逼近；掉血时白色残影先按住片刻
	if current < _hp_target:
		_hp_ghost_hold = GHOST_HOLD
	if current > _hp_ghost:
		_hp_ghost = current  # 回血：残影立即抬升
	_hp_target = current
	_refresh_quick_slot()


func _on_mp_changed(current: float, maximum: float) -> void:
	_mp_known = true
	_mp_max_cache = maximum
	_mp_now = current
	if _mp_value != null:
		_mp_value.text = "%d / %d" % [ceili(current), ceili(maximum)]
	mp_bar.max_value = maximum
	_mp_target = current
	_refresh_quick_slot()


func _on_progress_changed(level: int, xp: int, xp_needed: int, pending_points: int) -> void:
	xp_bar.max_value = xp_needed
	_xp_target = xp
	_refresh_stats_label(level, pending_points)
	if _inv_layer != null and _inv_layer.visible:
		_refresh_inventory()
	if _stat_layer != null and _stat_layer.visible:
		_refresh_stat_preview()
	_refresh_stats_overview()


func _on_gold_changed(_amount: int) -> void:
	_refresh_stats_label(GameState.stats.level, GameState.stats.pending_points)
	_refresh_stats_overview()
	if shop_panel.visible:
		_refresh_shop()


func _refresh_stats_label(level: int, pending_points: int) -> void:
	# 有待分配属性点时亮出分配按钮，分完收起
	stat_buttons.visible = false
	_refresh_menu_badge()
	stats_label.text = "Lv.%d  金币 %d" % [level, GameState.gold]
	if _region_name != "":
		stats_label.text += "\n%s" % _region_name
	if pending_points > 0:
		stats_label.text += " · 属性点 +%d" % pending_points


func _on_region_entered(_region_id: String, display_name: String) -> void:
	_region_name = display_name
	_refresh_stats_label(GameState.stats.level, GameState.stats.pending_points)
	_toast("进入 %s" % display_name)


## 生态监测面板：每秒刷新种群构成，并对比上一 tick 标注趋势——
## ↑/↓ 总数涨跌，＋ 该地形新出现的物种（扩张/迁入），✕ 上次有而这次没了（灭绝/迁出）。
## v4 大世界按地形聚合展示（100 个斑块逐行不可读；同地形共享承载与手感带，
## "地形"才是玩家认知的生态单元），行序 = 威胁梯度（平原→熔岩）
func _on_sim_tick(summary: Dictionary) -> void:
	if not ecology_panel.visible:
		# 面板关闭时跳过整段字符串拼接；趋势基线保持在上次可见的时刻，
		# 重新打开后显示的恰是"这段时间里发生的变化"
		return
	var terrain_order: Array[String] = ["plains", "forest", "swamp", "snow", "hill", "lava"]
	var terrain_names := {
		"plains": "平原", "forest": "林地", "swamp": "沼泽",
		"snow": "雪原", "hill": "丘陵", "lava": "熔岩",
	}
	var agg := {}
	for region: Dictionary in summary["regions"]:
		var terrain: String = region["terrain"]
		var bucket: Dictionary = agg.get(terrain, {})
		if bucket.is_empty():
			bucket = {"name": region["name"], "alive": 0, "capacity": 0, "species": {}}
			agg[terrain] = bucket
		bucket["alive"] += region["alive"]
		bucket["capacity"] += region["capacity"]
		var species_counts: Dictionary = region["species"]
		for species_name: String in species_counts:
			bucket["species"][species_name] = int(bucket["species"].get(species_name, 0)) \
					+ int(species_counts[species_name])
	var lines: Array[String] = []
	for terrain: String in terrain_order:
		var bucket: Dictionary = agg.get(terrain, {})
		if bucket.is_empty():
			continue
		var alive: int = bucket["alive"]
		var last_total: int = _last_totals.get(terrain, alive)
		var trend := "—"
		if alive > last_total:
			trend = "↑"
		elif alive < last_total:
			trend = "↓"
		_last_totals[terrain] = alive
		var species_counts: Dictionary = bucket["species"]
		var last_set: Dictionary = _last_species.get(terrain, {})
		var parts: Array[String] = []
		for species_name: String in species_counts:
			var mark := "＋" if not last_set.has(species_name) else ""
			parts.append("%s%s×%d" % [mark, species_name, species_counts[species_name]])
		for species_name: String in last_set:
			if not species_counts.has(species_name):
				parts.append("✕%s" % species_name)
		_last_species[terrain] = species_counts.duplicate()
		# 明细截断：每地形最多 3 项 +「等N种」，行宽控在面板 320px 内容宽内
		#（Label 另有 autowrap 兜底极端长名），展开面板右缘距屏幕中心英雄尚有
		# 360px+ 净空，任何状态下都不再横压画面中部
		if parts.size() > 3:
			var hidden := parts.size() - 3
			parts = parts.slice(0, 3)
			parts.append("等%d种" % hidden)
		var detail := " ".join(parts) if not parts.is_empty() else "—"
		lines.append("%s %s%d/%d  %s" % [
			terrain_names.get(terrain, bucket["name"]), trend, alive, bucket["capacity"], detail])
	ecology_label.text = "\n".join(lines)


func _on_kill(xp_reward: int, gold_reward: int, monster_name: String, _species_name: String) -> void:
	# 击杀走战斗通道：连杀高频滚动时不再挤掉生态事件/引导词
	_toast_combat("击杀 %s   +%d 经验  +%d 金币" % [monster_name, xp_reward, gold_reward])


## 最新的主动阅读替换上一次，不叠三个多行段落。收据/危险可中断，随后保留最新一条。
func _queue_reading(message: String) -> void:
	for i in range(_toast_backlog.size()-1,-1,-1):
		if _toast_backlog[i].get("reading",false):
			_toast_backlog.remove_at(i)
	_toast_backlog.append({"message":message,"receipt":false,"reading":true})


func _read_toast(message: String) -> void:
	# An already queued receipt is authoritative even when a lower
	# priority notice is currently on screen.
	for pending in _toast_backlog:
		if pending["receipt"]:
			_queue_reading(message)
			return
	if _toast_timer > 0.0 and (_toast_is_receipt or _boss_priority_notice(toast_label.text)):
		_queue_reading(message)
		return
	# 用户主动选择新线索，旧的已可随时回去再读；不要落入自动播报拼接。
	for i in range(_toast_backlog.size()-1,-1,-1):
		if _toast_backlog[i].get("reading",false): _toast_backlog.remove_at(i)
	_show_toast(message,false,true)


func _toast(message: String) -> void:
	if _toast_is_reading and _toast_timer > 0.0:
		if _boss_priority_notice(message) or get_tree().paused:
			_queue_reading(toast_label.text)
			_show_toast(message,false)
		else:
			_queue_normal_toast(message)
		return
	_toast_is_reading = false
	if _toast_is_receipt and _toast_timer > 0.0:
		if not get_tree().paused:
			_queue_normal_toast(message)
			return
		# 菜单保存结果仍须立即可见；此前收据返回游戏后重新完整展示。
		_toast_backlog.push_front({"message":toast_label.text,"receipt":true})
		_toast_timer = 0.0
	_toast_is_receipt = false
	_set_receipt_backdrop(false)
	if _boss_layer != null and _boss_layer.visible:
		if _toast_timer <= 0.0 or toast_label.text.is_empty():
			_show_toast(message, false)
		elif _boss_priority_notice(message):
			if toast_label.text != message:
				_queue_normal_toast(toast_label.text)
			_show_toast(message, false)
		else:
			_queue_normal_toast(message)
		return
	# 短窗合并：上一条刚显示不到 0.4s 时拼行，否则整条替换——
	# 保证同帧连发的多条播报（进区提示+引导+警告）都看得见；
	# 拼行封顶 TOAST_MAX_LINES，持续事件流不再无限增高
	if _toast_timer > TOAST_DURATION - TOAST_MERGE_WINDOW:
		toast_label.text += "\n" + message
		var lines := toast_label.text.split("\n")
		if lines.size() > TOAST_MAX_LINES:
			toast_label.text = "\n".join(lines.slice(lines.size() - TOAST_MAX_LINES))
	else:
		toast_label.text = message
	toast_label.modulate.a = 1.0
	_toast_timer = TOAST_DURATION
	_layout_world_toast()


func _boss_priority_notice(message: String) -> bool:
	return message.ends_with("第二阶段") or message.begins_with("⚠ 高危区域")


func _show_toast(message: String, receipt: bool, reading := false) -> void:
	var fighting := _boss_layer != null and _boss_layer.visible
	if fighting and not receipt and not reading and message.contains("\n"):
		var lines := message.split("\n", false)
		message = lines[0]
		lines.remove_at(0)
		if not lines.is_empty():
			_toast_backlog.push_front({"message": "\n".join(lines), "receipt": false})
	toast_label.text = message
	toast_label.modulate.a = 1.0
	_toast_timer = 1.5 if fighting and not receipt and not _boss_priority_notice(message) else TOAST_DURATION
	_toast_is_receipt = receipt
	_toast_is_reading = reading
	if reading:
		_toast_timer = clampf(2.0 + float(message.length()) / 12.0,4.0,10.0)
	_set_receipt_backdrop(receipt)
	_layout_world_toast()


func _set_receipt_backdrop(enabled: bool) -> void:
	# 收据与世界姓名隔离；直接使用 Label 背景，继承相同淡出且不添加输入层。
	if not enabled:
		toast_label.remove_theme_stylebox_override("normal")
		return
	if _receipt_backdrop == null:
		_receipt_backdrop = StyleBoxFlat.new()
		_receipt_backdrop.bg_color = Color(0.065, 0.105, 0.14, 0.96)
		_receipt_backdrop.border_color = Color("8f8a65")
		_receipt_backdrop.set_border_width_all(1)
		_receipt_backdrop.set_corner_radius_all(4)
		for side: int in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			_receipt_backdrop.set_content_margin(side, 0)
			_receipt_backdrop.set_expand_margin(side, 10)
	toast_label.add_theme_stylebox_override("normal", _receipt_backdrop)


func _queue_normal_toast(message: String) -> void:
	# 低优先级提示只保留一个最新三行组，不积攒过时的生态/教学播报。
	for pending: Dictionary in _toast_backlog:
		if not pending["receipt"] and not pending.get("reading",false):
			var lines := (str(pending["message"]) + "\n" + message).split("\n")
			pending["message"] = "\n".join(lines.slice(maxi(0, lines.size() - TOAST_MAX_LINES)))
			return
	var lines := message.split("\n")
	_toast_backlog.append({"message":"\n".join(lines.slice(maxi(0, lines.size() - TOAST_MAX_LINES))),"receipt":false})


func _toast_receipt(message: String, item_receipt: Dictionary = {}) -> void:
	if _toast_is_reading and _toast_timer > 0.0:
		_queue_reading(toast_label.text)
	# 完成/溢出收据不得被同帧掉落和宝箱摘要挤掉；超出三行时排队展示。
	if _toast_is_receipt and _toast_timer > 0.0:
		# 同类连续满仓掉落合并为精确数量，每种物品最多一张待播收据。
		if not item_receipt.is_empty():
			for pending: Dictionary in _toast_backlog:
				if str(pending.get("item_id", "")) != str(item_receipt["item_id"]): continue
				pending["stored_count"] += int(item_receipt["stored_count"])
				pending["pending_count"] += int(item_receipt["pending_count"])
				pending["total"] = item_receipt["total"]
				pending["show_hint"] = bool(pending["show_hint"]) or bool(item_receipt["show_hint"])
				pending["message"] = _item_reward_message(str(pending["item_id"]), int(pending["stored_count"]), int(pending["pending_count"]), int(pending["total"]), bool(pending["show_hint"]))
				return
		if _toast_timer > TOAST_DURATION - TOAST_MERGE_WINDOW and toast_label.text.count("\n") + message.count("\n") + 2 <= TOAST_MAX_LINES:
			_show_toast(toast_label.text + "\n" + message, true)
		else:
			var entry := item_receipt.duplicate()
			entry.merge({"message":message,"receipt":true})
			_toast_backlog.append(entry)
		return
	_show_toast(message, true)


# --- 选择前的实际收益（CharacterStats 的只读快照，展示层不重算养成公式） ---
const BENEFIT_NAMES := {
	"max_hp": "生命上限", "hp_regen": "生命回复/秒", "max_mp": "精力上限",
	"mp_regen": "精力回复/秒", "physical": "物理攻击", "magic": "魔法攻击",
	"heal": "治疗回复", "move": "移动速度", "attack_interval": "平均普攻间隔",
	"heavy_cooldown": "重击冷却", "lifesteal": "普攻吸血", "gold": "金币倍率",
	"xp": "经验倍率", "knock": "击退倍率",
}


func _benefit_value(key: String, value: float) -> String:
	if key in ["gold", "xp", "knock"]:
		return "×%.2f" % value
	if key in ["attack_interval", "heavy_cooldown"]:
		return "%.2f秒" % value
	return "%.2f" % value


func _benefit_text(preview: Dictionary, include_key_stats := false) -> String:
	if preview.has("effect"):
		return str(preview["effect"])
	var lines: Array[String] = []
	var before: Dictionary = preview["before"]
	var after: Dictionary = preview["after"]
	for key: String in BENEFIT_NAMES:
		if not is_equal_approx(float(before[key]), float(after[key])) \
				or (include_key_stats and key in ["max_hp", "physical"]):
			lines.append("%s  %s → %s" % [BENEFIT_NAMES[key],
					_benefit_value(key, before[key]), _benefit_value(key, after[key])])
	return "\n".join(lines) if not lines.is_empty() else "当前数值已到上限，无额外提升"


func _owned_passive_text() -> String:
	var parts: Array[String] = []
	for entry: Dictionary in CharacterStats.PASSIVE_POOL:
		var rank := GameState.stats.passive_level(entry["id"])
		if rank > 0:
			parts.append("%s%d阶（满）" % [entry["name"], rank]
					if entry["id"] in CharacterStats.WEAPON_PASSIVES else "%s%d级" % [entry["name"], rank])
	return "已获赐福：" + ("、".join(parts) if not parts.is_empty() else "暂无")


func _readable_label(text := "", font_size := 18) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", font_size)
	return label


## 通用的小型阅读层：可滚动正文和固定关闭按钮，继承 Root 的实际安全区。
func _new_choice_layer(layer_name: String, title: String) -> Control:
	var layer := Control.new()
	layer.name = layer_name
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.visible = false
	get_node("Root").add_child(layer)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.5)
	layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -332
	panel.offset_right = 332
	panel.offset_top = -266
	panel.offset_bottom = 266
	HotwTheme.paper_panel(panel, HotwTheme.PAPER_SPECIAL)
	layer.add_child(panel)
	var margin := MarginContainer.new()
	for edge: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 20)
	panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	margin.add_child(content)
	var ribbon := HotwTheme.ribbon_tag(title, 0, 260)
	ribbon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(ribbon)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)
	var body := VBoxContainer.new()
	body.name = "Body"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)
	var close := Button.new()
	close.name = "ChoiceClose"
	close.text = "关闭 / 返回"
	close.custom_minimum_size = Vector2(0, 56)
	close.pressed.connect(_close_choice_layer)
	content.add_child(close)
	return layer


func _setup_choice_layers() -> void:
	_task_layer = _new_choice_layer("TaskListLayer", "当前委托")
	_task_rows = _task_layer.find_child("Body", true, false)
	_stat_layer = _new_choice_layer("StatPreviewLayer", "属性点收益")
	var body: VBoxContainer = _stat_layer.find_child("Body", true, false)
	_stat_preview = _readable_label()
	_stat_preview.name = "StatPreview"
	body.add_child(_stat_preview)
	_stat_owned = _readable_label("", 16)
	body.add_child(_stat_owned)
	_stat_confirm = Button.new()
	_stat_confirm.name = "ConfirmAttribute"
	_stat_confirm.custom_minimum_size = Vector2(0, 60)
	_stat_confirm.pressed.connect(_confirm_stat_point)
	body.add_child(_stat_confirm)
	_passive_owned = _readable_label("", 16)
	_passive_owned.name = "OwnedPassives"
	_passive_owned.custom_minimum_size.x = 860
	_passive_owned.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	passive_layer.get_node("PassiveVB").add_child(_passive_owned)
	for card: Button in passive_cards:
		card.custom_minimum_size = Vector2(280, 192)
		card.add_theme_font_size_override("font_size", 18)


func _choice_layer_visible() -> bool:
	return (_task_layer != null and _task_layer.visible) \
			or (_stat_layer != null and _stat_layer.visible)


func _can_open_choice() -> bool:
	return not passive_layer.visible and not _choice_layer_visible()


func _open_choice_layer(layer: Control) -> void:
	_push_modal(layer)


func _close_choice_layer() -> void:
	_stat_attribute = ""
	_pending_abandon_id = ""
	if not _modal_stack.is_empty():
		_pop_modal(_modal_stack.back()["layer"])


func _open_stat_preview(attribute: String) -> void:
	if not _can_open_choice() or GameState.stats.pending_points <= 0:
		return
	_stat_attribute = attribute
	_refresh_stat_preview()
	_open_choice_layer(_stat_layer)


func _refresh_stat_preview() -> void:
	var names := {"strength": "力量", "agility": "敏捷", "intellect": "智力"}
	if not names.has(_stat_attribute):
		return
	var points := GameState.stats.pending_points
	_stat_preview.text = "%s +1（可分配 %d 点）\n\n%s" % [names[_stat_attribute], points,
			_benefit_text(GameState.stats.preview_attribute(_stat_attribute))]
	_stat_owned.text = _owned_passive_text()
	_stat_confirm.text = "确认分配 1 点%s" % names[_stat_attribute]
	_stat_confirm.disabled = points <= 0


func _confirm_stat_point() -> void:
	if _stat_layer == null or not _stat_layer.visible or passive_layer.visible \
			or GameState.stats.pending_points <= 0:
		return
	var attribute := _stat_attribute
	# 先关闭并清空目标；重复/延迟回调不能再次消费属性点。
	_close_choice_layer()
	GameState.allocate(attribute)


func _on_quest_list_changed(active_quests: Array, tracked_quest_id: String) -> void:
	_task_snapshot = active_quests.duplicate(true)
	_tracked_quest_id = tracked_quest_id
	if _task_layer != null and _task_layer.visible:
		_refresh_task_list()
		_sync_modal_focus()


func _open_task_list() -> void:
	if not _can_open_choice():
		return
	# quest_list_changed is the authoritative full list, including the camp pilot.
	if _task_snapshot.is_empty():
		for quest: Dictionary in GameState.quests.get("active", []):
			_task_snapshot.append(preload("res://scripts/ui/quest_presentation.gd").snapshot(quest))
	_tracked_quest_id = GameState.tracked_quest_id
	_refresh_task_list()
	_open_choice_layer(_task_layer)


func _refresh_task_list() -> void:
	for child: Node in _task_rows.get_children():
		_task_rows.remove_child(child)
		child.queue_free()
	if _task_snapshot.is_empty():
		_task_rows.add_child(_readable_label("暂无进行中的委托\n寻找「!」标记的居民或线索，靠近后点击交互。"))
	var ordered := _task_snapshot.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("id", "")) == _tracked_quest_id and str(b.get("id", "")) != _tracked_quest_id)
	for quest: Dictionary in ordered:
		var id := str(quest.get("id", ""))
		var row := VBoxContainer.new()
		row.name = "QuestRow_" + id
		_task_rows.add_child(row)
		var status := str(quest.get("ui_status", "可交付" if int(quest.get("progress", 0)) >= int(quest.get("need", 1)) else "进行中"))
		var progress := str(quest.get("step_progress", "%d/%d" % [int(quest.get("progress", 0)), int(quest.get("need", 1))]))
		row.add_child(_readable_label("【%s】%s  %s" % ["当前跟踪 · " + status if id == _tracked_quest_id else status, quest.get("title", "委托"), progress]))
		row.add_child(_readable_label(QuestPresentation.next_action(quest), 16))
		var actions := HBoxContainer.new()
		actions.add_theme_constant_override("separation", 12)
		row.add_child(actions)
		var track := Button.new()
		track.name = "Track_" + id
		track.text = "取消跟踪" if id == _tracked_quest_id else "跟踪此委托"
		track.custom_minimum_size = Vector2(188, 56)
		track.disabled = false
		track.pressed.connect(_request_quest_action.bind(id, false))
		actions.add_child(track)
		var abandon := Button.new()
		abandon.name = "Abandon_" + id
		abandon.text = "放弃委托"
		abandon.custom_minimum_size = Vector2(148, 56)
		abandon.visible = bool(quest.get("can_abandon", true))
		abandon.disabled = not abandon.visible
		abandon.pressed.connect(_request_quest_action.bind(id, true))
		actions.add_child(abandon)
		if id == _pending_abandon_id and bool(quest.get("can_abandon", true)):
			row.add_child(_readable_label("暂停此调查？已发生的世界变化、任务物件和已支付记录仍会保留，可向巡守继续。" if quest.get("kind", "") in ["camp_ecology", "outpost", "campaign"] else "放弃后当前进度不会保留，确定放弃？", 16))
			var confirm := Button.new()
			confirm.name = "ConfirmAbandon_" + id
			confirm.text = "确认放弃此委托"
			confirm.custom_minimum_size = Vector2(0, 56)
			HotwTheme.style_ts_square_button(confirm, true)
			confirm.pressed.connect(_confirm_quest_abandon.bind(id))
			row.add_child(confirm)
			var cancel := Button.new()
			cancel.name = "CancelAbandon_" + id
			cancel.text = "保留委托"
			cancel.custom_minimum_size = Vector2(0, 56)
			cancel.pressed.connect(func() -> void:
				_pending_abandon_id = ""
				_refresh_task_list()
				_sync_modal_focus())
			row.add_child(cancel)

		var detail_toggle := Button.new()
		detail_toggle.name = "DetailsToggle_" + id
		detail_toggle.custom_minimum_size = Vector2(112, 56)
		detail_toggle.text = "收起详情" if _task_details_open.get(id, false) else "查看详情"
		actions.add_child(detail_toggle)
		var details := VBoxContainer.new()
		details.name = "QuestDetails_" + id
		details.visible = _task_details_open.get(id, false)
		row.add_child(details)
		for field: String in ["ui_objective", "ui_reward", "history", "live_facts", "rules"]:
			if not str(quest.get(field, "")).is_empty():
				details.add_child(_readable_label(("规则说明：" if field == "rules" else "") + str(quest[field]), 16))
		detail_toggle.pressed.connect(func() -> void:
			details.visible = not details.visible
			_task_details_open[id] = details.visible
			detail_toggle.text = "收起详情" if details.visible else "查看详情")
	# Automatic bounties retain their existing settlement rules and have no
	# new tracking/abandon actions. They stay readable even with no NPC quests.
	var bounty_section := VBoxContainer.new()
	bounty_section.name = "AutomaticBountySection"
	bounty_section.add_theme_constant_override("separation", 6)
	_task_rows.add_child(bounty_section)
	var bounty_title := _readable_label("自动赏金（达成自动结算）", 18)
	bounty_title.add_theme_color_override("font_color", HotwTheme.GOLD)
	bounty_section.add_child(bounty_title)
	var bounty_text := bounty_label.text
	if bounty_text.is_empty():
		bounty_text = "附近暂无合适赏金 · 继续探索"
	if not GameState.bounty.is_empty():
		bounty_text += "\n奖励基数：%d 金币 · %d 经验" % [int(GameState.bounty.get("gold", 0)), int(GameState.bounty.get("xp", 0))]
	var bounty_detail := _readable_label(bounty_text, 16)
	bounty_detail.name = "AutomaticBountyDetail"
	bounty_section.add_child(bounty_detail)
	_task_rows.add_child(HSeparator.new())


func _request_quest_action(id: String, abandon: bool) -> void:
	if _task_layer == null or not _task_layer.visible or passive_layer.visible:
		return
	if abandon:
		_pending_abandon_id = id
		_refresh_task_list()
		_sync_modal_focus()
	else:
		_pending_abandon_id = ""
		EventBus.quest_track_requested.emit("" if id == _tracked_quest_id else id)


func _confirm_quest_abandon(id: String) -> void:
	if _task_layer == null or not _task_layer.visible or passive_layer.visible \
			or id != _pending_abandon_id or id.is_empty():
		return
	_pending_abandon_id = ""
	EventBus.quest_abandon_requested.emit(id)
	_refresh_task_list()
	_sync_modal_focus()


func _on_equipment_offer_changed() -> void:
	# 掉落只更新菜单标记，不打断战斗打开背包。
	if _equipment_badge != null:
		_equipment_badge.text = ""
	if _inv_layer != null and _inv_layer.visible:
		_refresh_inventory()
	_refresh_menu_badge()


# --- Six fixed combat actions and reversible reading stack ---
var _shortcut_btn: Button
var _shortcut_icon: TextureRect
var _shortcut_status: Label
var _recovery_status: Label
var _more_btn: Button
var _more_panel: PanelContainer
var _more_body: VBoxContainer
var _more_page := "actions"
var _more_skills: HBoxContainer
var _more_items: VBoxContainer
var _context_btn: Button
var _context_target_label: Label
var _context_payload: Dictionary = {}
var _context_pressed_id := ""
var _modal_stack: Array[Dictionary] = []
var _gesture_gate: Node
var _ecology_layer: Control
var _map_layer: Control
var _stats_overview_layer: Control
var _menu_growth_btn: Button
var _tracked_plate: Panel
var _quest_hud_wide := false
var _dialogue_options: Array = []
var _dialogue_questions: Array = []
var _dialogue_rules := ""
var _dialogue_reading_page := ""
var _dialogue_question_index := -1
var _dialogue_has_offer := false
var _dialogue_confirm_text := ""
var _dialogue_option_box: VBoxContainer
var _dialogue_option_scroll: ScrollContainer
var _dialogue_selected_option: Dictionary = {}
var _dialogue_action_name := ""
var _dialogue_back_action_name := ""

func _setup_six_button_hud() -> void:
	var root: Control = get_node("Root")
	_shortcut_btn = _new_mobile_action("ShortcutBtn", ICON_BOLT, "法弹")
	_shortcut_icon = _shortcut_btn.get_node("ActionIcon")
	_shortcut_status = _action_status(_shortcut_btn)
	_shortcut_btn.button_down.connect(_activate_shortcut)
	_more_btn = _new_mobile_action("MoreBtn", ICON_BAG, "更多")
	_more_btn.pressed.connect(_toggle_more)
	_recovery_status = _action_status(_quick_btn)
	_context_btn = _new_mobile_action("ContextBtn", ICON_CODEX, "交流")
	_context_btn.visible = false
	_context_target_label = _readable_label("", 16)
	_context_target_label.name = "ContextTarget"
	_context_target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_context_target_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_context_target_label.add_theme_color_override("font_color", Color("fff0c5"))
	_context_target_label.add_theme_color_override("font_outline_color", Color("102232"))
	_context_target_label.add_theme_constant_override("outline_size", 4)
	_context_target_label.position = Vector2(-120, -28)
	_context_target_label.size = Vector2(280, 24)
	_context_btn.add_child(_context_target_label)
	_context_btn.button_down.connect(func() -> void: _context_pressed_id = str(_context_payload.get("target_id", "")))
	_context_btn.pressed.connect(_request_context_action)
	if EventBus.has_signal("context_interaction_changed"):
		EventBus.connect("context_interaction_changed", _on_context_changed)
	_setup_more_panel()
	_setup_adventure_menu()
	_setup_reading_surfaces()
	for button: Button in [%BtnBag, %BtnEco, %BtnCodex, %BtnShop, %ReturnTownBtn]:
		button.hide()
	bounty_label.hide()
	stats_label.get_parent().hide()
	stat_buttons.hide()
	_tracked_plate = Panel.new()
	_tracked_plate.name = "TrackedQuestPlate"
	_tracked_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tracked_style := HotwTheme.panel_style()
	tracked_style.bg_color = Color(0.065, 0.105, 0.14, 0.93)
	tracked_style.border_color = Color("8f8a65")
	tracked_style.shadow_size = 4
	_tracked_plate.add_theme_stylebox_override("panel", tracked_style)
	root.add_child(_tracked_plate)
	quest_label.reparent(root)
	quest_label.name = "TrackedQuest"
	quest_label.add_theme_font_size_override("font_size", 17)
	quest_label.add_theme_color_override("font_color", Color("fff0c5"))
	quest_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	quest_label.clip_text = true
	quest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quest_label.max_lines_visible = 3
	# The embedded iOS font includes 三, while U+2630 would rely on unavailable system fallback.
	%PauseBtn.text = "三"
	%PauseBtn.get_node("Caption").text = "菜单"
	%Minimap.mouse_filter = Control.MOUSE_FILTER_STOP
	%Minimap.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	%Minimap.gui_input.connect(_on_minimap_input)
	var passive_close := Button.new()
	passive_close.name = "PassiveClose"
	passive_close.text = "稍后选择 / 返回"
	passive_close.custom_minimum_size.y = 52
	passive_close.pressed.connect(func() -> void: _pop_modal(passive_layer))
	passive_layer.get_node("PassiveVB").add_child(passive_close)
	root.resized.connect(_layout_six_button_hud)
	_gesture_gate = preload("res://scripts/ui/fresh_gesture_gate.gd").new()
	_gesture_gate.name = "FreshGestureGate"
	add_child(_gesture_gate)
	_layout_six_button_hud()
	_refresh_six_action_feedback()

func _new_mobile_action(node_name: String, texture: Texture2D, caption: String) -> Button:
	var button := Button.new()
	button.set_script(preload("res://scripts/ui/mobile_action_button.gd"))
	button.name = node_name
	button.focus_mode = Control.FOCUS_NONE
	button.set("input_allowed", _can_use_mobile_controls)
	get_node("Root").add_child(button)
	HotwTheme.style_ts_round_button(button)
	var icon := HotwTheme.add_icon(button, texture, 20)
	icon.name = "ActionIcon"
	_add_button_caption(button, caption)
	return button

func _action_status(button: Button) -> Label:
	var label := _readable_label("", 14)
	label.name = "ActionStatus"
	label.set_anchors_preset(Control.PRESET_CENTER)
	label.offset_left = -44
	label.offset_right = 44
	label.offset_top = -14
	label.offset_bottom = 14
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_outline_color", Color("102232"))
	label.add_theme_constant_override("outline_size", 5)
	button.add_child(label)
	return label

func _bottom_action(button: Control, rect: Rect2) -> void:
	button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	button.custom_minimum_size = rect.size
	button.offset_left = rect.position.x
	button.offset_top = rect.position.y
	button.offset_right = rect.end.x
	button.offset_bottom = rect.end.y

func _layout_six_button_hud() -> void:
	if _shortcut_btn == null:
		return
	var root: Control = get_node("Root")
	_bottom_action(%AttackBtn, Rect2(-140, -148, 120, 120))
	_bottom_action(guard_button, Rect2(-250, -116, 92, 92))
	_bottom_action(%DashBtn, Rect2(-124, -254, 88, 88))
	_bottom_action(_shortcut_btn, Rect2(-238, -224, 88, 88))
	_bottom_action(_quick_btn, Rect2(-346, -206, 80, 80))
	_bottom_action(_more_btn, Rect2(-346, -104, 80, 80))
	_bottom_action(_context_btn, Rect2(-184, -330, 160, 58))
	_context_btn.get_node("ActionIcon").visible = false
	var context_caption: Label = _context_btn.get_node("Caption")
	context_caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	context_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	context_caption.add_theme_font_size_override("font_size", 19)
	HotwTheme.style_ts_square_button(_context_btn)
	var joystick: Control = root.get_node("Joystick")
	joystick.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	joystick.offset_left = 34
	joystick.offset_top = -214
	joystick.offset_right = 210
	joystick.offset_bottom = -38
	%PauseBtn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	%PauseBtn.custom_minimum_size = Vector2(64, 64)
	%PauseBtn.offset_left = -80
	%PauseBtn.offset_right = -16
	%PauseBtn.offset_top = 16
	%PauseBtn.offset_bottom = 80
	%Minimap.offset_left = -320
	%Minimap.offset_right = -96
	%Minimap.offset_top = 16
	%Minimap.offset_bottom = 130
	var top: Control = root.get_node("TopLeft")
	top.position = Vector2(48, 22)
	# HP is nested inside the ghost bar: its legacy 286px minimum must not
	# expand the 246px container beyond the status plate.
	hp_bar.custom_minimum_size.x = 0
	_hp_ghost_bar.custom_minimum_size.x = 246
	mp_bar.custom_minimum_size.x = 246
	xp_bar.custom_minimum_size.x = 246
	# Lower every child minimum before shrinking the parent: the reverse order
	# clamps the first mount to the old 286px minimum until a later resize.
	top.reset_size()
	top.size = Vector2(246, 70)
	_hud_plate.position = Vector2(14, 14)
	_hud_plate.size = Vector2(292, 88)
	_layout_quest_hud()
	# 当前交互居民的名字在角色上方；反馈放到下方中间的空档，不压住名字或六键。
	var feedback_width := minf(480.0, maxf(240.0, root.size.x - 728.0))
	_combat_toast.offset_left = -feedback_width * 0.5
	_combat_toast.offset_right = feedback_width * 0.5
	_combat_toast.offset_top = root.size.y - 172.0
	_combat_toast.offset_bottom = root.size.y - 96.0
	_combat_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_combat_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout_boss_hud()
	_more_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_more_panel.offset_left = -minf(816, root.size.x - 232)
	_more_panel.offset_right = -366
	_more_panel.offset_top = -minf(470, root.size.y - 144)
	_more_panel.offset_bottom = -20
	_return_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_return_panel.offset_left = -160
	_return_panel.offset_right = 160
	_return_panel.offset_top = -98
	_return_panel.offset_bottom = -34
	for layer: Control in [_task_layer, _stat_layer, _ecology_layer, _map_layer, _stats_overview_layer]:
		if layer != null:
			var panel: Control = layer.get_node("Panel")
			panel.offset_top = -minf(276, root.size.y * 0.5 - 20)
			panel.offset_bottom = minf(276, root.size.y * 0.5 - 20)
			panel.offset_left = -minf(356, root.size.x * 0.5 - 24)
			panel.offset_right = minf(356, root.size.x * 0.5 - 24)
	_layout_dialogue()

func _push_modal(layer: Control) -> void:
	if layer == null:
		return
	# Account for queued physical input before freezing and gating a new surface.
	Input.flush_buffered_events()
	if not _modal_stack.is_empty() and _modal_stack.back()["layer"] == layer:
		return
	if _more_panel != null:
		_more_panel.hide()
	if not _modal_stack.is_empty():
		(_modal_stack.back()["layer"] as Control).hide()
	_modal_stack.append({"layer": layer, "paused": get_tree().paused, "focus": get_viewport().gui_get_focus_owner()})
	layer.show()
	layer.get_parent().move_child(layer, -1)
	get_tree().paused = true
	_release_gameplay_touches()
	if _gesture_gate != null:
		_gesture_gate.require_release()
	_sync_modal_focus()

func _pop_modal(layer: Control) -> void:
	if layer == null or _modal_stack.is_empty() or _modal_stack.back()["layer"] != layer:
		return
	var previous: Dictionary = _modal_stack.pop_back()
	layer.hide()
	get_tree().paused = bool(previous["paused"])
	if not _modal_stack.is_empty():
		(_modal_stack.back()["layer"] as Control).show()
	_refresh_stats_overview()
	_release_gameplay_touches()
	if _gesture_gate != null:
		_gesture_gate.require_release()
	_pending_abandon_id = ""
	_sync_modal_focus(previous.get("focus") as Control)

func _setup_adventure_menu() -> void:
	var vb: VBoxContainer = pause_layer.get_node("PausePanel/Margin/VB")
	var grid := GridContainer.new()
	grid.name = "AdventurePages"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	vb.add_child(grid)
	vb.move_child(grid, 2)
	for spec: Array in [["MenuInventory", "背包", _toggle_inventory], ["MenuTasks", "委托", _open_task_list],
			["MenuGrowth", "成长", _open_stats_overview], ["MenuCodex", "图鉴", _toggle_codex],
			["MenuEcology", "生态", _toggle_ecology], ["MenuShop", "游商商店", _toggle_shop],
			["MenuRecall", "回城", _menu_recall], ["MenuMap", "地图", _open_map]]:
		var button := Button.new()
		button.name = spec[0]
		button.text = spec[1]
		button.custom_minimum_size = Vector2(160, 56)
		button.pressed.connect(spec[2])
		grid.add_child(button)
		if spec[0] == "MenuGrowth":
			_menu_growth_btn = button
	%ResumeBtn.custom_minimum_size = Vector2(0, 48)
	%SaveBtn.custom_minimum_size = Vector2(0, 48)
	%PauseSettingsBtn.custom_minimum_size = Vector2(0, 48)
	%MenuBtn.custom_minimum_size = Vector2(0, 48)

func _refresh_menu_badge() -> void:
	var bag_button := pause_layer.find_child("MenuInventory", true, false) as Button
	if bag_button != null and GameState.has_method("equipment_snapshot"):
		var snapshot: Dictionary = GameState.call("equipment_snapshot")
		var pending_count := (snapshot.get("pending", []) as Array).size() + (1 if not (snapshot.get("first_boss_choices", []) as Array).is_empty() else 0)
		bag_button.text = "背包" + (" · %d待领" % pending_count if pending_count > 0 else "")
	if _menu_growth_btn != null:
		var count := GameState.stats.pending_points + GameState.stats.pending_passive_picks
		_menu_growth_btn.text = "成长" + (" · %d待选" % count if count > 0 else "")

func _menu_recall() -> void:
	while not _modal_stack.is_empty():
		_pop_modal(_modal_stack.back()["layer"])
	EventBus.return_to_town_requested.emit()

func _setup_reading_surfaces() -> void:
	_ecology_layer = _new_choice_layer("EcologyReadingLayer", "生态监测")
	var body: VBoxContainer = _ecology_layer.find_child("Body", true, false)
	ecology_label.reparent(body)
	ecology_label.custom_minimum_size.x = 0
	body.add_child(_readable_label("↑ 增长　↓ 减少　＋ 迁入　✕ 消失\n生态仍在持续演变，详情来自最近一次观测。", 16))
	_stats_overview_layer = _new_choice_layer("GrowthLayer", "角色成长")
	_map_layer = _new_choice_layer("MapReadingLayer", "已知地图与当前线索")
	body = _map_layer.find_child("Body", true, false)
	var map := preload("res://scripts/ui/minimap.gd").new()
	map.name = "ReadingMap"
	map.custom_minimum_size = Vector2(580, 280)
	body.add_child(map)
	body.add_child(_readable_label("只显示当前看见的目标。居民提供的情报只表示大致区域；离开视野后的线索会标注最后所见。", 16))

func _open_stats_overview() -> void:
	var body: VBoxContainer = _stats_overview_layer.find_child("Body", true, false)
	if body.get_child_count() == 0:
		var summary := _readable_label()
		summary.name = "GrowthSummary"
		body.add_child(summary)
		for attribute: String in ["strength", "agility", "intellect"]:
			var button := Button.new()
			button.name = "PreviewAttribute_" + attribute
			button.text = "分配" + {"strength": "力量", "agility": "敏捷", "intellect": "智力"}[attribute] + " · 查看收益"
			button.custom_minimum_size.y = 52
			button.pressed.connect(_open_stat_preview.bind(attribute))
			body.add_child(button)
		var blessing := Button.new()
		blessing.name = "OpenBlessing"
		blessing.custom_minimum_size.y = 56
		blessing.pressed.connect(_open_passive_pick)
		body.add_child(blessing)
	_refresh_stats_overview()
	_push_modal(_stats_overview_layer)


## 更新数据不重建按钮、不改模态栈；子页消费资格后也能保持焦点身份。
func _refresh_stats_overview() -> void:
	if _stats_overview_layer == null:
		return
	var body: VBoxContainer = _stats_overview_layer.find_child("Body", true, false)
	if body.get_child_count() == 0:
		return
	(body.get_node("GrowthSummary") as Label).text = "等级 %d　金币 %d\n%s\n%s" % [GameState.stats.level, GameState.gold, _region_name, _owned_passive_text()]
	for attribute: String in ["strength", "agility", "intellect"]:
		(body.get_node("PreviewAttribute_" + attribute) as Button).disabled = GameState.stats.pending_points <= 0
	var blessing := body.get_node("OpenBlessing") as Button
	blessing.text = "选择赐福（%d次）" % GameState.stats.pending_passive_picks
	blessing.disabled = GameState.stats.pending_passive_picks <= 0

func _toggle_ecology() -> void:
	if _ecology_layer.visible:
		_pop_modal(_ecology_layer)
	else:
		_push_modal(_ecology_layer)

func _on_minimap_input(event: InputEvent) -> void:
	if (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
			or (event is InputEventScreenTouch and event.pressed):
		%Minimap.accept_event()
		_open_map()

func _open_map() -> void:
	(_map_layer.find_child("ReadingMap", true, false) as Control).call("_refresh_navigation")
	_push_modal(_map_layer)

func _setup_more_panel() -> void:
	_more_panel = PanelContainer.new()
	_more_panel.name = "MoreActions"
	_more_panel.visible = false
	HotwTheme.paper_panel(_more_panel, HotwTheme.WOOD_TILE, 28)
	get_node("Root").add_child(_more_panel)
	var margin := MarginContainer.new()
	for edge: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 16)
	_more_panel.add_child(margin)
	_more_body = VBoxContainer.new()
	_more_body.add_theme_constant_override("separation", 10)
	margin.add_child(_more_body)
	var top := HBoxContainer.new()
	_more_body.add_child(top)
	for spec: Array in [["actions", "技能 / 物品"], ["shortcut", "战斗预设"], ["recovery", "恢复预设"]]:
		var tab := Button.new()
		tab.name = "MoreTab_" + str(spec[0])
		tab.text = spec[1]
		tab.custom_minimum_size = Vector2(112, 48)
		tab.pressed.connect(_set_more_page.bind(spec[0]))
		top.add_child(tab)
	_more_skills = HBoxContainer.new()
	_more_skills.add_theme_constant_override("separation", 10)
	_more_body.add_child(_more_skills)
	for button: Button in [%HeavyBtn, %BoltBtn, %HealBtn, %EmpowerBtn]:
		button.reparent(_more_skills)
		button.custom_minimum_size = Vector2(88, 88)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_more_body.add_child(scroll)
	_more_items = VBoxContainer.new()
	_more_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_more_items.add_theme_constant_override("separation", 8)
	scroll.add_child(_more_items)
	var close := Button.new()
	close.name = "MoreClose"
	close.text = "关闭 · 世界继续运行"
	close.custom_minimum_size.y = 48
	close.pressed.connect(func() -> void: _more_panel.hide())
	_more_body.add_child(close)

func _toggle_more() -> void:
	if not _can_use_mobile_controls():
		return
	_more_panel.visible = not _more_panel.visible
	if _more_panel.visible:
		_set_more_page("actions")

func _set_more_page(page: String) -> void:
	_more_page = page
	_more_skills.visible = page == "actions"
	for child in _more_items.get_children():
		_more_items.remove_child(child)
		child.queue_free()
	if page == "shortcut":
		_more_items.add_child(_readable_label("选择常驻战斗键。所有技能仍可从更多中使用。", 16))
		for id: String in ["bolt", "heavy", "empower"]:
			_add_more_row("ShortcutPreset_" + id, _skill_name(id) + (" · 已预设" if GameState.settings.get("mobile_shortcut", "bolt") == id else ""), _set_shortcut.bind(id))
	elif page == "recovery":
		_more_items.add_child(_readable_label("恢复键只使用选定资源。缺少物品、精力或冷却时不会自动替换。", 16))
		_add_more_row("RecoveryPreset_heal", "治疗技能 · %d MP" % CharacterStats.HEAL_COST, _set_recovery.bind("heal"))
		for id: String in ItemCatalog.ids_of_kind("consumable"):
			_add_more_row("RecoveryPreset_" + id, "%s ×%d" % [ItemCatalog.name_of(id), GameState.count_item(id)], _set_recovery.bind("item:" + id))
	else:
		var count := 0
		for id: String in GameState.inventory:
			if GameState.count_item(id) <= 0:
				continue
			count += 1
			_add_more_row("QuickItem_" + id, "%s ×%d%s" % [ItemCatalog.name_of(id), GameState.count_item(id), " · 使用" if ItemCatalog.is_consumable(id) else " · 用途"], _more_item_action.bind(id))
		if count == 0:
			_more_items.add_child(_readable_label("暂无物品。技能始终可用，不受装备限制。", 16))

func _add_more_row(node_name: String, text: String, action: Callable) -> void:
	var button := Button.new()
	button.set_script(preload("res://scripts/ui/mobile_action_button.gd"))
	button.name = node_name
	button.text = text
	button.custom_minimum_size.y = 52
	button.set("input_allowed", _can_use_mobile_controls)
	button.pressed.connect(action)
	_more_items.add_child(button)

func _set_shortcut(id: String) -> void:
	GameState.set_setting("mobile_shortcut", id)
	_refresh_six_action_feedback()
	_set_more_page("shortcut")

func _set_recovery(preset: String) -> void:
	GameState.set_setting("mobile_recovery", preset)
	_refresh_quick_slot()
	_set_more_page("recovery")
	_toast_combat("恢复预设：" + ("治疗技能" if preset == "heal" else ItemCatalog.name_of(preset.trim_prefix("item:"))))

func _more_item_action(id: String) -> void:
	if ItemCatalog.is_consumable(id):
		EventBus.item_use_requested.emit(id)
		_set_more_page("actions")
	else:
		_toast_combat(ItemCatalog.name_of(id) + "：" + ItemCatalog.desc_of(id))

func _skill_name(id: String) -> String:
	return {"bolt": "法弹", "heavy": "重击", "empower": "强化"}.get(id, "法弹")

func _activate_shortcut() -> void:
	if not _can_use_mobile_controls():
		return
	var id := str(GameState.settings.get("mobile_shortcut", "bolt"))
	var reason := _skill_unavailable_reason({"heavy": 1, "bolt": 2, "empower": 4}.get(id, 2))
	if not reason.is_empty():
		_toast_combat(_skill_name(id) + "：" + reason)
		return
	match id:
		"heavy": TouchInput.queue_heavy()
		"empower": TouchInput.queue_empower()
		_: TouchInput.queue_bolt()

func _skill_unavailable_reason(index: int) -> String:
	var remaining := maxf(0, float(_cd_values[index]) - _cd_elapsed)
	if remaining > 0.05:
		return "冷却 %.1f" % remaining
	if _mp_now < float(skill_cds[index]["mp"]):
		return "精力不足"
	if index == 3 and _hp_full:
		return "生命已满"
	return ""

func _recovery_unavailable_reason() -> String:
	if _quick_id == "heal":
		return _skill_unavailable_reason(3)
	if GameState.count_item(_quick_id) <= 0:
		return "物品用尽"
	var needs_hp := CharacterStats.ITEM_HP_FRAC.has(_quick_id) and not _hp_full
	var needs_mp := CharacterStats.ITEM_MP_FRAC.has(_quick_id) and _mp_now < _mp_max_cache - 0.5
	return "" if needs_hp or needs_mp else "资源已满"

func _refresh_six_action_feedback() -> void:
	if _shortcut_btn == null:
		return
	var id := str(GameState.settings.get("mobile_shortcut", "bolt"))
	_shortcut_icon.texture = {"bolt": ICON_BOLT, "heavy": ICON_HEAVY, "empower": ICON_EMPOWER}.get(id, ICON_BOLT)
	(_shortcut_btn.get_node("Caption") as Label).text = _skill_name(id)
	_shortcut_status.text = _skill_unavailable_reason({"heavy": 1, "bolt": 2, "empower": 4}.get(id, 2))
	_refresh_quick_slot()
	_context_btn.visible = bool(_context_payload.get("available", false)) and _can_use_mobile_controls() and not _more_panel.visible

func _on_context_changed(payload: Dictionary) -> void:
	_context_payload = payload.duplicate(true)
	_context_target_label.text = str(payload.get("target_title", ""))
	(_context_btn.get_node("Caption") as Label).text = str(payload.get("label", "交流"))
	_refresh_six_action_feedback()

func _request_context_action() -> void:
	if not _can_use_mobile_controls() or _context_pressed_id.is_empty():
		return
	# Target is pinned at touch-down. A changing nearby candidate cannot steal release.
	TouchInput.call("queue_interact", _context_pressed_id)
	_context_pressed_id = ""

func _layout_dialogue() -> void:
	if _dialogue_panel == null:
		return
	var root: Control = get_node("Root")
	var width := minf(720, root.size.x - 64)
	var has_reading_options := not _dialogue_options.is_empty() or not _dialogue_questions.is_empty() or not _dialogue_rules.is_empty()
	var desired_height := (568 if _dialogue_options.size() > 2 else 510) if has_reading_options and _dialogue_reading_page.is_empty() else 348
	var height := minf(desired_height, root.size.y - 48)
	_dialogue_panel.set_anchors_preset(Control.PRESET_CENTER)
	_dialogue_panel.offset_left = -width * 0.5
	_dialogue_panel.offset_top = -height * 0.5
	_dialogue_panel.offset_right = width * 0.5
	_dialogue_panel.offset_bottom = height * 0.5
	_dialogue_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var has_portrait := _dialogue_faceset.texture != null
	_dialogue_faceset.visible = has_portrait
	(_dialogue_panel.get_node("PortraitFrame") as Control).visible = has_portrait
	var text_left := 130.0 if has_portrait else 32.0
	var show_options := has_reading_options and _dialogue_reading_page.is_empty()
	_dialogue_text_scroll.position = Vector2(text_left, 52)
	_dialogue_text_scroll.size = Vector2(width - text_left - 28, minf(122, height - 260) if show_options else height - 146)
	_dialogue_text.add_theme_font_size_override("font_size", 18)
	_dialogue_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_dialogue_tag.position.x = 126 if has_portrait else 28
	_dialogue_tag.size.x = width - _dialogue_tag.position.x - 28
	_dialogue_yes.position = Vector2(width - 338, height - 76)
	_dialogue_yes.size = Vector2(148, 56)
	_dialogue_no.position = Vector2(width - 176, height - 76)
	_dialogue_no.size = Vector2(148, 56)
	if _dialogue_option_scroll != null:
		_dialogue_option_scroll.position = Vector2(28, 184)
		_dialogue_option_scroll.size = Vector2(width - 56, height - 274)
		_dialogue_option_scroll.visible = show_options

func _show_dialogue_options() -> void:
	if _dialogue_option_box == null:
		_dialogue_option_scroll = ScrollContainer.new()
		_dialogue_option_scroll.name = "BranchOptionsScroll"
		_dialogue_option_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_dialogue_panel.add_child(_dialogue_option_scroll)
		_dialogue_option_box = VBoxContainer.new()
		_dialogue_option_box.name = "BranchOptions"
		_dialogue_option_box.add_theme_constant_override("separation", 8)
		_dialogue_option_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_dialogue_option_scroll.add_child(_dialogue_option_box)
	for child in _dialogue_option_box.get_children():
		_dialogue_option_box.remove_child(child)
		child.queue_free()
	_dialogue_text.text = str(_dialogue_text.get_meta("opening_text", ""))
	_dialogue_yes.visible = _dialogue_has_offer if _dialogue_options.is_empty() else not _dialogue_selected_option.is_empty()
	_dialogue_yes_label.text = _dialogue_confirm_text
	_dialogue_yes_label.add_theme_font_size_override("font_size", 18)
	_dialogue_no_label.text = "返回上一层" if not _dialogue_back_action_name.is_empty() else "返回 / 关闭"
	if not _dialogue_selected_option.is_empty():
		_dialogue_no_label.text = "返回方案"
		_dialogue_yes_label.text = "确认此选择"
		_dialogue_yes_label.add_theme_font_size_override("font_size", 15)
	if not _dialogue_reading_page.is_empty():
		_dialogue_no_label.text = "返回对话"
		if _dialogue_reading_page == "question" and _dialogue_question_index >= 0 and _dialogue_question_index < _dialogue_questions.size():
			var question: Dictionary = _dialogue_questions[_dialogue_question_index]
			_dialogue_text.text = "%s\n\n%s" % [question["label"], question["answer"]]
		else:
			_dialogue_text.text = "规则说明\n\n" + _dialogue_rules
	else:
		if not _dialogue_selected_option.is_empty():
			var option := _dialogue_selected_option
			var summary := _readable_label("选择：%s\n结果：%s\n风险：%s\n\n确认后才执行；返回不会提交选择。" % [option.get("label", ""), option.get("consequence", ""), option.get("risk", "")], 17)
			summary.add_theme_color_override("font_color", Color("291c10"))
			_dialogue_option_box.add_child(summary)
		else:
			for option: Dictionary in _dialogue_options:
				var button := Button.new()
				var action := str(option.get("action", ""))
				button.name = ("Branch_" + action).replace(":", "_")
				button.set_meta("quest_action", action)
				button.disabled = not bool(option.get("enabled", true))
				var utility := bool(option.get("utility", false))
				button.custom_minimum_size.y = 48 if utility else (112 if button.disabled else 96)
				button.alignment = HORIZONTAL_ALIGNMENT_LEFT
				button.add_theme_font_size_override("font_size", 16)
				button.text = "%s\n结果：%s\n风险：%s" % [option.get("label", ""), option.get("consequence", ""), option.get("risk", "")]
				if utility:
					button.text = str(option.get("label", "寻找其他线索"))
				if button.disabled:
					button.text += "\n不可选：" + str(option.get("disabled_reason", "当前条件不足"))
				button.pressed.connect(_preview_dialogue_option.bind(option))
				_dialogue_option_box.add_child(button)
		for index in _dialogue_questions.size():
			var button := Button.new()
			button.name = "DialogueQuestion_%d" % index
			button.text = str(_dialogue_questions[index]["label"])
			button.custom_minimum_size.y = 52
			button.add_theme_font_size_override("font_size", 17)
			button.pressed.connect(_show_dialogue_question.bind(index))
			_dialogue_option_box.add_child(button)
		if not _dialogue_rules.is_empty():
			var button := Button.new()
			button.name = "DialogueRules"
			button.text = "查看规则说明"
			button.custom_minimum_size.y = 52
			button.add_theme_font_size_override("font_size", 16)
			button.pressed.connect(_show_dialogue_rules)
			_dialogue_option_box.add_child(button)
	_layout_dialogue()
	_bind_reading_buttons(_dialogue_panel)

## 追问只是阅读当前载荷，保留原行动和分支预览；不发出任何任务操作信号。
func _show_dialogue_question(index: int) -> void:
	if not _dialogue_panel.visible or index < 0 or index >= _dialogue_questions.size() or not _can_use_reading_control():
		return
	_dialogue_question_index = index
	_dialogue_reading_page = "question"
	_refresh_dialogue_reading()


func _show_dialogue_rules() -> void:
	if not _dialogue_panel.visible or _dialogue_rules.is_empty() or not _can_use_reading_control():
		return
	_dialogue_reading_page = "rules"
	_refresh_dialogue_reading()


func _return_dialogue_reading() -> void:
	_dialogue_reading_page = ""
	_dialogue_question_index = -1
	_refresh_dialogue_reading()


func _refresh_dialogue_reading() -> void:
	_dialogue_text_scroll.scroll_vertical = 0
	_show_dialogue_options()
	_sync_modal_focus()
	if _gesture_gate != null:
		_gesture_gate.require_release()


func _preview_dialogue_option(option: Dictionary) -> void:
	if not bool(option.get("enabled", true)):
		return
	if _gesture_gate != null and not _gesture_gate.armed:
		return
	_dialogue_selected_option = option.duplicate(true)
	_show_dialogue_options()
	_sync_modal_focus()
	_gesture_gate.require_release()

func _bind_reading_buttons(layer: Control) -> void:
	for node in layer.find_children("*", "Button", true, false):
		var button := node as Button
		if button.get_script() == null:
			button.set_script(preload("res://scripts/ui/reading_action_button.gd"))
			button.set_process_input(true)
			EventBus.touch_input_reset.connect(button.cancel_touch)
			button.set("input_allowed", _can_use_reading_control)
		if button is OptionButton and _gesture_gate != null:
			_gesture_gate.watch_popup(button.bind_popup_input())

func _can_use_reading_control() -> bool:
	return _gesture_gate == null or _gesture_gate.armed

func _queue_mobile_skill(skill: String) -> void:
	# Native mouse clicks and synthetic touch mouse events must obey the same
	# gameplay boundary as the independent multitouch path.
	if not _can_use_mobile_controls():
		return
	match skill:
		"attack": TouchInput.queue_attack()
		"dash": TouchInput.queue_dash()
		"heavy": TouchInput.queue_heavy()
		"bolt": TouchInput.queue_bolt()
		"heal": TouchInput.queue_heal()
		"empower": TouchInput.queue_empower()

func _on_bounty_updated(text: String) -> void:
	bounty_label.text = text.replace(" · 本地线索 ", "\n本地线索：")
	if _task_layer != null and _task_layer.visible:
		_refresh_task_list()
		_sync_modal_focus()


## 正文可滑动但不是可执行按钮，不绘制按钮触点光圈。
class DialogueScrollSurface:
	extends "res://scripts/ui/reading_action_button.gd"

	func _draw() -> void:
		pass
