extends Node2D
## 執行期由 `BattleManager._ensure_battle_sealing_component` 掛到敵方 `PetAnimController` 下（節點名 `BattleSealingComponent`）。
## 法陣圖檔：`res://assets/battle_seal/seal_UI/magic_circle`（循環）、`magic_circle_success`（成功一次性動畫名稱）。
class_name BattleSealingComponent

const SEAL_WEAK_THRESHOLD := 0.3
const SEAL_WEAK_SPEED_BONUS := 2.0

const DIR_MAGIC_CIRCLE := "res://assets/battle_seal/seal_UI/magic_circle"
const DIR_MAGIC_CIRCLE_SUCCESS := "res://assets/battle_seal/seal_UI/magic_circle_success"

const ANIM_IDLE := &"idle"
const ANIM_SUCCESS := &"magic_circle_success"
const ANIM_BROKE := &"broke"

@export var base_seal_time: float = 2.5
@export var decay_rate: float = 0.8
@export var max_seal_dist: float = 2000.0
@export var idle_max_time: float = 5.0
## 法陣在敵方 `AnimatedSprite2D` 本地座標中的偏移（腳下）。
@export var magic_circle_local_offset: Vector2 = Vector2(0.0, 85.0)

var current_progress: float = 0.0
var current_idle_timer: float = 0.0
var is_active: bool = false
var struggle_time: float = 0.0

@onready var enemy: PetAnimController = get_parent() as PetAnimController
var magic_circle: AnimatedSprite2D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1
	_ensure_magic_circle()
	if magic_circle != null:
		magic_circle.hide()
	var mgr := get_tree().get_first_node_in_group(BattleSealManager.GROUP_NAME)
	if mgr != null and mgr.has_signal("seal_button_reset_requested"):
		if not mgr.seal_button_reset_requested.is_connected(_on_seal_button_reset):
			mgr.seal_button_reset_requested.connect(_on_seal_button_reset)


func _ensure_magic_circle() -> void:
	magic_circle = get_node_or_null("MagicCircle") as AnimatedSprite2D
	if magic_circle == null and enemy != null:
		magic_circle = enemy.get_node_or_null("MagicCircle") as AnimatedSprite2D
	if magic_circle != null:
		return
	magic_circle = AnimatedSprite2D.new()
	magic_circle.name = "MagicCircle"
	magic_circle.centered = true
	magic_circle.sprite_frames = _build_magic_circle_frames()
	if magic_circle.sprite_frames != null and magic_circle.sprite_frames.has_animation(ANIM_IDLE):
		magic_circle.animation = ANIM_IDLE
	var spr: AnimatedSprite2D = enemy.animated_sprite
	if spr != null:
		spr.add_child(magic_circle)
		magic_circle.position = magic_circle_local_offset
		## 畫在精靈貼圖底下（腳下法陣），避免壓在怪物身上遮臉。
		magic_circle.z_as_relative = true
		magic_circle.z_index = -8
	else:
		add_child(magic_circle)
		magic_circle.position = magic_circle_local_offset
		magic_circle.z_as_relative = false
		magic_circle.z_index = 12
	magic_circle.scale = Vector2(2.0, 2.0)


func _build_magic_circle_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	_append_sorted_png_anim(sf, ANIM_IDLE, DIR_MAGIC_CIRCLE, true, 6.0)
	_append_sorted_png_anim(sf, ANIM_SUCCESS, DIR_MAGIC_CIRCLE_SUCCESS, false, 5.0)
	var broke_src: StringName = ANIM_IDLE
	if not sf.has_animation(ANIM_IDLE) or sf.get_frame_count(ANIM_IDLE) <= 0:
		broke_src = ANIM_SUCCESS
	if sf.has_animation(broke_src) and sf.get_frame_count(broke_src) > 0:
		sf.add_animation(ANIM_BROKE)
		sf.set_animation_speed(ANIM_BROKE, 5.0)
		sf.set_animation_loop(ANIM_BROKE, false)
		var nfr := mini(3, sf.get_frame_count(broke_src))
		for i in nfr:
			sf.add_frame(ANIM_BROKE, sf.get_frame_texture(broke_src, i))
	return sf


