extends Node2D
class_name PetAnimController
## 動畫圖檔來源（執行期）：
## - 盟友：`pet_data.sprite_frames_path` → `load()` 成 `SpriteFrames`，在 `_ready` 的 `reset_from_resource()` 內指派給子節點 `AnimatedSprite2D`。
## - 敵人：`monster_data.sprite_frames_path` 同上。
## 編輯器預覽：請在場景裡直接給 `AnimatedSprite2D.sprite_frames`（與上述 .tres 相同即可），執行時仍會被程式覆寫為 Resource 路徑指向的檔案。

const _IdleState := preload("res://scripts/battle/states/pet_actor_idle_anim_state.gd")
const _AttackState := preload("res://scripts/battle/states/pet_actor_attack_anim_state.gd")
const _HitState := preload("res://scripts/battle/states/pet_actor_hit_anim_state.gd")
const _DeathState := preload("res://scripts/battle/states/pet_actor_death_anim_state.gd")
const _SpecialState := preload("res://scripts/battle/states/pet_actor_special_anim_state.gd")
const _SkillReadyAura := preload("res://scripts/battle/SkillReadyAura.gd")

@export_enum("ally", "enemy") var team: String = "ally"
@export var pet_data: PetResource
@export var monster_data: MonsterResource
@export var battle_config: BattleConfigResource
@export var max_hp_override: float = 0.0

@onready var animated_sprite: AnimatedSprite2D = _resolve_animated_sprite()
@onready var _local_hp_bar: TextureProgressBar = _resolve_bar(["LocalUI/HpBar", "LocalUI/Hp", "HpBar"])
@onready var _local_atb_bar: TextureProgressBar = _resolve_bar(["LocalUI/AtbBar", "LocalUI/ATB", "AtbBar"])
@onready var _hit_pivot: Node2D = _resolve_hit_pivot()

var actor_id: String = ""
## 對應存檔 roster 的 instance_id（出戰綁定／結算經驗用）
var pet_instance_id: String = ""
var is_dead: bool = false
var max_hp: float = 1.0
var current_hp: float = 1.0
var atb_value: float = 0.0
var is_casting_ultimate: bool = false

var _origin_position: Vector2
## 出戰寵物依存檔星／等級套用 `PetProgression.apply_star_and_level_to_stats` 後的 HP／攻／防（其餘仍讀 Resource）
var _roster_scaled_hp_atk_def: Dictionary = {}

var _idle_state: RefCounted
var _attack_state: RefCounted
var _hit_state: RefCounted
var _death_state: RefCounted
var _special_state: RefCounted
var _current_state: RefCounted

var _pending_attack_target: Vector2 = Vector2.ZERO
var _pending_dash_sec: float = 0.0
var _pending_knockback_distance: float = 0.0
var _pending_knockback_duration_sec: float = 0.0
var _motion_tween: Tween
var _skill_ready_visual: bool = false
var _skill_present_tween: Tween
var _skill_present_tween_running: bool = false
var _skill_ready_aura: SkillReadyAura


func _ready() -> void:
	_origin_position = global_position
	_ensure_skill_ready_aura()
	_init_anim_states()
	reset_from_resource()


func _init_anim_states() -> void:
	if _idle_state != null:
		return
	_idle_state = _IdleState.new(self) as RefCounted
	_attack_state = _AttackState.new(self) as RefCounted
	_hit_state = _HitState.new(self) as RefCounted
	_death_state = _DeathState.new(self) as RefCounted
	_special_state = _SpecialState.new(self) as RefCounted
	_current_state = null


func reset_from_resource() -> void:
	_roster_scaled_hp_atk_def.clear()
	show()
	process_mode = Node.PROCESS_MODE_INHERIT
	is_dead = false
	is_casting_ultimate = false
	atb_value = 0.0
	_skill_ready_visual = false
	_skill_present_tween_running = false
	if _skill_present_tween != null and _skill_present_tween.is_valid():
		_skill_present_tween.kill()
	_skill_present_tween = null
	# 視覺屬性重置（封印 Tween／物件池復用時避免殘留 rotation／scale／modulate）
	self.rotation = 0.0
	self.scale = Vector2.ONE
	self.modulate = Color.WHITE
	self.visible = true
	if animated_sprite != null:
		animated_sprite.rotation = 0.0
		animated_sprite.scale = Vector2.ONE
		animated_sprite.modulate = Color.WHITE
		animated_sprite.position = Vector2.ZERO
		animated_sprite.skew = 0.0
	var visual_root: Node = get_node_or_null("VisualRoot")
	if visual_root is Node2D:
		var vr := visual_root as Node2D
		vr.rotation = 0.0
		vr.scale = Vector2.ONE
		vr.modulate = Color.WHITE
	if _skill_ready_aura != null:
		_skill_ready_aura.set_active(false)
	_apply_sprite_frames_from_resource()
	_init_actor_from_resource()
	_update_local_ui()
	_change_state(_idle_state)


