extends Node
class_name BattleManager

const _PetProgression := preload("res://scripts/progression/PetProgression.gd")
const _BUFF_SYSTEM_SCRIPT_PATH := "res://scripts/BuffSystem.gd"
const DEFAULT_BATTLE_BG := "res://assets/fightscenes/fightscene_bg_board_and_grid.png"
const WORLD_MAP_SCENE_PATH := "res://scenes/WorldMapScene.tscn"

@export var stage_data: StageResource
@export var battle_config: BattleConfigResource
@export var monster_library: Array[MonsterResource] = []
@export var ally_actor_paths: Array[NodePath] = []
@export var enemy_actor_paths: Array[NodePath] = []
@export var feedback_manager_path: NodePath
@export var cut_in_panel_path: NodePath
@export var weather_label_path: NodePath
@export var wave_overlay_path: NodePath
@export var wave_label_path: NodePath
@export var battlefield_root_path: NodePath
@export var opening_prompt_label_path: NodePath
@export var stage_background_path: NodePath
@export var exit_button_path: NodePath
@export var hit_feedback_path: NodePath
@export var grid_manager_path: NodePath
@export var telegraph_layer_path: NodePath
@export var drag_controller_path: NodePath
@export var battle_skill_fx_player_path: NodePath = NodePath("../BattleSkillFxPlayer")
@export var pause_menu_overlay_path: NodePath = NodePath("../PauseMenuOverlay")
@export var pause_menu_continue_button_path: NodePath = NodePath("../PauseMenuOverlay/PauseMenuPanel/ContinueBattleButton")
@export var pause_menu_leave_button_path: NodePath = NodePath("../PauseMenuOverlay/PauseMenuPanel/BackToMapButton")
## 封印儀式進行中，戰鬥邏輯（ATB/冷卻/回復）的時間倍率；不影響 UI/濾鏡動畫。
@export_range(0.05, 1.0, 0.05) var seal_combat_slow_ratio: float = 0.1
@export_group("Seal Test Overrides")
## 測試模式總開關：開啟後套用以下封印測試覆寫參數。
@export var seal_test_mode_enabled: bool = true
## 測試模式：忽略血量門檻，怪物滿血也可封印。
@export var seal_test_ignore_hp_threshold: bool = true
## 測試模式：封印成功率強制 100%。
@export var seal_test_force_success: bool = true
## 測試模式：封印進行時戰鬥完全靜止（不跑 ATB/冷卻/回復）；建議關閉改以 `seal_combat_slow_ratio` 慢動作測。
@export var seal_test_freeze_combat: bool = false
## 測試模式：按下封印按鈕後立即可畫圈（不等待前置動畫）。
@export var seal_test_instant_drawing: bool = true
## 測試模式：封印圈選半徑覆寫（像素）；<=0 表示不覆寫（改用 `BattleSealManager.hold_find_radius`）。
@export var seal_test_pick_radius_override: float = 0.0
@export_group("CutIn Presentation")
@export var cutin_focus_scale_mul: float = 1.24
@export var cutin_focus_scale_up_sec: float = 0.10
@export var cutin_overlay_fade_out_mul: float = 1.0
@export var cutin_overlay_fade_out_min_sec: float = 0.12
@export var cutin_spell_wait_extra_sec: float = 0.30
@export var cutin_focus_restore_sec: float = 0.12

var _allies: Array[PetAnimController] = []
var _enemies: Array[PetAnimController] = []
var _feedback_manager: FeedbackManager
var _cut_in_panel: Control
var _weather_label: Label
var _wave_overlay: Control
var _wave_label: Label
var _battlefield_root: Node2D
var _opening_prompt_label: Label
## TextureRect 或 ColorRect 皆可（改背景圖時自動判斷）
var _stage_background: Control
var _exit_button: BaseButton
var _exit_feedback_running: bool = false
var _signal_bus: Node
var _battle_signals: Node
var _atb_paused: bool = false
var _current_weather: String = "none"
var _pending_save_reason: String = "battle_result"
var _monster_by_id: Dictionary = {}
var _current_wave_index: int = 0
var _skill_slots: Array[BattleSkillSlot] = []
var _ultimate_cooldowns: Array[float] = [0.0, 0.0, 0.0]
## 與 _ultimate_cooldowns 同索引：本段冷卻的總秒數（供技能量條顯示）；施放後更新
var _ultimate_cooldown_max: Array[float] = [0.0, 0.0, 0.0]
var _enemy_ultimate_cooldowns: Dictionary = {}
var _default_battlefield_position: Vector2
var _default_background_position: Vector2
var _enemy_home_positions: Array[Vector2] = []
var _hit_feedback: Node
var _buff_system: BuffSystem
var _grid_manager: BattleGridManager
var _telegraph_layer: Node   # BattleTelegraphLayer（Node2D，掛在 BattlefieldRoot 與棋盤同座標）
var _battle_skill_fx: BattleSkillFxPlayer
var _pause_menu_overlay: Control
var _pause_continue_button: BaseButton
var _pause_leave_button: BaseButton
var _manual_pause_menu_open: bool = false
## 目前正在預警的格子索引；-1 表示無預警
var _telegraphed_cell_idx: int = -1
var _selected_prebattle_items: PackedStringArray = PackedStringArray()
var _ally_prebattle_modifiers: Dictionary = {}
var _ally_regen_state: Dictionary = {}
## await 演出期間若場景卸載或強制結束戰鬥，用世代號讓殘留 coroutine 提前 return。
var _async_flow_epoch: int = 0

var _battle_seal_combat_hold: bool = false
var _party_seal_capture_rate_flat: float = 0.0
var _battle_hitstop_active: bool = false
var _battle_hitstop_ticket: int = 0
## 封印成功演出（盟友 happy）進行中：禁止 `_check_battle_end` 提前進下一波。
var _is_waiting_for_ritual_finish: bool = false
@export var battle_seal_manager_path: NodePath = NodePath("../BattleSealLayer/BattleSealRoot")
@export var battle_seal_toggle_path: NodePath = NodePath("../BattleSealLayer/SealToggleButton")
var _battle_seal_manager: BattleSealManager
var _seal_toggle: BaseButton


func _invalidate_battle_async_flows() -> void:
	_async_flow_epoch += 1
	_cancel_local_hitstop()
	_atb_paused = false
	_manual_pause_menu_open = false
	if _pause_menu_overlay != null:
		_pause_menu_overlay.visible = false
	_set_actor_process_mode(Node.PROCESS_MODE_INHERIT)
	if _battle_seal_manager != null and _battle_seal_manager.is_seal_ritual_active():
		_battle_seal_manager.cancel_seal()
	_battle_seal_combat_hold = false
	_is_waiting_for_ritual_finish = false
	_set_battlefield_process_mode(Node.PROCESS_MODE_INHERIT)


func _async_flow_stale(ticket: int) -> bool:
	return ticket != _async_flow_epoch


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_signal_bus = get_node_or_null("/root/SignalBus")
	_battle_signals = get_node_or_null("/root/BattleSignals")
	_feedback_manager = get_node_or_null(feedback_manager_path)
	_cut_in_panel = get_node_or_null(cut_in_panel_path)
	_weather_label = get_node_or_null(weather_label_path)
	_wave_overlay = get_node_or_null(wave_overlay_path)
	_wave_label = get_node_or_null(wave_label_path)
	_battlefield_root = get_node_or_null(battlefield_root_path)
	_opening_prompt_label = get_node_or_null(opening_prompt_label_path)
	_stage_background = get_node_or_null(stage_background_path)
	_exit_button = get_node_or_null(exit_button_path) as BaseButton
	_hit_feedback = get_node_or_null(hit_feedback_path)
	if _hit_feedback != null and _hit_feedback.has_signal("strong_hitstop_requested"):
		if not _hit_feedback.strong_hitstop_requested.is_connected(_on_strong_hitstop_requested):
			_hit_feedback.strong_hitstop_requested.connect(_on_strong_hitstop_requested)
	_pause_menu_overlay = get_node_or_null(pause_menu_overlay_path) as Control
	_pause_continue_button = get_node_or_null(pause_menu_continue_button_path) as BaseButton
	_pause_leave_button = get_node_or_null(pause_menu_leave_button_path) as BaseButton
	if _pause_menu_overlay != null:
		_pause_menu_overlay.visible = false
	if _battlefield_root != null:
		_default_battlefield_position = _battlefield_root.position
	if _stage_background != null:
		_default_background_position = _stage_background.position

	_grid_manager = get_node_or_null(grid_manager_path) as BattleGridManager
	_telegraph_layer = get_node_or_null(telegraph_layer_path)
	_battle_skill_fx = get_node_or_null(battle_skill_fx_player_path) as BattleSkillFxPlayer
	_resolve_actor_paths()
	_bind_allies_from_save_party_order()
	_build_monster_map()
	_bind_ui_events()
	_apply_config_to_actors()
	_apply_prebattle_modifiers()
	_apply_stage_weather()
	_apply_stage_background()
	_apply_layout()
	_setup_telegraph_layer()
	_place_allies_to_grid()
	_init_ultimate_meter_caps_from_party()
	_setup_battle_seal()
	_start_wave(0)

