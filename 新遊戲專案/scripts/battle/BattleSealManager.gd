@tool
extends Node2D
## 戰鬥封印：畫圈選怪 + 法陣長壓（對齊舊專案流程；無場上主角，僅 UI 濾鏡／儀式動畫）。
class_name BattleSealManager

const GROUP_NAME := "battle_seal_manager"

## TRANSITIONING：畫圈已鎖定，等待大劍／法陣前；此時不可再畫線（否則藍線會在延遲期間亂長）。
enum SealState { IDLE, EYE_INTRO, DRAWING, TRANSITIONING, HOLDING, RESULT }

signal seal_ui_requested(is_show: bool)
signal seal_draw_progress(progress: float)
signal seal_draw_confirmed()
signal seal_sword_fall_finished()
signal seal_button_reset_requested()
signal seal_hint_text(text: String)

var battle_manager: BattleManager

var current_state: int = SealState.IDLE
@onready var line_2d: Line2D = Line2D.new()
var points: PackedVector2Array = []
var target_enemy: PetAnimController = null
var is_pressing_target: bool = false
var _intro_drawing_started: bool = false
## 第一次落筆在非封印鈕區才開始記錄 points（避免藍線從按鈕長出）。
var _drawing_brush_armed: bool = false
## 取消／重置時遞增，讓舊的 `await` 協程不會在背景繼續推進（鬼影法陣／提示）。
var _seal_flow_epoch: int = 0

const DRAW_MIN_POINTS := 15
## 頭尾閉合判定改為「視窗像素距離」（揮灑感）；舊版用 Line2D 本地距離易因縮放失真。
@export_range(40.0, 120.0, 1.0) var draw_close_screen_px: float = 70.0
const DRAW_SAMPLE_DIST := 12.0
const DRAW_PROGRESS_DIV := 35.0
## 長壓判定：視窗像素距離（過大易誤觸遠處；建議 150~250）。
const DEFAULT_FIND_RADIUS := 200.0
const SEAL_INTRO_FALLBACK_SEC := 2.8
@export_group("Seal Runtime")
@export var hold_find_radius: float = DEFAULT_FIND_RADIUS
@export_group("Editor Preview")
@export var editor_show_root_gizmo: bool = true
@export var editor_gizmo_radius: float = 56.0


func _ready() -> void:
	process_priority = 100
	add_child(line_2d)
	line_2d.width = 15.0
	line_2d.default_color = Color(0.4, 0.8, 1.0, 0.6)
	line_2d.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line_2d.end_cap_mode = Line2D.LINE_CAP_ROUND
	line_2d.visible = false
	line_2d.z_index = 20
	add_to_group(GROUP_NAME)
	if not seal_sword_fall_finished.is_connected(_on_seal_sword_fall_finished):
		seal_sword_fall_finished.connect(_on_seal_sword_fall_finished)
	if Engine.is_editor_hint():
		queue_redraw()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() and editor_show_root_gizmo:
		queue_redraw()


func _draw() -> void:
	if not Engine.is_editor_hint() or not editor_show_root_gizmo:
		return
	var r: float = maxf(editor_gizmo_radius, 12.0)
	draw_circle(Vector2.ZERO, r, Color(0.2, 0.9, 1.0, 0.18))
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 40, Color(0.2, 0.9, 1.0, 0.75), 2.0)
	draw_line(Vector2(-r, 0.0), Vector2(r, 0.0), Color(0.2, 0.9, 1.0, 0.75), 2.0)
	draw_line(Vector2(0.0, -r), Vector2(0.0, r), Color(0.2, 0.9, 1.0, 0.75), 2.0)


## 供 `BattleSealingComponent` 延遲呼叫，避免 tween 同一幀發信號 UI 來不及接。
func emit_seal_hint_deferred(text: String) -> void:
	seal_hint_text.emit(text)


func is_seal_ritual_active() -> bool:
	return current_state != SealState.IDLE