func _apply_sprite_frames_from_resource() -> void:
	if animated_sprite == null:
		return
	var sprite_path := ""
	if pet_data != null:
		sprite_path = pet_data.sprite_frames_path
	elif monster_data != null:
		sprite_path = monster_data.sprite_frames_path

	if sprite_path.is_empty():
		return

	var frames: Resource = load(sprite_path)
	if frames is SpriteFrames:
		animated_sprite.sprite_frames = frames as SpriteFrames


func _init_actor_from_resource() -> void:
	var hp_value := 1.0
	if pet_data != null:
		actor_id = pet_data.pet_id
		hp_value = float(pet_data.base_stats.get("hp", 1))
	elif monster_data != null:
		actor_id = monster_data.monster_id
		hp_value = float(monster_data.base_stats.get("hp", 1))
	else:
		actor_id = name

	max_hp = max(max_hp_override, hp_value)
	current_hp = max_hp


func apply_roster_scaled_hp_atk_def(stats: Dictionary) -> void:
	if stats.is_empty() or pet_data == null:
		return
	_roster_scaled_hp_atk_def = {
		"hp": int(stats.get("hp", 0)),
		"atk": int(stats.get("atk", 0)),
		"def": int(stats.get("def", 0))
	}
	max_hp = max(max_hp_override, float(_roster_scaled_hp_atk_def.get("hp", max_hp)))
	current_hp = max_hp
	_update_local_ui()


func get_attribute() -> String:
	if pet_data != null:
		return pet_data.attribute
	if monster_data != null:
		return monster_data.attribute
	return "neutral"


func get_speed() -> float:
	if pet_data != null:
		return float(pet_data.base_stats.get("speed", 0))
	if monster_data != null:
		return float(monster_data.base_stats.get("speed", 0))
	return 0.0


func get_attack() -> float:
	if pet_data != null and not _roster_scaled_hp_atk_def.is_empty():
		return float(_roster_scaled_hp_atk_def.get("atk", pet_data.base_stats.get("atk", 0)))
	if pet_data != null:
		return float(pet_data.base_stats.get("atk", 0))
	if monster_data != null:
		return float(monster_data.base_stats.get("atk", 0))
	return 0.0


func get_defense() -> float:
	if pet_data != null and not _roster_scaled_hp_atk_def.is_empty():
		return float(_roster_scaled_hp_atk_def.get("def", pet_data.base_stats.get("def", 0)))
	if pet_data != null:
		return float(pet_data.base_stats.get("def", 0))
	if monster_data != null:
		return float(monster_data.base_stats.get("def", 0))
	return 0.0


func get_crit_rate() -> float:
	if pet_data != null:
		return float(pet_data.base_stats.get("crit_rate", 0.0))
	if monster_data != null:
		return float(monster_data.base_stats.get("crit_rate", 0.0))
	return 0.0


func get_crit_damage() -> float:
	if pet_data != null:
		return float(pet_data.base_stats.get("crit_damage", 1.5))
	if monster_data != null:
		return float(monster_data.base_stats.get("crit_damage", 1.5))
	return 1.5


func get_active_skill() -> Dictionary:
	if pet_data != null:
		return pet_data.skill_active
	if monster_data != null and not monster_data.skills.is_empty():
		return monster_data.skills[0]
	return {}


func get_normal_attack() -> Dictionary:
	if pet_data != null:
		return pet_data.normal_attack
	if monster_data != null and not monster_data.skills.is_empty():
		for skill in monster_data.skills:
			if skill is not Dictionary:
				continue
			var tags: Array = (skill as Dictionary).get("tags", [])
			if not tags.has("ultimate"):
				return skill as Dictionary
		if monster_data.skills[0] is Dictionary:
			return monster_data.skills[0] as Dictionary
	return {}


func play_idle() -> void:
	if is_dead:
		return
	_change_state(_idle_state)


func play_attack(target_position: Vector2, dash_duration_sec: float) -> void:
	if is_dead:
		return
	_pending_attack_target = target_position
	_pending_dash_sec = dash_duration_sec
	_change_state(_attack_state)