func _process(delta: float) -> void:
	if _atb_paused:
		return
	if _battle_hitstop_active:
		return
	if _battle_seal_combat_hold:
		if _is_seal_freeze_combat_enabled():
			return
	var sim_delta: float = delta
	if _battle_seal_combat_hold:
		sim_delta *= clampf(seal_combat_slow_ratio, 0.05, 1.0)
	_tick_ultimate_cooldowns(sim_delta)
	_tick_enemy_ultimate_cooldowns(sim_delta)
	_tick_ally_regeneration(sim_delta)
	_tick_team_atb(_allies, _enemies, sim_delta)
	_tick_team_atb(_enemies, _allies, sim_delta)
	_refresh_enemy_seal_groups()
	_refresh_all_skill_slots()
	_refresh_battle_seal_toggle()
	_check_battle_end()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_toggle_pause_menu(true)

func trigger_player_ultimate(actor_index: int) -> void:
	if actor_index < 0 or actor_index >= _allies.size():
		return
	var caster := _allies[actor_index]
	if caster.is_dead:
		return
	if _ultimate_cooldowns[actor_index] > 0.0:
		return
	caster.play_special()
	var flow_ticket: int = _async_flow_epoch
	await _play_cut_in_and_pause(caster)
	if _async_flow_stale(flow_ticket):
		return
	if not is_processing():
		return
	if not is_instance_valid(caster) or caster.is_dead:
		return
	var active_skill := caster.get_active_skill()
	var targets := _resolve_skill_targets(_enemies, active_skill)
	_execute_skill(caster, targets, active_skill, true)
	var base_cooldown: float = float(active_skill.get("cooldown_sec", 0.0))
	var cd_total: float = base_cooldown * (1.0 - _cooldown_reduction_for_actor(caster))
	_ultimate_cooldowns[actor_index] = cd_total
	if actor_index >= 0 and actor_index < _ultimate_cooldown_max.size():
		_ultimate_cooldown_max[actor_index] = maxf(cd_total, 0.001)
	_refresh_all_skill_slots()

func _resolve_actor_paths() -> void:
	for path in ally_actor_paths:
		var node := get_node_or_null(path)
		if node is PetAnimController:
			_allies.append(node)
	for path in enemy_actor_paths:
		var node := get_node_or_null(path)
		if node is PetAnimController:
			_enemies.append(node)
	_enemy_home_positions.clear()
	for enemy in _enemies:
		_enemy_home_positions.append(enemy.global_position)


func _bind_allies_from_save_party_order() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm == null or not sm.has_method("get_battle_party_order") or not sm.has_method("get_pet_roster"):
		return
	var order: Variant = sm.call("get_battle_party_order")
	var roster: Variant = sm.call("get_pet_roster")
	if not roster is Array:
		return
	var by_id: Dictionary = {}
	for e in roster as Array:
		if e is Dictionary:
			var d: Dictionary = e as Dictionary
			by_id[String(d.get("instance_id", ""))] = d
	var order_ids: Array[String] = []
	if order is PackedStringArray:
		for i in range(order.size()):
			order_ids.append(String(order[i]))
	for slot in range(_allies.size()):
		var ally: PetAnimController = _allies[slot]
		if slot >= order_ids.size():
			ally.pet_instance_id = ""
			continue
		var instance_id: String = order_ids[slot].strip_edges()
		if instance_id.is_empty():
			ally.pet_instance_id = ""
			continue
		var entry: Variant = by_id.get(instance_id, null)
		if entry == null or entry is not Dictionary:
			ally.pet_instance_id = ""
			continue
		var form_id: String = String((entry as Dictionary).get("form_id", ""))
		if form_id.is_empty():
			ally.pet_instance_id = ""
			continue
		var path := "res://data/pets/%s.tres" % form_id
		if not ResourceLoader.exists(path):
			ally.pet_instance_id = ""
			continue
		var pet_res: PetResource = load(path) as PetResource
		if pet_res == null:
			ally.pet_instance_id = ""
			continue
		ally.pet_instance_id = instance_id
		ally.pet_data = pet_res
		ally.reset_from_resource()
		var entry_dict: Dictionary = entry as Dictionary
		var star_lv: int = clampi(int(entry_dict.get("star_level", 1)), 1, 5)
		var pet_lv: int = clampi(int(entry_dict.get("pet_level", 1)), 1, _PetProgression.MAX_PET_LEVEL)
		var scaled: Dictionary = _PetProgression.apply_star_and_level_to_stats(pet_res.base_stats.duplicate(true), star_lv, pet_lv)
		ally.apply_roster_scaled_hp_atk_def(scaled)


func _build_progression_meta_payload() -> Dictionary:
	var ids: Array = []
	for ally in _allies:
		if ally == null:
			continue
		var pid: String = String(ally.pet_instance_id).strip_edges()
		if pid.is_empty():
			continue
		ids.append(pid)
	return {"_kind": "progression_meta", "deployed_instance_ids": ids}

func _build_monster_map() -> void:
	_monster_by_id.clear()
	for monster in monster_library:
		if monster != null:
			_monster_by_id[monster.monster_id] = monster

func _apply_stage_weather() -> void:
	if stage_data == null:
		return

	_current_weather = stage_data.fixed_weather
	if _current_weather == "none":
		_current_weather = _roll_weighted_weather(stage_data.weather_weights)

	if _weather_label != null:
		_weather_label.text = _current_weather

	if _battle_signals != null:
		_battle_signals.emit_signal("battle_weather_applied", stage_data.stage_id, _current_weather)

func _roll_weighted_weather(weights: Dictionary) -> String:
	if weights.is_empty():
		return "none"
	var total_weight := 0.0
	for key in weights.keys():
		total_weight += float(weights[key])
	var cursor := randf() * total_weight
	for weather_key in weights.keys():
		cursor -= float(weights[weather_key])
		if cursor <= 0.0:
			return String(weather_key)
	return String(weights.keys()[0])

func _apply_layout() -> void:
	if battle_config == null:
		return
	if not get_parent() is Control:
		return

	var root_control: Control = get_parent()
	var layout := battle_config.ui_layout
	var top_h = float(layout.get("top_bar_height", 0.0))
	var enemy_h = float(layout.get("enemy_zone_height", 0.0))
	var mid_h = float(layout.get("mid_zone_height", 0.0))
	var ally_h = float(layout.get("ally_zone_height", 0.0))
	var bottom_h = float(layout.get("bottom_bar_height", 0.0))

	var top_bar := root_control.get_node_or_null("BattleHUD/TopBar") as Control
	if top_bar == null:
		top_bar = root_control.get_node_or_null("TopBar") as Control
	var enemy_zone := root_control.get_node_or_null("BattlefieldRoot/EnemyZone") as Control
	var mid_zone := root_control.get_node_or_null("BattlefieldRoot/MidZone") as Control
	var ally_zone := root_control.get_node_or_null("BattlefieldRoot/AllyZone") as Control
	var bottom_bar := root_control.get_node_or_null("BattleHUD/BottomBar") as Control
	if bottom_bar == null:
		bottom_bar = root_control.get_node_or_null("BottomBar") as Control

	if top_bar != null:
		top_bar.position = Vector2(0.0, 0.0)
		top_bar.size = Vector2(root_control.size.x, top_h)
	if enemy_zone != null:
		enemy_zone.position = Vector2(0.0, top_h)
		enemy_zone.size = Vector2(root_control.size.x, enemy_h)
	if mid_zone != null:
		mid_zone.position = Vector2(0.0, top_h + enemy_h)
		mid_zone.size = Vector2(root_control.size.x, mid_h)
	if ally_zone != null:
		ally_zone.position = Vector2(0.0, top_h + enemy_h + mid_h)
		ally_zone.size = Vector2(root_control.size.x, ally_h)
	if bottom_bar != null:
		bottom_bar.position = Vector2(0.0, top_h + enemy_h + mid_h + ally_h)
		bottom_bar.size = Vector2(root_control.size.x, bottom_h)

func _tick_team_atb(team: Array[PetAnimController], opponents: Array[PetAnimController], delta: float) -> void:
	if battle_config == null:
		return
	var atb_max = float(battle_config.atb_settings.get("atb_max", 100.0))
	var fallback_speed = float(battle_config.atb_settings.get("default_speed", 10.0))
	for actor in team:
		if actor.is_dead:
			continue
		# 施法期間保持 ATB 為 0，避免 async windup 中再次觸發
		if actor.is_casting_ultimate:
			actor.atb_value = 0.0
			continue
		var speed: float = max(actor.get_speed(), fallback_speed)
		speed *= _speed_multiplier_for_actor(actor)
		actor.atb_value += speed * delta
		if actor.atb_value >= atb_max:
			var target := _pick_first_alive(opponents)
			if target == null:
				return
			actor.reset_atb()
			if actor.team == "enemy" and _try_enemy_ultimate(actor, opponents):
				continue
			else:
				_execute_basic_attack(actor, target)

func _execute_basic_attack(attacker: PetAnimController, defender: PetAnimController) -> void:
	var attack_data := attacker.get_normal_attack()
	var dash_sec = float(battle_config.projectile_settings.get("travel_time_sec", 0.0))
	attacker.play_attack(defender.global_position, dash_sec)
	var single_target: Array[PetAnimController] = [defender]
	_execute_skill(attacker, single_target, attack_data, false)


## Row 0–2：前排近 Boss（攻 ×0.85、防 ×1.30）；後排（攻 ×1.25、防 ×0.80）；中排不變。僅我方。
func _ally_row_attack_multiplier(ally: PetAnimController) -> float:
	if ally == null or ally.team != "ally":
		return 1.0
	if _grid_manager == null:
		return 1.0
	var idx: int = _grid_manager.cell_of_actor(ally)
	if idx < 0:
		return 1.0
	var row: int = int(floor(float(idx) / 3.0))
	if row == 0:
		return 0.85
	if row == 2:
		return 1.25
	return 1.0