## 結算／強制結束時關閉儀式 UI、清提示並回到 IDLE（避免 RESULT 階段全螢幕 STOP 卡死輸入）。
func end_ritual_overlay_and_idle() -> void:
	seal_hint_text.emit("")
	seal_ui_requested.emit(false)
	points.clear()
	line_2d.clear_points()
	line_2d.visible = false
	_intro_drawing_started = false
	_drawing_brush_armed = false
	is_pressing_target = false
	target_enemy = null
	current_state = SealState.IDLE


func is_seal_drawing_state() -> bool:
	return current_state == SealState.DRAWING


## 僅「真的在畫圈／轉場／長壓」時擋棋盤輸入；RESULT 結算中不擋（避免卡死）。
func is_seal_blocking_player_input() -> bool:
	return (
		current_state == SealState.EYE_INTRO
		or current_state == SealState.DRAWING
		or current_state == SealState.TRANSITIONING
		or current_state == SealState.HOLDING
	)


func request_start_seal() -> void:
	if battle_manager == null:
		return
	if not battle_manager.can_player_start_battle_seal():
		return
	if current_state != SealState.IDLE:
		return
	start_seal_sequence()


func request_toggle_off() -> void:
	if current_state == SealState.HOLDING:
		cancel_seal()
	elif current_state == SealState.EYE_INTRO or current_state == SealState.DRAWING:
		cancel_seal()


func start_seal_sequence() -> void:
	points.clear()
	line_2d.clear_points()
	line_2d.visible = false
	_intro_drawing_started = false
	_drawing_brush_armed = false
	current_state = SealState.EYE_INTRO
	if battle_manager != null:
		battle_manager.notify_battle_seal_ritual(true)
	seal_ui_requested.emit(true)
	# 測試模式可切換：下一幀才開放畫圈，避免與「按下封印鈕」同一幀把筆觸當成起筆（藍線從按鈕長出）。
	if _should_start_seal_drawing_instantly():
		call_deferred("notify_seal_intro_complete")
	## 改為由 `BattleSealUI` 在 `open` 播完（或無 open 時立刻）呼叫 `notify_seal_intro_complete`，與美術 0~12 幀對齊；此處僅保險逾時。
	var intro_epoch := _seal_flow_epoch
	var tw := get_tree().create_timer(SEAL_INTRO_FALLBACK_SEC, true, true, true)
	tw.timeout.connect(func() -> void:
		_on_seal_intro_fallback_timeout(intro_epoch)
	)


func _on_seal_intro_fallback_timeout(expected_epoch: int) -> void:
	if expected_epoch != _seal_flow_epoch:
		return
	if current_state == SealState.EYE_INTRO:
		notify_seal_intro_complete()


## 由 `BattleSealUI` 在 `open` 動畫結束後呼叫（或無 `open` 時 defer 呼叫）。
func notify_seal_intro_complete() -> void:
	if _intro_drawing_started:
		return
	if current_state != SealState.EYE_INTRO:
		return
	_intro_drawing_started = true
	current_state = SealState.DRAWING
	_drawing_brush_armed = false
	points.clear()
	line_2d.clear_points()
	line_2d.visible = true


func _enemy_anchor_screen_px(e: PetAnimController) -> Vector2:
	if e == null:
		return Vector2.ZERO
	var anchor: Node2D = e
	if e.animated_sprite != null:
		anchor = e.animated_sprite
	return get_viewport().get_canvas_transform() * anchor.global_position


func _input(event: InputEvent) -> void:
	## 用 `_input` 而非 `_unhandled_input`：全螢幕 `BattleHUD` 等 Control 會先吃掉事件，導致畫圈永遠收不到。
	match current_state:
		SealState.DRAWING:
			_handle_drawing_input(event)
		SealState.HOLDING:
			_handle_holding_input(event)
		_:
			pass


func _seal_toggle_screen_rect() -> Rect2:
	var layer := get_parent()
	if layer == null:
		return Rect2()
	var btn := layer.get_node_or_null("SealToggleButton") as Control
	if btn == null or not btn.visible:
		return Rect2()
	return btn.get_global_rect()