func play_special() -> void:
	is_casting_ultimate = true
	if not get_ultimate_animation_name().is_empty():
		_change_state(_special_state)
	else:
		_pending_attack_target = global_position
		_pending_dash_sec = get_animation_setting_float("fallback_motion_sec")
		_change_state(_attack_state)


func get_ultimate_animation_name() -> String:
	if has_animation_for_actor("skill"):
		return "skill"
	if has_animation_for_actor("special"):
		return "special"
	return ""


func set_skill_ready_visual(active: bool) -> void:
	_skill_ready_visual = active
	_apply_skill_ready_aura()
	_apply_skill_ready_sprite_scale()


func _apply_skill_ready_sprite_scale() -> void:
	if animated_sprite == null:
		return
	if _skill_present_tween_running:
		return
	var s := 1.08 if _skill_ready_visual else 1.0
	animated_sprite.scale = Vector2(s, s)


func _ensure_skill_ready_aura() -> void:
	if _skill_ready_aura != null:
		return
	var aura := get_node_or_null("SkillReadyAura")
	if aura is SkillReadyAura:
		_skill_ready_aura = aura as SkillReadyAura
		return
	_skill_ready_aura = _SkillReadyAura.new() as SkillReadyAura
	_skill_ready_aura.name = "SkillReadyAura"
	add_child(_skill_ready_aura)
	move_child(_skill_ready_aura, 0)


func _apply_skill_ready_aura() -> void:
	if _skill_ready_aura == null:
		return
	var should_show: bool = _skill_ready_visual and not is_dead and pet_data != null
	_skill_ready_aura.set_active(should_show)