func _ally_row_defense_multiplier(ally: PetAnimController) -> float:
	if ally == null or ally.team != "ally":
		return 1.0
	if _grid_manager == null:
		return 1.0
	var idx: int = _grid_manager.cell_of_actor(ally)
	if idx < 0:
		return 1.0
	var row: int = int(floor(float(idx) / 3.0))
	if row == 0:
		return 1.30
	if row == 2:
		return 0.80
	return 1.0


## 同一欄（直行對準 Boss）每多一隻存活隊友，全員該欄傷害 +15%。
func _ally_column_synergy_damage_multiplier(ally: PetAnimController) -> float:
	if ally == null or ally.team != "ally" or _grid_manager == null:
		return 1.0
	var idx: int = _grid_manager.cell_of_actor(ally)
	if idx < 0:
		return 1.0
	var col: int = idx % 3
	var n: int = 0
	for a in _allies:
		if a == null or a.is_dead:
			continue
		var ai: int = _grid_manager.cell_of_actor(a)
		if ai < 0:
			continue
		if (ai % 3) == col:
			n += 1
	return 1.0 + 0.15 * float(max(n - 1, 0))


func _battle_grid_attack_multiplier(actor: PetAnimController) -> float:
	if actor == null or actor.team != "ally":
		return 1.0
	return _ally_row_attack_multiplier(actor) * _ally_column_synergy_damage_multiplier(actor)


func _battle_grid_defense_multiplier(actor: PetAnimController) -> float:
	return _ally_row_defense_multiplier(actor)


func _execute_skill(attacker: PetAnimController, defenders: Array[PetAnimController], skill_data: Dictionary, is_ultimate: bool) -> void:
	if attacker == null:
		return
	if defenders.is_empty() or skill_data.is_empty():
		return

	var action_type := "basic_attack"
	var skill_id = String(skill_data.get("skill_id", ""))
	var hit_rate: float = float(skill_data.get("hit_rate", battle_config.battle_rules.get("default_hit_rate", 1.0)))
	hit_rate *= _resolve_weather_hit_rate_multiplier()
	hit_rate = clampf(hit_rate, 0.0, 1.0)

	if is_ultimate:
		action_type = "ultimate"
		if attacker.team != "ally" and not attacker.is_casting_ultimate:
			attacker.play_special()
		if _battle_signals != null:
			_battle_signals.emit_signal("ultimate_triggered", attacker.actor_id, skill_id)

	var any_hit: bool = false
	var damage_multiplier = float(skill_data.get("damage_multiplier", skill_data.get("coefficient", 0.0)))
	var weather_mul := _resolve_weather_damage_multiplier(attacker.get_attribute())
	var damage_floor = float(battle_config.battle_rules.get("default_damage_floor", 1.0))
	var knockback_duration = float(battle_config.battle_rules.get("knockback_duration_sec", 0.0))
	var knockback_distance = maxf(float(battle_config.battle_rules.get("knockback_distance", 0.0)), 0.0)
	if _grid_manager != null:
		var cell_cap_frac: float = float(battle_config.battle_rules.get("knockback_max_cell_fraction", 0.2))
		cell_cap_frac = clampf(cell_cap_frac, 0.02, 0.45)
		var cell_px: float = minf(_grid_manager.cell_w, _grid_manager.cell_h)
		knockback_distance = minf(knockback_distance, cell_px * cell_cap_frac)
	var attacker_damage_bonus: float = _damage_bonus_for_actor(attacker)
	var attacker_crit_bonus: float = _crit_bonus_for_actor(attacker)
	var debuff_dict: Dictionary = skill_data.get("debuff", {}) as Dictionary
	var debuff_type: String = String(debuff_dict.get("type", ""))
	var base_debuff_duration = float(debuff_dict.get("duration_sec", 0.0))
	base_debuff_duration *= (1.0 + _cc_extension_for_actor(attacker))
	for defender in defenders:
		if defender == null or defender.is_dead:
			continue
		var effective_hit_rate := hit_rate * (1.0 - _evade_chance_for_actor(defender))
		effective_hit_rate = clampf(effective_hit_rate, 0.0, 1.0)
		if randf() > effective_hit_rate:
			continue
		any_hit = true
		var attribute_mul := _resolve_attribute_multiplier(attacker.get_attribute(), defender.get_attribute())
		var defender_damage_reduction: float = _damage_reduction_for_actor(defender)
		var atk_grid_mul: float = _battle_grid_attack_multiplier(attacker)
		var def_grid_mul: float = _battle_grid_defense_multiplier(defender)
		var result := SkillEffect.calculate_damage(
			attacker,
			defender,
			damage_multiplier,
			damage_floor,
			weather_mul,
			attribute_mul,
			attacker_damage_bonus,
			attacker_crit_bonus,
			defender_damage_reduction,
			atk_grid_mul,
			def_grid_mul
		)
		var damage = float(result.get("damage", 0.0))
		var is_crit = bool(result.get("is_crit", false))

		var defeated := defender.apply_damage(damage)
		SkillEffect.apply_hit_feedback(defender, knockback_distance, knockback_duration)

		if is_crit and _feedback_manager != null:
			_feedback_manager.play_critical_bounce(defender)
		var use_strong_hitstop: bool = is_ultimate or is_crit
		if _hit_feedback != null and _hit_feedback.has_method("play_on_hit"):
			_hit_feedback.call("play_on_hit", defender, damage, is_crit, debuff_type, attacker.get_attribute(), use_strong_hitstop)

		var final_debuff_duration := _resolve_final_debuff_duration_for_target(base_debuff_duration, defender)
		SkillEffect.try_interrupt_cc(attacker, defender, skill_data, final_debuff_duration)
		if defeated:
			_drop_rewards_for_actor(defender)
			if _grid_manager != null:
				_grid_manager.remove_actor(defender)

	if _battle_signals != null:
		var telemetry_action := action_type if any_hit else "%s_miss" % action_type
		_battle_signals.emit_signal("battle_action_performed", attacker.actor_id, telemetry_action, Time.get_ticks_msec() / 1000.0)

func _resolve_weather_damage_multiplier(attribute: String) -> float:
	if battle_config == null:
		return 1.0
	var weather_data: Dictionary = battle_config.weather_modifiers.get(_current_weather, {})
	var key := "%s_damage_mul" % attribute
	return float(weather_data.get(key, 1.0))

func _resolve_final_debuff_duration_for_target(base_duration: float, target: PetAnimController) -> float:
	var resisted_duration: float = base_duration * (1.0 - _status_resist_for_actor(target))
	if target != null and target.pet_data != null and target.pet_data.personality == "stubborn":
		return max(resisted_duration, 0.0)
	if battle_config == null:
		return max(resisted_duration, 0.0)
	var weather_data: Dictionary = battle_config.weather_modifiers.get(_current_weather, {})
	return max(resisted_duration + float(weather_data.get("debuff_duration_add_sec", 0.0)), 0.0)

func _resolve_weather_hit_rate_multiplier() -> float:
	if battle_config == null:
		return 1.0
	var weather_data: Dictionary = battle_config.weather_modifiers.get(_current_weather, {})
	return float(weather_data.get("hit_rate_mul", 1.0))

func _resolve_attribute_multiplier(attacker_attribute: String, defender_attribute: String) -> float:
	if attacker_attribute == defender_attribute:
		return 1.0
	var advantage = float(battle_config.battle_rules.get("attribute_advantage_mul", 1.0))
	var disadvantage = float(battle_config.battle_rules.get("attribute_disadvantage_mul", 1.0))
	if _is_attribute_advantage(attacker_attribute, defender_attribute):
		return advantage
	if _is_attribute_advantage(defender_attribute, attacker_attribute):
		return disadvantage
	return 1.0

func _is_attribute_advantage(a: String, b: String) -> bool:
	return (a == "fire" and b == "wood") or (a == "wood" and b == "water") or (a == "water" and b == "fire")

