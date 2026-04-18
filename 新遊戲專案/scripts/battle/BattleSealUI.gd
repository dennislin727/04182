@tool
extends Control
## 封印儀式 UI：濾鏡 + 儀式用 AnimatedSprite2D（非場上主角）。
class_name BattleSealUI

@onready var filter: ColorRect = $Filter
## 場景內儀式精靈節點名可為 `ActorPlayer` 或 `AnimatedSprite2D`（資產匯入常用後者）。
@onready var actor: AnimatedSprite2D = _resolve_seal_actor_sprite()


func _resolve_seal_actor_sprite() -> AnimatedSprite2D:
	var n := get_node_or_null("ActorPlayer") as AnimatedSprite2D
	if n != null:
		return n
	return get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D


@onready var hint_label: Label = get_node_or_null("HintLabel") as Label

var _is_ready_to_draw: bool = false
var _is_finishing: bool = false
var _pulse_tween: Tween
## 劃線進度超過此值才切到 `spell` 手動幀（避免第一下就進 spell 又接不上 pause 而整段播完）。
@export_range(0.02, 0.35, 0.01) var spell_progress_enter_threshold: float = 0.1
@export_group("Actor Animation Resource")
## 可選覆寫：若有指定，啟動時會指定到儀式用 `AnimatedSprite2D.sprite_frames`。
@export var actor_sprite_frames_override: SpriteFrames
@export_group("Editor Preview")
@export var editor_preview_enabled: bool = true
@export_enum("open", "spell_idle", "spell", "sword_fall") var editor_preview_animation: String = "spell_idle"
@export var editor_preview_actor_scale: Vector2 = Vector2(2.6, 2.6)
@export var editor_preview_show_filter: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if actor != null and not actor.animation_finished.is_connected(_on_animation_finished):
		actor.animation_finished.connect(_on_animation_finished)
	_ensure_actor_frames_bound()
	if hint_label != null:
		hint_label.z_as_relative = false
		hint_label.z_index = 2000
		hint_label.move_to_front()
	if actor != null:
		actor.centered = true
	if Engine.is_editor_hint():
		_apply_editor_preview()
		set_process(true)
		return
	_reset_ui()
	var mgr: Node = get_parent()
	if mgr != null:
		if mgr.has_signal("seal_ui_requested") and not mgr.seal_ui_requested.is_connected(_on_seal_ui_requested):
			mgr.seal_ui_requested.connect(_on_seal_ui_requested)
		if mgr.has_signal("seal_draw_progress") and not mgr.seal_draw_progress.is_connected(_on_draw_progress):
			mgr.seal_draw_progress.connect(_on_draw_progress)
		if mgr.has_signal("seal_draw_confirmed") and not mgr.seal_draw_confirmed.is_connected(_on_draw_confirmed):
			mgr.seal_draw_confirmed.connect(_on_draw_confirmed)
		if mgr.has_signal("seal_hint_text") and not mgr.seal_hint_text.is_connected(_on_seal_hint_text):
			mgr.seal_hint_text.connect(_on_seal_hint_text)


func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	_apply_editor_preview()


func _apply_editor_preview() -> void:
	if actor == null:
		return
	_ensure_actor_frames_bound()
	if not editor_preview_enabled:
		_reset_ui()
		return
	if filter != null:
		filter.visible = editor_preview_show_filter
	actor.visible = true
	actor.scale = editor_preview_actor_scale
	var anim: StringName = StringName(editor_preview_animation)
	if actor.sprite_frames != null and actor.sprite_frames.has_animation(anim):
		if actor.animation != anim or not actor.is_playing():
			actor.play(anim)
	elif actor.sprite_frames != null and actor.sprite_frames.has_animation(&"spell_idle"):
		if actor.animation != &"spell_idle" or not actor.is_playing():
			actor.play(&"spell_idle")


func _ensure_actor_frames_bound() -> void:
	if actor == null:
		return
	if actor_sprite_frames_override != null:
		actor.sprite_frames = actor_sprite_frames_override
	if actor.sprite_frames == null:
		push_warning("BattleSealUI: seal ritual AnimatedSprite2D.sprite_frames is empty. Assign SpriteFrames on the sprite or actor_sprite_frames_override.")


func _on_seal_hint_text(t: String) -> void:
	if hint_label == null:
		return
	hint_label.text = t
	if t.is_empty():
		hint_label.hide()
		hint_label.scale = Vector2.ONE
		if _pulse_tween != null and _pulse_tween.is_valid():
			_pulse_tween.kill()
		_pulse_tween = null
	else:
		hint_label.show()
		call_deferred("_start_pulse_effect")