func play_ultimate_tap_feedback() -> void:
	if animated_sprite == null:
		return
	if _skill_present_tween != null and _skill_present_tween.is_valid():
		_skill_present_tween.kill()
	var spr := animated_sprite
	var peak := maxf(spr.scale.x, 1.0) * 1.22
	_skill_present_tween_running = true
	var tw := create_tween()
	_skill_present_tween = tw
	tw.tween_property(spr, "scale", Vector2(peak, peak), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(spr, "scale", Vector2.ONE, 0.18)
	tw.finished.connect(func() -> void:
		_skill_present_tween_running = false
		_skill_present_tween = null
		_apply_skill_ready_sprite_scale()
	)


func play_hit(knockback_distance: float, knockback_duration_sec: float) -> void:
	if is_dead:
		return
	_pending_knockback_distance = knockback_distance
	_pending_knockback_duration_sec = knockback_duration_sec
	_change_state(_hit_state)


func apply_damage(amount: float) -> bool:
	current_hp = max(current_hp - amount, 0.0)
	_update_local_ui()
	if current_hp <= 0.0:
		is_dead = true
		_apply_skill_ready_aura()
		_change_state(_death_state)
		return true
	return false


func reset_atb() -> void:
	atb_value = 0.0
	_update_local_ui()


func force_interrupt() -> void:
	is_casting_ultimate = false
	atb_value = 0.0
	_skill_present_tween_running = false
	if _skill_present_tween != null and _skill_present_tween.is_valid():
		_skill_present_tween.kill()
	_skill_present_tween = null
	_apply_skill_ready_sprite_scale()
	if is_dead:
		return
	_change_state(_idle_state)


func setup_with_monster(monster: MonsterResource) -> void:
	monster_data = monster
	pet_data = null
	reset_from_resource()


func set_alive_state(alive: bool) -> void:
	is_dead = not alive
	visible = alive
	_apply_skill_ready_aura()
	if alive:
		process_mode = Node.PROCESS_MODE_INHERIT
		_update_local_ui()
		_change_state(_idle_state)


func set_home_position(world_position: Vector2) -> void:
	global_position = world_position
	_origin_position = world_position


## 只更新攻擊動作的返回原點，不改變當前視覺位置（拖曳 snap 分兩階段時使用）
func update_origin(world_position: Vector2) -> void:
	_origin_position = world_position


func has_animation_for_actor(anim_name: String) -> bool:
	return animated_sprite != null and animated_sprite.sprite_frames != null and animated_sprite.sprite_frames.has_animation(anim_name)


func get_animation_setting_float(key: String) -> float:
	if battle_config == null:
		return 0.0
	return float(battle_config.animation_settings.get(key, 0.0))


func get_origin_position() -> Vector2:
	return _origin_position


func consume_pending_attack_target() -> Vector2:
	return _pending_attack_target


func consume_pending_dash_sec() -> float:
	return _pending_dash_sec


func consume_pending_knockback_distance() -> float:
	return _pending_knockback_distance


func consume_pending_knockback_duration() -> float:
	return _pending_knockback_duration_sec


func create_motion_tween() -> Tween:
	_cancel_motion_tween()
	_motion_tween = create_tween()
	return _motion_tween


func run_melee_attack_motion(_target_position: Vector2, dash_duration_sec: float) -> void:
	# 改為原地攻擊：不位移本體，只用時序控制何時回到 idle。
	# target_position 仍保留參數以維持呼叫端相容。
	_schedule_attack_motion_finish(maxf(dash_duration_sec * 2.0, 0.06))


func run_ranged_attack_motion(recoil_duration_sec: float) -> void:
	# 改為原地攻擊：不做後座位移。
	_schedule_attack_motion_finish(maxf(recoil_duration_sec * 2.0, 0.06))


func _schedule_attack_motion_finish(duration: float) -> void:
	var tw: Tween = create_motion_tween()
	tw.tween_interval(maxf(duration, 0.02))
	tw.finished.connect(Callable(self, "on_attack_motion_finished"))


func on_attack_motion_finished() -> void:
	if _current_state != _attack_state:
		return
	_change_state(_idle_state)


func on_hit_motion_finished() -> void:
	if _current_state != _hit_state:
		return
	_change_state(_idle_state)


func on_special_animation_finished() -> void:
	if _current_state != _special_state:
		return
	is_casting_ultimate = false
	_change_state(_idle_state)


## 封印成功收尾：不播死亡動畫，直接移出戰鬥顯示。
func mark_removed_by_seal_capture() -> void:
	for c in get_children():
		if c is Node and (c as Node).name == "MagicCircle":
			(c as Node).queue_free()
	is_dead = true
	visible = false
	atb_value = 0.0
	set_deferred("process_mode", Node.PROCESS_MODE_DISABLED)
	for child in get_children():
		if child is Timer:
			(child as Timer).stop()


func _change_state(next: RefCounted) -> void:
	if next == null:
		return
	# 允許連續進入攻擊／受擊以重啟 Tween；其餘狀態重複則略過避免無限遞迴。
	if _current_state == next and next != _attack_state and next != _hit_state:
		return
	_cancel_motion_tween()
	var prev: RefCounted = _current_state
	# 受擊位移的 Tween 被大招／強制 idle 等打斷時，本體會卡在格外；離開受擊狀態一律回到格心。
	if prev == _hit_state:
		global_position = _origin_position
	if prev != null:
		prev.call("exit", next)
	_current_state = next
	_current_state.call("enter", prev)


func _cancel_motion_tween() -> void:
	if _motion_tween != null:
		if _motion_tween.is_valid():
			_motion_tween.kill()
		_motion_tween = null


func get_hit_point_global() -> Vector2:
	if _hit_pivot != null:
		return _hit_pivot.global_position
	return global_position


func set_local_hp_ratio(ratio: float) -> void:
	if _local_hp_bar == null:
		return
	_local_hp_bar.max_value = 1.0
	_local_hp_bar.value = clampf(ratio, 0.0, 1.0)


func set_local_atb_ratio(ratio: float) -> void:
	if _local_atb_bar == null:
		return
	_local_atb_bar.max_value = 1.0
	_local_atb_bar.value = clampf(ratio, 0.0, 1.0)


func _update_local_ui() -> void:
	if _local_hp_bar != null:
		var hp_ratio: float = 0.0
		if max_hp > 0.0:
			hp_ratio = current_hp / max_hp
		set_local_hp_ratio(hp_ratio)
	if _local_atb_bar != null and battle_config != null:
		var atb_max: float = float(battle_config.atb_settings.get("atb_max", 100.0))
		if atb_max > 0.0:
			set_local_atb_ratio(atb_value / atb_max)


func _resolve_animated_sprite() -> AnimatedSprite2D:
	var direct: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if direct != null:
		return direct
	return get_node_or_null("VisualRoot/AnimatedSprite2D") as AnimatedSprite2D


func _resolve_hit_pivot() -> Node2D:
	var pivot: Node2D = get_node_or_null("HitPivot") as Node2D
	if pivot != null:
		return pivot
	return get_node_or_null("VisualRoot/HitPivot") as Node2D


func _resolve_bar(candidates: Array[String]) -> TextureProgressBar:
	for path in candidates:
		var n: Node = get_node_or_null(path)
		if n is TextureProgressBar:
			return n as TextureProgressBar
	return null