func _play_cut_in_and_pause(caster: PetAnimController) -> void:
	if battle_config == null:
		return

	var flow_ticket: int = _async_flow_epoch
	var pause_sec = float(battle_config.ultimate_settings.get("pause_sec", 0.0))
	var slide_sec = float(battle_config.ultimate_settings.get("cut_in_slide_sec", 0.0))
	var spell_sec: float = _estimate_ally_spell_duration(caster)
	var cut_in_duration = max(slide_sec + spell_sec, 0.0)
	var remaining_pause: float = pause_sec
	var caster_focus_prev_scale: Vector2 = Vector2.ONE
	var caster_prev_z_index: int = 0
	var caster_prev_z_rel: bool = true

	_atb_paused = true
	_set_actor_process_mode(Node.PROCESS_MODE_DISABLED)
	if is_instance_valid(caster):
		caster.process_mode = Node.PROCESS_MODE_INHERIT
		caster_prev_z_index = caster.z_index
		caster_prev_z_rel = caster.z_as_relative
		caster.z_as_relative = false
		caster.z_index = 120
		if caster.animated_sprite != null:
			caster_focus_prev_scale = caster.animated_sprite.scale
			var focus_tw := create_tween()
			focus_tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			var focus_mul: float = maxf(cutin_focus_scale_mul, 1.0)
			var focus_up_sec: float = maxf(cutin_focus_scale_up_sec, 0.01)
			focus_tw.tween_property(caster.animated_sprite, "scale", caster_focus_prev_scale * focus_mul, focus_up_sec)

	if _cut_in_panel != null:
		_cut_in_panel.visible = true
		_cut_in_panel.modulate.a = 0.0
		var tween := create_tween()
		tween.tween_property(_cut_in_panel, "modulate:a", 1.0, slide_sec)
		var fade_out_sec: float = maxf(spell_sec * maxf(cutin_overlay_fade_out_mul, 0.05), cutin_overlay_fade_out_min_sec)
		tween.tween_property(_cut_in_panel, "modulate:a", 0.0, fade_out_sec)
		await tween.finished
		if _async_flow_stale(flow_ticket):
			_finish_cutin_focus(caster, caster_prev_z_rel, caster_prev_z_index)
			_end_cutin_pause_state()
			return
		if not is_inside_tree():
			_finish_cutin_focus(caster, caster_prev_z_rel, caster_prev_z_index)
			_end_cutin_pause_state()
			return
		_cut_in_panel.visible = false
		remaining_pause = max(pause_sec - cut_in_duration, 0.0)
	await _await_caster_spell_finish(caster, max(spell_sec + maxf(cutin_spell_wait_extra_sec, 0.0), pause_sec), flow_ticket)
	if remaining_pause > 0.0:
		await get_tree().create_timer(remaining_pause, true, false, true).timeout
		if _async_flow_stale(flow_ticket):
			_finish_cutin_focus(caster, caster_prev_z_rel, caster_prev_z_index)
			_end_cutin_pause_state()
			return
		if not is_inside_tree():
			_finish_cutin_focus(caster, caster_prev_z_rel, caster_prev_z_index)
			_end_cutin_pause_state()
			return
	if _async_flow_stale(flow_ticket):
		_finish_cutin_focus(caster, caster_prev_z_rel, caster_prev_z_index)
		_end_cutin_pause_state()
		return
	if not is_inside_tree():
		_finish_cutin_focus(caster, caster_prev_z_rel, caster_prev_z_index)
		_end_cutin_pause_state()
		return
	_finish_cutin_focus(caster, caster_prev_z_rel, caster_prev_z_index)
	_end_cutin_pause_state()


func _estimate_ally_spell_duration(caster: PetAnimController) -> float:
	if caster == null:
		return 0.3
	var anim_name: String = caster.get_ultimate_animation_name()
	var spr: AnimatedSprite2D = caster.animated_sprite
	if spr != null and spr.sprite_frames != null and not anim_name.is_empty() and spr.sprite_frames.has_animation(anim_name):
		var frames: int = spr.sprite_frames.get_frame_count(anim_name)
		var fps: float = spr.sprite_frames.get_animation_speed(anim_name)
		if frames > 0 and fps > 0.0:
			return maxf(float(frames) / fps, 0.24)
	return maxf(float(battle_config.animation_settings.get("fallback_motion_sec", 0.3)), 0.24)


func _await_caster_spell_finish(caster: PetAnimController, max_wait_sec: float, flow_ticket: int) -> void:
	var waited: float = 0.0
	var step: float = 0.03
	while waited < max_wait_sec:
		if _async_flow_stale(flow_ticket):
			return
		if not is_inside_tree():
			return
		if not is_instance_valid(caster):
			return
		if caster.is_dead or not caster.is_casting_ultimate:
			return
		await get_tree().create_timer(step, true, false, true).timeout
		waited += step
	if is_instance_valid(caster):
		caster.is_casting_ultimate = false


func _finish_cutin_focus(caster: PetAnimController, prev_z_rel: bool, prev_z_index: int) -> void:
	if not is_instance_valid(caster):
		return
	caster.z_as_relative = prev_z_rel
	caster.z_index = prev_z_index
	if caster.animated_sprite != null:
		var restore_tw := create_tween()
		restore_tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		restore_tw.tween_property(caster.animated_sprite, "scale", Vector2.ONE, maxf(cutin_focus_restore_sec, 0.01))


func _end_cutin_pause_state() -> void:
	if not _battle_hitstop_active:
		_set_actor_process_mode(Node.PROCESS_MODE_INHERIT)
		_set_battlefield_process_mode(Node.PROCESS_MODE_INHERIT)
	_atb_paused = false


func _on_strong_hitstop_requested(duration_sec: float) -> void:
	_start_local_hitstop(duration_sec)


func _start_local_hitstop(duration_sec: float) -> void:
	if duration_sec <= 0.0:
		return
	_battle_hitstop_ticket += 1
	var ticket: int = _battle_hitstop_ticket
	_battle_hitstop_active = true
	_set_actor_process_mode(Node.PROCESS_MODE_DISABLED)
	_set_battlefield_process_mode(Node.PROCESS_MODE_DISABLED)
	await get_tree().create_timer(duration_sec, true, true, true).timeout
	if ticket != _battle_hitstop_ticket:
		return
	_battle_hitstop_active = false
	if _atb_paused or _battle_seal_combat_hold or _manual_pause_menu_open:
		return
	_set_actor_process_mode(Node.PROCESS_MODE_INHERIT)
	_set_battlefield_process_mode(Node.PROCESS_MODE_INHERIT)


func _cancel_local_hitstop() -> void:
	_battle_hitstop_ticket += 1
	_battle_hitstop_active = false

func _play_wave_transition(wave_index: int) -> void:
	if _wave_label != null:
		_wave_label.text = "WAVE %d" % (wave_index + 1)
	if _wave_overlay == null:
		return
	_wave_overlay.visible = true
	_wave_overlay.modulate.a = 0.0
	var slide_sec: float = 0.24
	var hold_sec: float = 0.18
	var peak_alpha: float = 0.92
	if battle_config != null:
		slide_sec = maxf(float(battle_config.ultimate_settings.get("cut_in_slide_sec", slide_sec)), 0.08)
		hold_sec = maxf(float(battle_config.ultimate_settings.get("cut_in_hold_sec", hold_sec)) * 0.5, 0.12)
	var tween := create_tween()
	tween.tween_property(_wave_overlay, "modulate:a", peak_alpha, slide_sec)
	tween.tween_interval(hold_sec)
	tween.tween_property(_wave_overlay, "modulate:a", 0.0, slide_sec)
	tween.finished.connect(func() -> void:
		_wave_overlay.visible = false
	)

func _set_actor_process_mode(mode: Node.ProcessMode) -> void:
	for actor in _allies:
		actor.process_mode = mode
	for actor in _enemies:
		actor.process_mode = mode


func _set_battlefield_process_mode(mode: Node.ProcessMode) -> void:
	if _battlefield_root != null:
		_battlefield_root.process_mode = mode

func _pick_first_alive(team: Array[PetAnimController]) -> PetAnimController:
	for actor in team:
		if not actor.is_dead:
			return actor
	return null

func _check_battle_end() -> void:
	if _is_waiting_for_ritual_finish:
		return
	var ally_alive := _pick_first_alive(_allies) != null
	var enemy_alive := _pick_first_alive(_enemies) != null
	if ally_alive and enemy_alive:
		return
	if ally_alive and not enemy_alive and _try_advance_wave():
		return

	set_process(false)
	_invalidate_battle_async_flows()
	if _signal_bus != null and stage_data != null:
		if ally_alive:
			var rewards: Array = _resolve_stage_rewards_payload()
			rewards.append(_build_progression_meta_payload())
			if has_node("/root/StageSignals"):
				get_node("/root/StageSignals").emit_signal(
					"stage_cleared",
					stage_data.stage_id,
					stage_data.clear_star_on_clear,
					rewards
				)
		else:
			if has_node("/root/StageSignals"):
				get_node("/root/StageSignals").emit_signal("stage_failed", stage_data.stage_id)
		_signal_bus.emit_signal("save_requested", _pending_save_reason)

func _force_exit_as_failed() -> void:
	if not is_processing():
		return
	_invalidate_battle_async_flows()
	set_process(false)
	if _signal_bus != null and stage_data != null:
		if has_node("/root/StageSignals"):
			get_node("/root/StageSignals").emit_signal("stage_failed", stage_data.stage_id)
		_signal_bus.emit_signal("save_requested", "battle_manual_exit")

func _drop_rewards_for_actor(defender: PetAnimController) -> void:
	if stage_data == null or _feedback_manager == null:
		return
	for entry in stage_data.drop_table:
		var chance = float(entry.get("chance", 0.0))
		if randf() <= chance:
			var item_id = String(entry.get("item_id", ""))
			var min_amount = int(entry.get("min", 1))
			var max_amount = int(entry.get("max", min_amount))
			var amount := randi_range(min_amount, max_amount)
			_feedback_manager.spawn_and_magnet_loot(defender.global_position, item_id, amount, stage_data.stage_id)

func _collect_battle_skill_slots(node: Node, found: Array[BattleSkillSlot]) -> void:
	for c in node.get_children():
		if c is BattleSkillSlot:
			found.append(c as BattleSkillSlot)
		_collect_battle_skill_slots(c, found)


func _bind_ui_events() -> void:
	if _exit_button != null and not _exit_button.pressed.is_connected(_on_exit_button_pressed):
		_exit_button.pressed.connect(_on_exit_button_pressed)
	if _pause_continue_button != null and not _pause_continue_button.pressed.is_connected(_on_pause_continue_pressed):
		_pause_continue_button.pressed.connect(_on_pause_continue_pressed)
	if _pause_leave_button != null and not _pause_leave_button.pressed.is_connected(_on_pause_leave_pressed):
		_pause_leave_button.pressed.connect(_on_pause_leave_pressed)
	var root := get_parent()
	var hud_root: Node = root.get_node_or_null("BattleHUD")
	var skill_row: Node = root.get_node_or_null("SkillHudPack/SkillHudRoot")
	if skill_row == null and hud_root != null:
		skill_row = hud_root
	if skill_row == null:
		skill_row = root.get_node_or_null("BottomBar/SkillSlotsRow")
	if skill_row == null:
		skill_row = root
	_skill_slots.clear()
	var found: Array[BattleSkillSlot] = []
	_collect_battle_skill_slots(skill_row, found)
	found.sort_custom(func(a: BattleSkillSlot, b: BattleSkillSlot) -> bool: return a.ui_slot_index < b.ui_slot_index)
	for slot in found:
		_skill_slots.append(slot)
	_refresh_all_skill_slots()