func _reset_ui() -> void:
	if hint_label != null:
		hint_label.hide()
		hint_label.text = ""
		hint_label.scale = Vector2.ONE
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	_pulse_tween = null
	if filter != null:
		filter.hide()
	if actor != null:
		actor.hide()
		actor.scale = Vector2.ONE
		_is_ready_to_draw = false
		_is_finishing = false
		actor.speed_scale = 1.0


func _on_seal_ui_requested(is_show: bool) -> void:
	if is_show:
		_reset_ui()
		## 與參考專案 `SealUI.gd` 一致：根節點不攔 GUI；畫線由 `BattleSealManager._input` 處理。
		if not Engine.is_editor_hint():
			mouse_filter = Control.MOUSE_FILTER_IGNORE
		if filter != null:
			filter.show()
		if actor != null:
			actor.show()
			actor.scale = Vector2(2.6, 2.6)
			## `open` 依美術 FPS 播放（例如 12fps、0~12 幀）；勿用 speed_scale 拉快，否則與「播完才可畫圈」脫節。
			if actor.sprite_frames != null and actor.sprite_frames.has_animation(&"open"):
				actor.speed_scale = 1.0
				actor.play(&"open")
			elif actor.sprite_frames != null and actor.sprite_frames.has_animation(&"spell_idle"):
				_start_idle_and_ready()
	else:
		if not Engine.is_editor_hint():
			mouse_filter = Control.MOUSE_FILTER_IGNORE
		_reset_ui()


func _on_draw_confirmed() -> void:
	_is_finishing = true
	_is_ready_to_draw = false
	if actor != null:
		actor.speed_scale = 1.0
		if actor.sprite_frames != null and _has_sword_fall_anim():
			actor.play(_sword_fall_anim_name())
		else:
			_reset_ui()
			var mgr := get_parent() as BattleSealManager
			if mgr != null:
				mgr.seal_sword_fall_finished.emit()


func _on_animation_finished() -> void:
	if actor == null:
		return
	if actor.animation == &"open":
		_start_idle_and_ready()
	elif actor.animation == &"sword_fall" or actor.animation == &"swordfall":
		_reset_ui()
		var mgr := get_parent() as BattleSealManager
		if mgr != null:
			mgr.seal_sword_fall_finished.emit()


func _has_sword_fall_anim() -> bool:
	if actor == null or actor.sprite_frames == null:
		return false
	return actor.sprite_frames.has_animation(&"sword_fall") or actor.sprite_frames.has_animation(&"swordfall")


func _sword_fall_anim_name() -> StringName:
	if actor.sprite_frames.has_animation(&"sword_fall"):
		return &"sword_fall"
	return &"swordfall"


func _on_draw_progress(progress: float) -> void:
	var mgr := get_parent() as BattleSealManager
	if mgr == null or not mgr.is_seal_drawing_state():
		return
	sync_spell_frame(progress)


## 劃線進度 0~1 手動驅動 `spell` 幀（對齊參考專案：`play` → 設幀 → `pause`，避免引擎自動播完整段）。
func sync_spell_frame(progress: float) -> void:
	if actor == null or not _is_ready_to_draw or _is_finishing or not actor.visible:
		return
	if progress > spell_progress_enter_threshold:
		if actor.sprite_frames == null or not actor.sprite_frames.has_animation(&"spell"):
			return
		if actor.animation != &"spell":
			actor.play(&"spell")
			actor.speed_scale = 1.0
		var frames := actor.sprite_frames.get_frame_count(&"spell")
		if frames > 0:
			actor.frame = clampi(int(progress * float(frames - 1)), 0, frames - 1)
			actor.pause()
	else:
		if actor.sprite_frames != null and actor.sprite_frames.has_animation(&"spell_idle"):
			if actor.animation != &"spell_idle":
				actor.play(&"spell_idle")
			actor.speed_scale = 1.0


func _start_pulse_effect() -> void:
	if hint_label == null or not hint_label.visible:
		return
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	hint_label.pivot_offset = hint_label.size * 0.5
	hint_label.scale = Vector2.ONE
	_pulse_tween = create_tween().set_loops()
	_pulse_tween.tween_property(hint_label, "scale", Vector2(1.08, 1.08), 0.45).set_trans(Tween.TRANS_SINE)
	_pulse_tween.tween_property(hint_label, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_SINE)


func _start_idle_and_ready() -> void:
	if actor == null:
		return
	actor.speed_scale = 1.0
	if actor.sprite_frames != null and actor.sprite_frames.has_animation(&"spell_idle"):
		actor.play(&"spell_idle")
	_is_ready_to_draw = true
	_notify_seal_intro_complete()


func _notify_seal_intro_complete() -> void:
	var mgr := get_parent()
	if mgr != null and mgr.has_method("notify_seal_intro_complete"):
		mgr.call("notify_seal_intro_complete")