func _append_sorted_png_anim(sf: SpriteFrames, anim: StringName, dir_path: String, loop: bool, fps: float) -> void:
	var names: Array[String] = _safe_sorted_png_names(dir_path)
	if names.is_empty():
		push_warning("BattleSealingComponent: 找不到法陣圖目錄 %s" % dir_path)
		return
	sf.add_animation(anim)
	sf.set_animation_speed(anim, fps)
	sf.set_animation_loop(anim, loop)
	for n in names:
		var tex: Texture2D = load("%s/%s" % [dir_path, n]) as Texture2D
		if tex != null:
			sf.add_frame(anim, tex)


func _safe_sorted_png_names(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var abs_dir: String = ProjectSettings.globalize_path(dir_path)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return out
	var files: PackedStringArray = DirAccess.get_files_at(dir_path)
	for f in files:
		var file_name: String = String(f)
		if file_name.ends_with(".png") and not file_name.ends_with(".import"):
			out.append(file_name)
	out.sort()
	return out


func start_struggle() -> void:
	is_active = true
	current_progress = 0.0
	struggle_time = 0.0
	current_idle_timer = idle_max_time
	enemy.force_interrupt()
	if magic_circle == null:
		_ensure_magic_circle()
	if magic_circle != null:
		if magic_circle.sprite_frames != null and magic_circle.sprite_frames.has_animation(ANIM_IDLE):
			magic_circle.animation = ANIM_IDLE
		magic_circle.show()
		magic_circle.play(ANIM_IDLE)
		magic_circle.modulate.a = 0.0
		magic_circle.scale = Vector2(0.5, 0.5)
		var t := create_tween().set_parallel(true)
		t.tween_property(magic_circle, "modulate:a", 1.0, 0.2)
		t.tween_property(magic_circle, "scale", Vector2(2.0, 2.0), 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		## 不等待 tween 播完才跑進度／提示，避免與大劍落地銜接「卡住感」。
		call_deferred("_emit_long_press_hint")


func _emit_long_press_hint() -> void:
	var mgr := get_tree().get_first_node_in_group(BattleSealManager.GROUP_NAME)
	if mgr != null and mgr.has_method("emit_seal_hint_deferred"):
		mgr.call_deferred("emit_seal_hint_deferred", "長壓幫助封印!!")


func _process(delta: float) -> void:
	if not is_active:
		return
	var mgr: Node = get_tree().get_first_node_in_group(BattleSealManager.GROUP_NAME)
	if mgr == null:
		return
	var is_pressing: bool = bool(mgr.get("is_pressing_target"))

	var dist := enemy.global_position.distance_to(_ally_anchor_world())
	if dist > max_seal_dist:
		await _on_fail_exit()
		return

	if not is_pressing:
		current_idle_timer -= delta
		if current_idle_timer <= 0.0:
			await _on_fail_exit()
			return
	else:
		current_idle_timer = idle_max_time

	if is_pressing:
		var seal_speed_mult := 1.0
		var hp_pct := 1.0
		if enemy.max_hp > 0.0:
			hp_pct = clampf(enemy.current_hp / enemy.max_hp, 0.0, 1.0)
		if hp_pct <= SEAL_WEAK_THRESHOLD:
			seal_speed_mult = SEAL_WEAK_SPEED_BONUS
		current_progress += delta * seal_speed_mult
		struggle_time += delta
		if enemy.animated_sprite != null:
			var alpha := clampf(1.0 - (current_progress / base_seal_time) * 0.6, 0.4, 1.0)
			enemy.animated_sprite.modulate.a = alpha
		_apply_dynamic_struggle(delta)
		if current_progress >= base_seal_time:
			is_active = false
			await _check_result()
	else:
		current_progress = maxf(0.0, current_progress - delta * decay_rate)
		struggle_time += delta * 0.5
		_apply_release_struggle(delta)


func _apply_release_struggle(delta: float) -> void:
	if enemy.animated_sprite == null:
		return
	var spr := enemy.animated_sprite
	spr.modulate.a = lerpf(spr.modulate.a, 1.0, delta * 2.0)
	var toward := spr.scale.move_toward(Vector2.ONE, delta * 2.0)
	var struggle_pct := clampf(current_progress / maxf(base_seal_time, 0.001), 0.0, 1.0)
	var wobble := sin(struggle_time * 11.0) * 0.08 * struggle_pct
	spr.scale = toward + Vector2(wobble, wobble)


func _ally_anchor_world() -> Vector2:
	var allies: Array = get_tree().get_nodes_in_group("battle_ally_party")
	if allies.is_empty():
		return enemy.global_position
	var acc := Vector2.ZERO
	var c := 0
	for a in allies:
		if a is Node2D:
			acc += (a as Node2D).global_position
			c += 1
	if c <= 0:
		return enemy.global_position
	return acc / float(c)


func _apply_dynamic_struggle(_delta: float) -> void:
	if enemy.animated_sprite == null:
		return
	var progress_pct := current_progress / maxf(base_seal_time, 0.001)
	var freq := lerpf(8.0, 20.0, progress_pct)
	var amp := lerpf(0.12, 0.05, progress_pct)
	var base_scale := lerpf(1.0, 0.4, progress_pct)
	var s := base_scale + sin(struggle_time * freq) * amp
	enemy.animated_sprite.scale = Vector2(s, s)


func _check_result() -> void:
	var is_success := false
	var mgr: Node = get_tree().get_first_node_in_group(BattleSealManager.GROUP_NAME)
	var bm: Node = null
	if mgr != null:
		bm = mgr.get("battle_manager")
	if bm != null and bm.has_method("should_force_seal_success") and bool(bm.call("should_force_seal_success")):
		is_success = true
	else:
		var hp_ratio := 1.0
		if enemy.max_hp > 0.0:
			hp_ratio = clampf(enemy.current_hp / enemy.max_hp, 0.0, 1.0)
		if enemy.monster_data != null and hp_ratio <= enemy.monster_data.seal_hp_threshold:
			is_success = true
	if is_success:
		enemy.is_dead = true
		enemy.force_interrupt()
		enemy.play_idle()
	if magic_circle != null and not is_success:
		if magic_circle.sprite_frames != null and magic_circle.sprite_frames.has_animation(ANIM_BROKE):
			magic_circle.play(ANIM_BROKE)
		else:
			magic_circle.play(ANIM_IDLE)
	var seal_mgr: Node = mgr
	if is_success:
		## 先播完吸進法陣 + `magic_circle_success`，再 `resolve_sealing`，否則格子／邏輯會提早清掉敵人打斷 tween。
		await _finish_success_seal_visual_then_resolve(seal_mgr)
	else:
		if seal_mgr != null and seal_mgr.has_method("resolve_sealing"):
			await seal_mgr.resolve_sealing(false)
		await _execute_fail_fx()


func _finish_success_seal_visual_then_resolve(seal_mgr: Node) -> void:
	await _execute_capture_fx()
	if seal_mgr != null and seal_mgr.has_method("resolve_sealing"):
		await seal_mgr.resolve_sealing(true)


func _pin_magic_circle_under_enemy() -> void:
	if magic_circle == null or enemy == null or not is_instance_valid(magic_circle):
		return
	var gp := magic_circle.global_position
	magic_circle.reparent(enemy, true)
	magic_circle.global_position = gp
	magic_circle.z_as_relative = false
	## 勿用極高 z，否則會蓋住暫停選單與 HUD。
	magic_circle.z_index = 4


func _execute_capture_fx() -> void:
	if enemy.animated_sprite == null:
		enemy.mark_removed_by_seal_capture()
		call_deferred("queue_free")
		return
	var spr := enemy.animated_sprite
	_pin_magic_circle_under_enemy()
	if magic_circle != null:
		magic_circle.modulate.a = 1.0
		if magic_circle.sprite_frames != null and magic_circle.sprite_frames.has_animation(ANIM_SUCCESS):
			magic_circle.play(ANIM_SUCCESS)
		elif magic_circle.sprite_frames != null and magic_circle.sprite_frames.has_animation(ANIM_IDLE):
			magic_circle.play(ANIM_IDLE)
	var vortex := magic_circle.global_position if magic_circle != null else spr.global_position
	var tw := create_tween().set_parallel(true)
	tw.tween_property(spr, "global_position", vortex, 0.52).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(spr, "scale", Vector2.ZERO, 0.48).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(spr, "rotation", spr.rotation + TAU * 1.15, 0.52)
	tw.tween_property(spr, "modulate:a", 0.0, 0.45)
	await tw.finished
	if magic_circle != null and magic_circle.sprite_frames != null and magic_circle.animation == ANIM_SUCCESS:
		var anim := magic_circle.animation
		if magic_circle.is_playing() and not magic_circle.sprite_frames.get_animation_loop(anim):
			await magic_circle.animation_finished
	## `magic_circle` 可能已 reparent 到敵人根節點，必須顯式釋放，否則會留在場上。
	if magic_circle != null and is_instance_valid(magic_circle):
		magic_circle.queue_free()
		magic_circle = null
	enemy.mark_removed_by_seal_capture()
	call_deferred("queue_free")


func _execute_fail_fx() -> void:
	is_active = false
	if enemy.animated_sprite != null:
		var spr := enemy.animated_sprite
		var burst_t := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		burst_t.tween_property(spr, "scale", Vector2(1.5, 1.5), 0.15)
		burst_t.tween_property(spr, "modulate:a", 1.0, 0.1)
		spr.modulate = Color(2.5, 2.5, 2.5)
		burst_t.chain().set_parallel(true).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		burst_t.tween_property(spr, "scale", Vector2.ONE, 0.5)
		burst_t.tween_property(spr, "modulate", Color.WHITE, 0.3)
	if magic_circle != null:
		var t2 := create_tween()
		t2.tween_property(magic_circle, "modulate:a", 0.0, 0.4).set_delay(0.2)
	await get_tree().create_timer(0.2, true, false, true).timeout
	_restore_enemy_idle()


func _restore_enemy_idle() -> void:
	enemy.play_idle()


func _on_fail_exit() -> void:
	is_active = false
	if magic_circle != null:
		if magic_circle.sprite_frames != null and magic_circle.sprite_frames.has_animation(ANIM_BROKE):
			magic_circle.play(ANIM_BROKE)
		else:
			magic_circle.play(ANIM_IDLE)
	var seal_mgr: Node = get_tree().get_first_node_in_group(BattleSealManager.GROUP_NAME)
	if seal_mgr != null and seal_mgr.has_method("resolve_sealing"):
		await seal_mgr.resolve_sealing(false)
	await _execute_fail_fx()


func force_cancel_from_battle() -> void:
	is_active = false
	var mgr: Node = get_tree().get_first_node_in_group(BattleSealManager.GROUP_NAME)
	if mgr != null and mgr.has_signal("seal_hint_text"):
		mgr.seal_hint_text.emit("")
	if magic_circle != null and is_instance_valid(magic_circle):
		magic_circle.hide()
		magic_circle.queue_free()
		magic_circle = null
	if enemy.animated_sprite != null:
		enemy.animated_sprite.modulate.a = 1.0
		enemy.animated_sprite.scale = Vector2.ONE
	enemy.play_idle()


func _on_seal_button_reset() -> void:
	if is_active:
		force_cancel_from_battle()