func _on_exit_button_pressed() -> void:
	if _exit_feedback_running:
		return
	if _exit_button == null:
		_toggle_pause_menu(true)
		return
	_exit_feedback_running = true
	var btn: BaseButton = _exit_button
	if btn is Control:
		var c: Control = btn as Control
		c.pivot_offset = c.size * 0.5
	var tw: Tween = create_tween()
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(btn, "scale", Vector2(0.88, 1.12), 0.06)
	tw.tween_property(btn, "scale", Vector2(1.04, 0.96), 0.07)
	tw.tween_property(btn, "scale", Vector2.ONE, 0.1)
	tw.finished.connect(func() -> void:
		_exit_feedback_running = false
		_toggle_pause_menu(true)
	)


func _on_pause_continue_pressed() -> void:
	_toggle_pause_menu(false)


func _on_pause_leave_pressed() -> void:
	_toggle_pause_menu(false)
	_exit_to_world_map()


func _toggle_pause_menu(show: bool) -> void:
	if _pause_menu_overlay == null:
		if show:
			_exit_to_world_map()
		return
	_manual_pause_menu_open = show
	_pause_menu_overlay.visible = show
	if show:
		_atb_paused = true
		_set_actor_process_mode(Node.PROCESS_MODE_DISABLED)
		_set_battlefield_process_mode(Node.PROCESS_MODE_DISABLED)
	else:
		if not _battle_seal_combat_hold and not _battle_hitstop_active:
			_set_actor_process_mode(Node.PROCESS_MODE_INHERIT)
			_set_battlefield_process_mode(Node.PROCESS_MODE_INHERIT)
			_atb_paused = false
		elif not _battle_seal_combat_hold:
			_atb_paused = false

func _apply_config_to_actors() -> void:
	for actor in _allies:
		actor.battle_config = battle_config
		actor.reset_from_resource()
	for actor in _enemies:
		actor.battle_config = battle_config
		actor.reset_from_resource()

func _apply_prebattle_modifiers() -> void:
	_selected_prebattle_items = _resolve_prebattle_item_loadout()
	_ally_prebattle_modifiers.clear()
	_ally_regen_state.clear()
	_party_seal_capture_rate_flat = 0.0
	if _selected_prebattle_items.is_empty():
		_buff_system = null
		return
	var buff_script: Script = load(_BUFF_SYSTEM_SCRIPT_PATH) as Script
	_buff_system = buff_script.new() as BuffSystem if buff_script != null else null
	if _buff_system == null:
		return
	for ally in _allies:
		if ally == null or ally.pet_data == null or ally.is_dead:
			continue
		var modifiers: Dictionary = _buff_system.calculate_prebattle_modifiers(_selected_prebattle_items, ally.pet_data.personality)
		_ally_prebattle_modifiers[ally.actor_id] = modifiers
		_party_seal_capture_rate_flat = maxf(
			_party_seal_capture_rate_flat,
			float(modifiers.get("seal_capture_rate_flat", 0.0))
		)
		_apply_prebattle_max_hp_modifier(ally, modifiers)
		_setup_regen_state_for_actor(ally, modifiers)
	_show_prebattle_prompt()

func _resolve_prebattle_item_loadout() -> PackedStringArray:
	var out := PackedStringArray()
	var sm := get_node_or_null("/root/SaveManager")
	if sm == null or not sm.has_method("get_battle_elixir_loadout"):
		return out
	var raw: Variant = sm.call("get_battle_elixir_loadout")
	var candidate_ids := PackedStringArray()
	if raw is PackedStringArray:
		for i in range(raw.size()):
			candidate_ids.append(String(raw[i]).strip_edges())
	elif raw is Array:
		for i in range((raw as Array).size()):
			candidate_ids.append(String((raw as Array)[i]).strip_edges())
	var seen: Dictionary = {}
	for item_id in candidate_ids:
		var id := item_id.strip_edges()
		if id.is_empty() or seen.has(id):
			continue
		var item_res: ItemResource = ItemDataHelper.load_item_by_id(id)
		if item_res == null:
			continue
		var is_elixir: bool = item_res.tags.has("elixir") or item_res.tags.has("dessert") or item_res.usable_in_battle
		if not is_elixir:
			continue
		var owned: int = int(sm.call("get_inventory_item", id)) if sm.has_method("get_inventory_item") else 0
		if owned <= 0:
			continue
		out.append(id)
		seen[id] = true
		if out.size() >= 2:
			break
	return out

func _get_ally_modifier(actor: PetAnimController, key: String) -> float:
	if actor == null:
		return 0.0
	if actor.team != "ally":
		return 0.0
	if not _ally_prebattle_modifiers.has(actor.actor_id):
		return 0.0
	var d: Dictionary = _ally_prebattle_modifiers[actor.actor_id] as Dictionary
	return float(d.get(key, 0.0))

func _combined_all_stats(actor: PetAnimController) -> float:
	return _get_ally_modifier(actor, "all_stats_pct")

func _damage_bonus_for_actor(actor: PetAnimController) -> float:
	return _get_ally_modifier(actor, "damage_pct") + _combined_all_stats(actor)

func _crit_bonus_for_actor(actor: PetAnimController) -> float:
	return _get_ally_modifier(actor, "crit_rate_flat")

func _damage_reduction_for_actor(actor: PetAnimController) -> float:
	return clampf(_get_ally_modifier(actor, "damage_reduction_pct") + _combined_all_stats(actor), 0.0, 0.95)

func _cooldown_reduction_for_actor(actor: PetAnimController) -> float:
	return clampf(_get_ally_modifier(actor, "cooldown_reduction_pct"), 0.0, 0.9)

func _speed_multiplier_for_actor(actor: PetAnimController) -> float:
	var bonus := _get_ally_modifier(actor, "atk_speed_pct") + _combined_all_stats(actor)
	return max(0.2, 1.0 + bonus)

func _evade_chance_for_actor(actor: PetAnimController) -> float:
	return clampf(_get_ally_modifier(actor, "evade_chance_pct"), 0.0, 0.95)

func _cc_extension_for_actor(actor: PetAnimController) -> float:
	return clampf(_get_ally_modifier(actor, "cc_duration_pct"), 0.0, 2.0)

func _status_resist_for_actor(actor: PetAnimController) -> float:
	return clampf(_get_ally_modifier(actor, "status_resist_pct"), 0.0, 0.95)

func _apply_prebattle_max_hp_modifier(actor: PetAnimController, modifiers: Dictionary) -> void:
	if actor == null:
		return
	var hp_bonus: float = clampf(float(modifiers.get("hp_max_pct", 0.0)) + float(modifiers.get("all_stats_pct", 0.0)), 0.0, 3.0)
	if hp_bonus <= 0.0:
		return
	var old_max: float = max(actor.max_hp, 1.0)
	var ratio: float = clampf(actor.current_hp / old_max, 0.0, 1.0)
	actor.max_hp = old_max * (1.0 + hp_bonus)
	actor.current_hp = actor.max_hp * ratio

func _setup_regen_state_for_actor(actor: PetAnimController, modifiers: Dictionary) -> void:
	if actor == null:
		return
	var regen_pct := clampf(
		float(modifiers.get("regen_pct_per_sec", 0.0)) + float(modifiers.get("party_regen_pct_per_sec", 0.0)),
		0.0,
		0.5
	)
	var regen_duration: float = max(float(modifiers.get("regen_duration_sec", 0.0)), 0.0)
	if regen_pct <= 0.0 or regen_duration <= 0.0:
		return
	_ally_regen_state[actor.actor_id] = {
		"remaining_sec": regen_duration,
		"regen_pct_per_sec": regen_pct
	}

func _tick_ally_regeneration(delta: float) -> void:
	if _ally_regen_state.is_empty():
		return
	for ally in _allies:
		if ally == null or ally.is_dead:
			continue
		if not _ally_regen_state.has(ally.actor_id):
			continue
		var state: Dictionary = _ally_regen_state[ally.actor_id] as Dictionary
		var remaining: float = float(state.get("remaining_sec", 0.0))
		if remaining <= 0.0:
			continue
		var regen_pct: float = float(state.get("regen_pct_per_sec", 0.0))
		if regen_pct > 0.0:
			var heal: float = ally.max_hp * regen_pct * delta
			ally.current_hp = min(ally.current_hp + heal, ally.max_hp)
		state["remaining_sec"] = max(remaining - delta, 0.0)
		_ally_regen_state[ally.actor_id] = state

func _show_prebattle_prompt() -> void:
	if _opening_prompt_label == null or _selected_prebattle_items.is_empty():
		return
	var names: PackedStringArray = PackedStringArray()
	for item_id in _selected_prebattle_items:
		var item_res: ItemResource = ItemDataHelper.load_item_by_id(item_id)
		if item_res != null and not item_res.display_name.is_empty():
			names.append(item_res.display_name)
		else:
			names.append(item_id)
	_opening_prompt_label.text = "戰前甜點：%s" % "、".join(names)
	_opening_prompt_label.visible = true
	_opening_prompt_label.modulate.a = 1.0
	var tw: Tween = create_tween()
	tw.tween_interval(2.0)
	tw.tween_property(_opening_prompt_label, "modulate:a", 0.0, 0.35)
	tw.finished.connect(func() -> void:
		_opening_prompt_label.visible = false
	)