func _is_screen_pos_on_seal_toggle(screen_px: Vector2) -> bool:
	var r := _seal_toggle_screen_rect()
	return r.size != Vector2.ZERO and r.has_point(screen_px)


func _handle_drawing_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
		return
	if (event is InputEventScreenTouch or event is InputEventMouseButton) and not event.pressed:
		_finish_drawing()
	if (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
		if _is_screen_pos_on_seal_toggle(event.position):
			get_viewport().set_input_as_handled()
			return
		if not _drawing_brush_armed:
			_drawing_brush_armed = true
			var lp0 := _screen_px_to_line_local(event.position)
			points.append(lp0)
			line_2d.add_point(lp0)
			seal_draw_progress.emit(clampf(1.0 / DRAW_PROGRESS_DIV, 0.0, 1.0))
	if event is InputEventScreenDrag or event is InputEventMouseMotion:
		if not _drawing_brush_armed:
			return
		var lp := _screen_px_to_line_local(event.position)
		if points.size() == 0 or points[-1].distance_to(lp) > DRAW_SAMPLE_DIST:
			points.append(lp)
			line_2d.add_point(lp)
			var progress := clampf(float(points.size()) / DRAW_PROGRESS_DIV, 0.0, 1.0)
			seal_draw_progress.emit(progress)


func _finish_drawing() -> void:
	if current_state != SealState.DRAWING:
		return
	if not _drawing_brush_armed:
		_fail_and_reset()
		return
	if points.size() > DRAW_MIN_POINTS and _is_circle_closed_screen_space():
		## points 為 Line2D 本地座標；選怪需與 `event.position` 同一空間（視窗像素），對齊舊專案 canvas inverse 思路。
		var center := _line_local_to_screen_px(_circle_center())
		target_enemy = _find_sealable_enemy_at_screen(center)
		if is_instance_valid(target_enemy) and target_enemy.get_node_or_null("BattleSealingComponent") != null:
			current_state = SealState.TRANSITIONING
			points.clear()
			line_2d.clear_points()
			line_2d.visible = false
			await _transition_to_holding_visuals()
			if current_state == SealState.IDLE:
				return
		else:
			_fail_and_reset()
	else:
		_fail_and_reset()


func _transition_to_holding_visuals() -> void:
	var my_epoch := _seal_flow_epoch
	seal_draw_confirmed.emit()
	await seal_sword_fall_finished
	if my_epoch != _seal_flow_epoch:
		return
	_execute_sword_fall()


func _execute_sword_fall() -> void:
	line_2d.visible = false
	if is_instance_valid(target_enemy):
		var comp: Node = target_enemy.get_node("BattleSealingComponent")
		if comp != null and comp.has_method("start_struggle"):
			comp.call("start_struggle")
	current_state = SealState.HOLDING
	points.clear()
	line_2d.clear_points()


func _handle_holding_input(event: InputEvent) -> void:
	var screen_size := get_viewport_rect().size
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event.position.y > screen_size.y * 0.75 and event.position.x < screen_size.x * 0.5:
			return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.position.y > screen_size.y * 0.75 and mm.position.x < screen_size.x * 0.5:
			return
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		var touching := _is_touching_enemy_screen(event.position)
		if event.pressed:
			if touching:
				is_pressing_target = true
				get_viewport().set_input_as_handled()
		else:
			is_pressing_target = false
	elif event is InputEventScreenDrag or event is InputEventMouseMotion:
		var pos: Vector2
		if event is InputEventScreenDrag:
			pos = (event as InputEventScreenDrag).position
		else:
			pos = (event as InputEventMouseMotion).position
		var mouse_held := false
		if event is InputEventMouseMotion:
			mouse_held = (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT != 0
		## 觸控滑動：指頭在怪物判定圈內移動時維持長壓狀態，避免微震中斷。
		if event is InputEventScreenDrag and _is_touching_enemy_screen(pos):
			is_pressing_target = true
		if is_pressing_target or mouse_held:
			if _is_touching_enemy_screen(pos):
				if mouse_held and not is_pressing_target:
					is_pressing_target = true
				get_viewport().set_input_as_handled()
			else:
				is_pressing_target = false


func resolve_sealing(success: bool) -> void:
	seal_hint_text.emit("")
	_intro_drawing_started = false
	current_state = SealState.RESULT
	is_pressing_target = false
	points.clear()
	line_2d.clear_points()
	line_2d.visible = false
	if battle_manager != null:
		await battle_manager.on_battle_seal_resolve(success, target_enemy)
	var result_epoch := _seal_flow_epoch
	var tw := get_tree().create_timer(0.35, true, false, true)
	await tw.timeout
	if result_epoch != _seal_flow_epoch:
		return
	seal_button_reset_requested.emit()
	current_state = SealState.IDLE
	target_enemy = null


func _is_circle_closed_screen_space() -> bool:
	var a := _line_local_to_screen_px(points[0])
	var b := _line_local_to_screen_px(points[-1])
	return a.distance_to(b) <= draw_close_screen_px


## 視窗像素（`InputEvent.position`）→ 本條 Line2D 的 local，藍線才會畫在手指底下（CanvasLayer / Control 根場景必做）。
func _screen_px_to_line_local(screen_px: Vector2) -> Vector2:
	return line_2d.get_global_transform_with_canvas().affine_inverse() * screen_px


## Line2D 本地一點 → 視窗像素，供與敵人 `global_position` 轉成視窗後比對。
func _line_local_to_screen_px(local_pt: Vector2) -> Vector2:
	return line_2d.get_global_transform_with_canvas() * local_pt


func _is_touching_enemy_screen(screen_pos: Vector2) -> bool:
	if not is_instance_valid(target_enemy):
		return false
	var enemy_screen := _enemy_anchor_screen_px(target_enemy)
	return enemy_screen.distance_to(screen_pos) < _get_effective_find_radius()


func _find_sealable_enemy_at_screen(center_screen: Vector2) -> PetAnimController:
	var nodes := get_tree().get_nodes_in_group("battle_sealable")
	var closest: PetAnimController = null
	var best := _get_effective_find_radius()
	for m in nodes:
		if not m is PetAnimController:
			continue
		var e := m as PetAnimController
		if e.is_dead or e.monster_data == null:
			continue
		var e_screen := _enemy_anchor_screen_px(e)
		var d := e_screen.distance_to(center_screen)
		if d < best:
			best = d
			closest = e
	return closest


func _get_effective_find_radius() -> float:
	var r: float = hold_find_radius
	if battle_manager != null and battle_manager.has_method("get_seal_pick_radius_override"):
		var override_radius: float = float(battle_manager.call("get_seal_pick_radius_override"))
		if override_radius > 0.0:
			r = override_radius
	return maxf(r, 40.0)


func _should_start_seal_drawing_instantly() -> bool:
	if battle_manager != null and battle_manager.has_method("should_start_seal_drawing_instantly"):
		return bool(battle_manager.call("should_start_seal_drawing_instantly"))
	return false


func _circle_center() -> Vector2:
	var sum := Vector2.ZERO
	for p in points:
		sum += p
	return sum / float(points.size())


func cancel_seal() -> void:
	_seal_flow_epoch += 1
	seal_hint_text.emit("")
	_intro_drawing_started = false
	_drawing_brush_armed = false
	if is_instance_valid(target_enemy):
		var comp: Node = target_enemy.get_node_or_null("BattleSealingComponent")
		if comp != null and comp.has_method("force_cancel_from_battle"):
			comp.call("force_cancel_from_battle")
	seal_ui_requested.emit(false)
	current_state = SealState.IDLE
	points.clear()
	line_2d.clear_points()
	line_2d.visible = false
	is_pressing_target = false
	target_enemy = null
	seal_button_reset_requested.emit()
	if battle_manager != null:
		battle_manager.notify_battle_seal_ritual(false)


func _fail_and_reset() -> void:
	cancel_seal()


func _on_seal_sword_fall_finished() -> void:
	# 留空：此 signal 由 BattleSealUI 收尾時發送，預留後續串接用。
	pass