func _start_wave(wave_index: int) -> void:
	if stage_data == null:
		return
	if wave_index < 0 or wave_index >= stage_data.waves.size():
		return
	_current_wave_index = wave_index
	# 清除上一波殘留的電報警示
	_telegraphed_cell_idx = -1
	if _telegraph_layer != null and _telegraph_layer.has_method("clear_all"):
		_telegraph_layer.call("clear_all")
	var bgm: Node = get_node_or_null("/root/BgmManager")
	if bgm != null and bgm.has_method("on_battle_wave_changed"):
		bgm.call("on_battle_wave_changed", stage_data.stage_id, wave_index, stage_data.waves.size())
	_atb_paused = true
	_set_actor_process_mode(Node.PROCESS_MODE_DISABLED)
	_play_wave_transition(wave_index)
	var wave_data: Dictionary = stage_data.waves[wave_index]
	var monster_entries: Array = _expand_wave_monsters(wave_data.get("monsters", []))

	for enemy_index in range(_enemies.size()):
		if enemy_index >= monster_entries.size():
			_enemies[enemy_index].set_alive_state(false)
			continue
		var monster_id = String(monster_entries[enemy_index].get("monster_id", ""))
		if _monster_by_id.has(monster_id):
			var monster_resource: MonsterResource = _monster_by_id[monster_id]
			_enemies[enemy_index].setup_with_monster(monster_resource)
			_place_enemy_for_entry(enemy_index)
			_ensure_battle_sealing_component(_enemies[enemy_index])
			_enemy_ultimate_cooldowns[_enemies[enemy_index].actor_id] = float(_get_enemy_ultimate_skill(_enemies[enemy_index]).get("cooldown_sec", 0.0))
		else:
			_enemies[enemy_index].set_alive_state(false)

	for ally in _allies:
		ally.reset_atb()
	var resume_delay: float = _play_wave_entry_animation(wave_index)
	if resume_delay <= 0.0:
		_set_actor_process_mode(Node.PROCESS_MODE_INHERIT)
		_atb_paused = false
	else:
		var timer := get_tree().create_timer(resume_delay, true, false, false)
		timer.timeout.connect(func() -> void:
			_set_actor_process_mode(Node.PROCESS_MODE_INHERIT)
			_atb_paused = false
		)

func _try_advance_wave() -> bool:
	if stage_data == null:
		return false
	var next_wave := _current_wave_index + 1
	if next_wave >= stage_data.waves.size():
		return false
	_start_wave(next_wave)
	return true

func _tick_ultimate_cooldowns(delta: float) -> void:
	for index in range(_ultimate_cooldowns.size()):
		_ultimate_cooldowns[index] = max(_ultimate_cooldowns[index] - delta, 0.0)


func _refresh_all_skill_slots() -> void:
	for slot in _skill_slots:
		if slot != null:
			slot.refresh_from_manager(self)
	_sync_ally_skill_ready_visuals()


func _init_ultimate_meter_caps_from_party() -> void:
	for i in range(_ultimate_cooldown_max.size()):
		_ultimate_cooldown_max[i] = 0.0
		_ultimate_cooldowns[i] = 0.0
	for i in range(mini(_allies.size(), _ultimate_cooldown_max.size())):
		var ally: PetAnimController = _allies[i]
		if ally == null or ally.pet_data == null:
			continue
		var sk: Dictionary = ally.get_active_skill()
		var base_cd: float = float(sk.get("cooldown_sec", 0.0))
		var cap: float = base_cd * (1.0 - _cooldown_reduction_for_actor(ally))
		_ultimate_cooldown_max[i] = maxf(cap, 0.001)


func _sync_ally_skill_ready_visuals() -> void:
	for i in range(_allies.size()):
		var ally: PetAnimController = _allies[i]
		if ally == null:
			continue
		if ally.is_dead or ally.pet_data == null:
			ally.set_skill_ready_visual(false)
			continue
		var cd_ok: bool = i < _ultimate_cooldowns.size() and _ultimate_cooldowns[i] <= 0.001
		ally.set_skill_ready_visual(cd_ok and not ally.is_casting_ultimate)


## 底部技能 UI 槽 0=左 1=中 2=右 → 對應 _allies 索引；-1 表示此槽不顯示
func get_ally_index_for_skill_ui(ui_slot: int) -> int:
	if ui_slot < 0 or ui_slot > 2:
		return -1
	var filled: Array[int] = []
	for i in range(_allies.size()):
		if _ally_slot_has_pet(i):
			filled.append(i)
	var n: int = filled.size()
	if n <= 0:
		return -1
	if n == 1:
		return filled[0] if ui_slot == 1 else -1
	if n == 2:
		if ui_slot == 0:
			return filled[0]
		if ui_slot == 1:
			return filled[1]
		return -1
	if ui_slot < n:
		return filled[ui_slot]
	return -1


func _ally_slot_has_pet(ally_idx: int) -> bool:
	if ally_idx < 0 or ally_idx >= _allies.size():
		return false
	var a: PetAnimController = _allies[ally_idx]
	if a == null or a.is_dead:
		return false
	return a.pet_data != null


func get_ally_actor(index: int) -> PetAnimController:
	if index < 0 or index >= _allies.size():
		return null
	return _allies[index]


func get_ultimate_cooldown_for_ally(ally_index: int) -> float:
	if ally_index < 0 or ally_index >= _ultimate_cooldowns.size():
		return 0.0
	return _ultimate_cooldowns[ally_index]


func get_ultimate_cooldown_max_for_ally(ally_index: int) -> float:
	if ally_index < 0 or ally_index >= _ultimate_cooldown_max.size():
		return 0.0
	return _ultimate_cooldown_max[ally_index]

func _tick_enemy_ultimate_cooldowns(delta: float) -> void:
	for enemy in _enemies:
		if enemy.is_dead:
			continue
		if not _enemy_ultimate_cooldowns.has(enemy.actor_id):
			continue
		var remain := float(_enemy_ultimate_cooldowns[enemy.actor_id]) - delta
		_enemy_ultimate_cooldowns[enemy.actor_id] = max(remain, 0.0)

func _try_enemy_ultimate(enemy: PetAnimController, opponents: Array[PetAnimController]) -> bool:
	# 已在施法中則略過，防止 async windup 期間重複觸發
	if enemy.is_casting_ultimate:
		return false
	var skill := _get_enemy_ultimate_skill(enemy)
	if skill.is_empty():
		return false
	var cooldown = float(_enemy_ultimate_cooldowns.get(enemy.actor_id, 0.0))
	if cooldown > 0.0:
		return false
	_enemy_ultimate_cooldowns[enemy.actor_id] = float(skill.get("cooldown_sec", 0.0))
	_play_enemy_ultimate(enemy, opponents, skill)
	return true

func _play_enemy_ultimate(enemy: PetAnimController, opponents: Array[PetAnimController], skill: Dictionary) -> void:
	var flow_ticket: int = _async_flow_epoch
	var windup_sec: float = float(skill.get("windup_sec", 0.0))
	var has_windup: bool = windup_sec > 0.0
	var targeting: String = String(skill.get("targeting", "single")).to_lower()

	enemy.is_casting_ultimate = true

	# 格位電報型：預先選格並顯示警示
	if targeting == "grid_cell" and _grid_manager != null:
		var occupied := _grid_manager.get_occupied_cells_by(_allies)
		if occupied.is_empty():
			enemy.is_casting_ultimate = false
			return
		_telegraphed_cell_idx = occupied[randi() % occupied.size()]
		if _telegraph_layer != null and _telegraph_layer.has_method("show_warning"):
			_telegraph_layer.call("show_warning", _telegraphed_cell_idx, windup_sec)

	if has_windup:
		enemy.play_special()

	# Boss 立繪插隊（只對 is_boss=true 的怪物）
	if enemy.monster_data != null and enemy.monster_data.is_boss:
		await _play_cut_in_and_pause(enemy)
		if _async_flow_stale(flow_ticket):
			_telegraphed_cell_idx = -1
			return
		if not is_processing():
			_telegraphed_cell_idx = -1
			return

	if has_windup:
		await get_tree().create_timer(windup_sec, true, false, false).timeout
		if _async_flow_stale(flow_ticket):
			_telegraphed_cell_idx = -1
			return
		if not is_processing():
			_telegraphed_cell_idx = -1
			return

	if not is_instance_valid(enemy) or enemy.is_dead or not enemy.is_casting_ultimate:
		_telegraphed_cell_idx = -1
		return

	# 清除電報視覺（Telegraph Layer 的 timer 也會清，這裡提前強制清）
	if _telegraph_layer != null and _telegraph_layer.has_method("clear_warning"):
		_telegraph_layer.call("clear_warning", _telegraphed_cell_idx)

	var targets := _resolve_skill_targets(opponents, skill)
	_execute_skill(enemy, targets, skill, true)
	enemy.is_casting_ultimate = false
	_telegraphed_cell_idx = -1

func _resolve_skill_targets(opponents: Array[PetAnimController], skill_data: Dictionary) -> Array[PetAnimController]:
	var alive_targets := _collect_alive_targets(opponents)
	if alive_targets.is_empty():
		var empty_targets: Array[PetAnimController] = []
		return empty_targets
	var targeting: String = String(skill_data.get("targeting", "single")).to_lower()
	match targeting:
		"all", "aoe", "area":
			return alive_targets
		"double":
			var double_targets: Array[PetAnimController] = []
			double_targets.append(alive_targets[0])
			if alive_targets.size() > 1:
				double_targets.append(alive_targets[1])
			return double_targets
		"grid_cell":
			# 查詢電報格的當前占用者（玩家成功走位則為空，免傷）
			var grid_targets: Array[PetAnimController] = []
			if _grid_manager != null and _telegraphed_cell_idx >= 0:
				var occupant: Variant = _grid_manager.actor_in_cell(_telegraphed_cell_idx)
				if occupant != null and occupant is PetAnimController:
					var occ := occupant as PetAnimController
					if not occ.is_dead:
						grid_targets.append(occ)
			return grid_targets
		_:
			var single_target: Array[PetAnimController] = [alive_targets[0]]
			return single_target

func _collect_alive_targets(opponents: Array[PetAnimController]) -> Array[PetAnimController]:
	var alive: Array[PetAnimController] = []
	for actor in opponents:
		if actor != null and not actor.is_dead:
			alive.append(actor)
	return alive

func _get_enemy_ultimate_skill(enemy: PetAnimController) -> Dictionary:
	if enemy.monster_data == null:
		return {}
	for skill in enemy.monster_data.skills:
		var tags: Array = skill.get("tags", [])
		if tags.has("ultimate"):
			return skill
	return {}

func _get_weather_display_name(weather: String) -> String:
	match weather:
		"sunny":
			return "晴天"
		"rainy":
			return "暴雨"
		"night":
			return "夜晚"
		"foggy":
			return "霧天"
		_:
			return "平穩"

func _apply_stage_background() -> void:
	if _stage_background == null:
		return
	if not _stage_background is TextureRect:
		return
	var tex_path: String = ""
	if stage_data != null and not stage_data.background_path.is_empty():
		tex_path = String(stage_data.background_path)
	elif ResourceLoader.exists(DEFAULT_BATTLE_BG):
		tex_path = DEFAULT_BATTLE_BG
	if tex_path.is_empty():
		return
	var tex_res: Resource = load(tex_path)
	if tex_res is Texture2D:
		(_stage_background as TextureRect).texture = tex_res as Texture2D

func _place_enemy_for_entry(enemy_index: int) -> void:
	if enemy_index < 0 or enemy_index >= _enemies.size():
		return
	if enemy_index >= _enemy_home_positions.size():
		return
	var entry_offset = float(battle_config.transition_settings.get("enemy_entry_offset_x", 0.0))
	var home := _enemy_home_positions[enemy_index]
	_enemies[enemy_index].set_home_position(home + Vector2(entry_offset, 0.0))

func _expand_wave_monsters(raw_entries: Array) -> Array:
	# 單體 Boss 戰節奏：每波只取一隻怪，置中出場。
	for entry in raw_entries:
		if entry is not Dictionary:
			continue
		var monster_id = String(entry.get("monster_id", ""))
		if monster_id.is_empty():
			continue
		return [{"monster_id": monster_id}]
	return []

func _play_wave_entry_animation(wave_index: int) -> float:
	var transition_in: float = 0.16
	var transition_hold: float = 0.08
	var transition_out: float = 0.16
	var fade_duration: float = 0.35
	if battle_config != null:
		transition_in = maxf(float(battle_config.ultimate_settings.get("cut_in_slide_sec", transition_in)), 0.08)
		transition_hold = maxf(float(battle_config.ultimate_settings.get("cut_in_hold_sec", transition_hold)) * 0.2, 0.06)
		transition_out = transition_in
		fade_duration = maxf(float(battle_config.transition_settings.get("enemy_entry_duration_sec", fade_duration)), 0.18)
	var transition_total: float = transition_in + transition_hold + transition_out
	if wave_index == 0:
		var first_total: float = _play_party_fade_in(fade_duration)
		var first_drop: float = _play_enemy_drop_and_fade()
		return maxf(transition_total, maxf(first_total, first_drop))
	var enemy_total: float = _play_enemy_drop_and_fade()
	return maxf(transition_total, enemy_total)


func _play_party_fade_in(duration: float) -> float:
	for ally in _allies:
		if ally == null or ally.is_dead:
			continue
		ally.modulate.a = 0.0
		var tw_a := create_tween()
		tw_a.tween_property(ally, "modulate:a", 1.0, duration)
	for enemy in _enemies:
		if enemy == null or enemy.is_dead:
			continue
		enemy.modulate.a = 0.0
		var tw_e := create_tween()
		tw_e.tween_property(enemy, "modulate:a", 1.0, duration)
	return duration


func _play_enemy_fade_in(duration: float) -> float:
	for enemy in _enemies:
		if enemy == null or enemy.is_dead:
			continue
		enemy.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(enemy, "modulate:a", 1.0, duration)
	return duration


func _play_enemy_drop_and_fade() -> float:
	var drop_height: float = 180.0
	var drop_duration: float = 0.30
	var shake_duration: float = 0.14
	for idx in range(_enemies.size()):
		if idx >= _enemy_home_positions.size():
			continue
		var enemy: PetAnimController = _enemies[idx]
		if enemy == null or enemy.is_dead:
			continue
		var home: Vector2 = _enemy_home_positions[idx]
		var spawn: Vector2 = home + Vector2(0.0, -drop_height)
		enemy.global_position = spawn
		enemy.modulate.a = 0.0
		var tw := create_tween()
		tw.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.set_parallel(true)
		tw.tween_property(enemy, "global_position", home, drop_duration)
		tw.tween_property(enemy, "modulate:a", 1.0, drop_duration * 0.9)
		tw.finished.connect(func() -> void:
			enemy.set_home_position(home)
		)
	_play_battlefield_shake(shake_duration, drop_duration * 0.6)
	return drop_duration + shake_duration


func _play_battlefield_shake(duration: float, delay: float = 0.0) -> void:
	if _battlefield_root == null:
		return
	var base: Vector2 = _default_battlefield_position
	var tw := create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_property(_battlefield_root, "position", base + Vector2(-6.0, 0.0), duration * 0.25)
	tw.tween_property(_battlefield_root, "position", base + Vector2(6.0, 0.0), duration * 0.25)
	tw.tween_property(_battlefield_root, "position", base + Vector2(-3.0, 0.0), duration * 0.25)
	tw.tween_property(_battlefield_root, "position", base, duration * 0.25)


func _exit_to_world_map() -> void:
	_invalidate_battle_async_flows()
	set_process(false)
	if _signal_bus != null:
		_signal_bus.emit_signal("save_requested", "battle_manual_exit")
	get_tree().change_scene_to_file(WORLD_MAP_SCENE_PATH)


func get_ally_actors() -> Array:
	return _allies


func get_enemy_actors() -> Array:
	return _enemies


## BattleDragController 用：查詢 actor 在 _allies 裡的索引
func get_ally_index(actor: PetAnimController) -> int:
	return _allies.find(actor)


## BattleDragController 用：判斷某個 ally 的大招是否可觸發
func can_trigger_ultimate(actor_index: int) -> bool:
	if actor_index < 0 or actor_index >= _allies.size():
		return false
	var actor := _allies[actor_index]
	if actor == null or actor.is_dead:
		return false
	return _ultimate_cooldowns[actor_index] <= 0.0


# ── Grid / Telegraph 初始化輔助 ──────────────────────────

func _setup_telegraph_layer() -> void:
	if _telegraph_layer == null or not _telegraph_layer.has_method("setup"):
		return
	if _grid_manager == null:
		return
	_telegraph_layer.call(
		"setup",
		_grid_manager.get_all_cell_positions(),
		_grid_manager.get_cell_size()
	)


func get_battle_skill_fx_player() -> BattleSkillFxPlayer:
	return _battle_skill_fx


func _place_allies_to_grid() -> void:
	if _grid_manager == null:
		return
	# 初始將三隻寵物放入底排（row2）：cell 6/7/8
	var initial_cells: Array[int] = [6, 7, 8]
	for i in range(mini(_allies.size(), initial_cells.size())):
		if _allies[i] != null and not _allies[i].is_dead:
			_grid_manager.register_actor(_allies[i], initial_cells[i])


func get_weather_hud_line() -> String:
	var head: String = _get_weather_display_name(_current_weather)
	var segments: PackedStringArray = PackedStringArray()
	segments.append(head)
	for ally in _allies:
		if ally == null or ally.pet_data == null:
			continue
		var mul: float = _resolve_weather_damage_multiplier(ally.pet_data.attribute)
		var pct: int = int(round((mul - 1.0) * 100.0))
		if pct != 0:
			segments.append("%s %+d%%" % [ally.pet_data.display_name, pct])
	if segments.size() == 1:
		return "%s　無屬性傷害加減" % head
	return "　".join(segments)


func _resolve_stage_rewards_payload() -> Array:
	if stage_data == null:
		return []
	if not has_node("/root/DropResolver"):
		return []
	var dr: Node = get_node("/root/DropResolver")
	if not dr.has_method("resolve_stage_rewards"):
		return []
	var raw: Variant = dr.call("resolve_stage_rewards", stage_data.stage_id, 1)
	if raw is Array:
		return raw as Array
	return []


func get_party_seal_capture_rate_bonus() -> float:
	return _party_seal_capture_rate_flat


func notify_battle_seal_ritual(active: bool) -> void:
	_battle_seal_combat_hold = active
	if active:
		if _is_seal_freeze_combat_enabled():
			_set_actor_process_mode(Node.PROCESS_MODE_DISABLED)
			_set_battlefield_process_mode(Node.PROCESS_MODE_DISABLED)
		for ally in _allies:
			if ally == null or ally.is_dead or ally.pet_data == null:
				continue
			ally.force_interrupt()
			ally.play_idle()
	else:
		Engine.time_scale = 1.0
		if not _manual_pause_menu_open and not _battle_hitstop_active:
			_atb_paused = false
		_set_actor_process_mode(Node.PROCESS_MODE_INHERIT)
		_set_battlefield_process_mode(Node.PROCESS_MODE_INHERIT)


func can_player_start_battle_seal() -> bool:
	if _battle_seal_combat_hold:
		return false
	return _find_sealable_enemy() != null


## 供 `BattleDragController` 等使用：封印儀式進行中勿攔截棋盤拖曳／點擊輸入。
func is_battle_seal_ritual_blocking_input() -> bool:
	if _battle_seal_manager == null:
		return false
	## RESULT 僅等待戰鬥結算，不應再擋棋盤／一般 UI（否則長壓提示與儀式層會卡死）。
	return _battle_seal_manager.is_seal_blocking_player_input()


func _find_sealable_enemy() -> PetAnimController:
	for enemy in _enemies:
		if enemy == null or enemy.is_dead or enemy.monster_data == null:
			continue
		var md: MonsterResource = enemy.monster_data
		if not md.sealable:
			continue
		if _is_seal_ignore_hp_threshold_enabled():
			return enemy
		if enemy.max_hp <= 0.0:
			continue
		var ratio := enemy.current_hp / enemy.max_hp
		if ratio <= md.seal_hp_threshold:
			return enemy
	return null


func _refresh_enemy_seal_groups() -> void:
	for enemy in _enemies:
		if enemy == null:
			continue
		enemy.remove_from_group("battle_sealable")
		if enemy.is_dead or enemy.monster_data == null or not enemy.monster_data.sealable:
			continue
		if _is_seal_ignore_hp_threshold_enabled():
			enemy.add_to_group("battle_sealable")
			continue
		if enemy.max_hp <= 0.0:
			continue
		var ratio := enemy.current_hp / enemy.max_hp
		if ratio <= enemy.monster_data.seal_hp_threshold:
			enemy.add_to_group("battle_sealable")


func _is_seal_ignore_hp_threshold_enabled() -> bool:
	return seal_test_mode_enabled and seal_test_ignore_hp_threshold


func _is_seal_force_success_enabled() -> bool:
	return seal_test_mode_enabled and seal_test_force_success


func _is_seal_freeze_combat_enabled() -> bool:
	return seal_test_mode_enabled and seal_test_freeze_combat


func _is_seal_instant_drawing_enabled() -> bool:
	return seal_test_mode_enabled and seal_test_instant_drawing


func get_seal_pick_radius_override() -> float:
	if not seal_test_mode_enabled:
		return -1.0
	return seal_test_pick_radius_override


func should_force_seal_success() -> bool:
	return _is_seal_force_success_enabled()


func should_start_seal_drawing_instantly() -> bool:
	return _is_seal_instant_drawing_enabled()


func _setup_battle_seal() -> void:
	for ally in _allies:
		if ally != null:
			ally.add_to_group("battle_ally_party")
	_battle_seal_manager = get_node_or_null(battle_seal_manager_path) as BattleSealManager
	if _battle_seal_manager != null:
		_battle_seal_manager.battle_manager = self
	_seal_toggle = get_node_or_null(battle_seal_toggle_path) as BaseButton
	if _seal_toggle != null:
		if _seal_toggle is Button:
			(_seal_toggle as Button).toggle_mode = true
		if not _seal_toggle.toggled.is_connected(_on_seal_toggle_toggled):
			_seal_toggle.toggled.connect(_on_seal_toggle_toggled)
	if _battle_seal_manager != null and not _battle_seal_manager.seal_button_reset_requested.is_connected(
		_on_seal_button_reset_ui
	):
		_battle_seal_manager.seal_button_reset_requested.connect(_on_seal_button_reset_ui)


func _refresh_battle_seal_toggle() -> void:
	if _seal_toggle == null or _battle_seal_manager == null:
		return
	var ritual := _battle_seal_manager.is_seal_ritual_active()
	var can := can_player_start_battle_seal()
	_seal_toggle.disabled = (not ritual) and not can


func _on_seal_toggle_toggled(pressed_on: bool) -> void:
	if _battle_seal_manager == null:
		return
	if pressed_on:
		_battle_seal_manager.request_start_seal()
	else:
		_battle_seal_manager.request_toggle_off()


func _on_seal_button_reset_ui() -> void:
	if _seal_toggle is Button:
		(_seal_toggle as Button).set_pressed_no_signal(false)


func on_battle_seal_resolve(success: bool, enemy: PetAnimController) -> void:
	if success and is_instance_valid(enemy):
		_is_waiting_for_ritual_finish = true
		if _grid_manager != null:
			_grid_manager.remove_actor(enemy)
		_grant_captured_pet_from_enemy(enemy)
		if _feedback_manager != null and _feedback_manager.has_method("spawn_seal_capture_orb"):
			_feedback_manager.call("spawn_seal_capture_orb", enemy.global_position)
		_play_brief_seal_success_shake()
		_play_allies_seal_success_anim()
		await _await_seal_success_celebration()
		_is_waiting_for_ritual_finish = false
	_terminate_seal_mode()
	_refresh_enemy_seal_groups()
	if success and _pick_first_alive(_allies) != null and _pick_first_alive(_enemies) == null:
		_try_advance_wave()


func _terminate_seal_mode() -> void:
	if _battle_seal_manager != null:
		_battle_seal_manager.end_ritual_overlay_and_idle()
	notify_battle_seal_ritual(false)
	if _seal_toggle != null:
		_seal_toggle.set_pressed_no_signal(false)
	if _battle_seal_manager != null:
		_battle_seal_manager.request_toggle_off()


func _play_brief_seal_success_shake() -> void:
	_play_battlefield_shake(0.1, 0.0)


func _estimate_actor_animation_duration(actor: PetAnimController, anim: StringName) -> float:
	if actor == null:
		return 0.0
	var spr: AnimatedSprite2D = actor.animated_sprite
	if spr == null or spr.sprite_frames == null or not spr.sprite_frames.has_animation(anim):
		return 0.0
	var n: int = spr.sprite_frames.get_frame_count(anim)
	var fps: float = spr.sprite_frames.get_animation_speed(anim)
	if n <= 0 or fps <= 0.0:
		return 0.6
	return maxf(float(n) / fps, 0.12)


const SEAL_SUCCESS_MIN_CELEBRATION_SEC := 0.95


func _await_seal_success_celebration() -> void:
	var max_sec := 0.0
	for ally in _allies:
		if ally == null or ally.is_dead or ally.pet_data == null:
			continue
		var spr: AnimatedSprite2D = ally.animated_sprite
		if spr == null or spr.sprite_frames == null or not spr.sprite_frames.has_animation(&"happy"):
			continue
		max_sec = maxf(max_sec, _estimate_actor_animation_duration(ally, &"happy"))
	var wait_sec := maxf(max_sec + 0.06, SEAL_SUCCESS_MIN_CELEBRATION_SEC)
	await get_tree().create_timer(wait_sec, true, false, true).timeout


func _grant_captured_pet_from_enemy(enemy: PetAnimController) -> void:
	var md: MonsterResource = enemy.monster_data
	if md == null:
		push_error("[Seal Error] 怪物數據缺失")
		return
	var path := String(md.capture_pet_resource_path).strip_edges()
	print("[Seal Debug] 嘗試讀取寵物路徑: ", path)
	if path.is_empty() or not ResourceLoader.exists(path):
		push_error("[Seal Error] 資源路徑無效或不存在於硬碟: " + path)
		return
	var pet_res = load(path) as PetResource
	if pet_res == null:
		push_error("[Seal Error] 無法讀取 PetResource (檔案損毀或類型錯誤)")
		return
	var sm := get_node_or_null("/root/SaveManager")
	if sm == null:
		push_error("[Seal Error] 找不到 SaveManager AutoLoad 節點")
		return
	if not sm.has_method("upsert_pet_entry"):
		push_error("[Seal Error] SaveManager 缺少 upsert_pet_entry")
		return
	var instance_id := "pet_%d_%05d" % [Time.get_unix_time_from_system(), randi() % 100000]
	var essence_id := String(pet_res.star_essence_item_id).strip_edges()
	sm.call("upsert_pet_entry", instance_id, pet_res.pet_id, 1, essence_id)
	if sm.has_method("save_now"):
		sm.call("save_now", "battle_seal_capture")
		print("[Seal Success] 寵物 %s 已入庫並存檔" % pet_res.pet_id)


func _play_allies_seal_success_anim() -> void:
	for ally in _allies:
		if ally == null or ally.is_dead or ally.pet_data == null:
			continue
		var spr: AnimatedSprite2D = ally.animated_sprite
		if spr != null and spr.sprite_frames != null and spr.sprite_frames.has_animation(&"happy"):
			spr.play(&"happy")
		else:
			ally.play_idle()


func _ensure_battle_sealing_component(enemy: PetAnimController) -> void:
	if enemy == null or enemy.team != "enemy":
		return
	var ex := enemy.get_node_or_null("BattleSealingComponent")
	if ex != null:
		enemy.remove_child(ex)
		ex.queue_free()
	var comp := BattleSealingComponent.new()
	comp.name = "BattleSealingComponent"
	enemy.add_child(comp)
