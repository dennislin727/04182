extends Node
class_name BattleDragController

## 處理玩家在 3×3 棋盤上的拖曳走位，以及輕點角色施放主動技。
##
## 手勢判斷規則：
##   Tap  → 按下到放開，位移 < TAP_THRESHOLD_PX 且時長 < TAP_THRESHOLD_MS
##   Drag → 位移 >= TAP_THRESHOLD_PX 時進入拖曳，放開後 snap 到最近格
##
## 走位在拖曳期間不暫停 ATB；角色本體跟隨手指移動，
## 放手時 GridManager.try_move_actor() 負責更新格位與 origin。

@export var battle_manager_path: NodePath
@export var grid_manager_path: NodePath

## 依 BattleGridManager 外接矩形自動算輸入熱區；在此基礎上四邊再放大（px），方便邊緣點按
@export var grid_input_padding_px: float = 14.0
## 僅當找不到 GridManager 時才用此矩形（備援）
@export var manual_grid_input_region: Rect2 = Rect2(10.0, 195.0, 340.0, 340.0)

var _grid_input_region: Rect2 = Rect2()

const TAP_THRESHOLD_PX: float = 12.0
const TAP_THRESHOLD_MS: float = 200.0
const HIT_RADIUS_PX:    float = 78.0   # 判斷是否點到角色的半徑（含腳下血條/能量條區域）
const LOWER_HIT_GUARD_PX: float = 8.0  # 腳下條 UI 區域通常在角色根點下方，避免由條 UI 觸發拖曳

var _battle_manager: Node   # BattleManager（不強轉型，避免循環依賴）
var _grid_manager: BattleGridManager

## 當前被拖曳的角色（PetAnimController 或 null）
var _dragging_actor: Node2D = null
## 拖曳開始時手指與角色中心的偏移（讓角色不會跳到手指正中央）
var _drag_offset: Vector2 = Vector2.ZERO
## 按下時的螢幕座標
var _press_pos: Vector2 = Vector2.ZERO
## 按下時的毫秒時間戳
var _press_time_ms: float = 0.0
## 是否已進入拖曳狀態
var _is_dragging: bool = false


func _ready() -> void:
	_battle_manager = get_node_or_null(battle_manager_path)
	_grid_manager = get_node_or_null(grid_manager_path) as BattleGridManager
	_refresh_grid_input_region()


func _refresh_grid_input_region() -> void:
	if _grid_manager != null:
		var inner: Rect2 = _grid_manager.get_grid_bounding_rect()
		var pad: float = maxf(grid_input_padding_px, 0.0)
		_grid_input_region = Rect2(
			inner.position.x - pad,
			inner.position.y - pad,
			inner.size.x + pad * 2.0,
			inner.size.y + pad * 2.0
		)
	else:
		_grid_input_region = manual_grid_input_region


func _input(event: InputEvent) -> void:
	# 戰鬥結束後不再響應
	if _battle_manager == null or not _battle_manager.is_processing():
		return
	## 封印畫圈／長壓由 `BattleSealManager` 處理；此處若搶先 `set_input_as_handled` 會導致永遠無法畫圈。
	if _battle_manager.has_method("is_battle_seal_ritual_blocking_input") and bool(
		_battle_manager.call("is_battle_seal_ritual_blocking_input")
	):
		return

	var pos := Vector2.ZERO
	var is_press := false
	var is_release := false
	var is_move := false

	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		pos = e.position
		is_press = e.pressed
		is_release = not e.pressed
	elif event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		if e.button_index != MOUSE_BUTTON_LEFT:
			return
		pos = e.position
		is_press = e.pressed
		is_release = not e.pressed
	elif event is InputEventScreenDrag:
		pos = (event as InputEventScreenDrag).position
		is_move = true
	elif event is InputEventMouseMotion:
		if not _is_dragging and _dragging_actor == null:
			return
		pos = (event as InputEventMouseMotion).position
		is_move = true
	else:
		return

	if is_press:
		_on_press(pos)
	elif is_move:
		_on_move(pos)
	elif is_release:
		_on_release(pos)


# ── 按下 ────────────────────────────────────────────────

func _on_press(pos: Vector2) -> void:
	# 只接受格位區域內的按下
	if not _grid_input_region.has_point(pos):
		return
	_press_pos = pos
	_press_time_ms = float(Time.get_ticks_msec())
	_is_dragging = false
	_dragging_actor = _find_nearest_ally(pos)
	if _dragging_actor != null:
		_drag_offset = _dragging_actor.global_position - pos
		_dragging_actor.z_index = 10  # 拖曳時渲染在最上層


# ── 移動 ────────────────────────────────────────────────

func _on_move(pos: Vector2) -> void:
	if _dragging_actor == null:
		return
	var dist := pos.distance_to(_press_pos)
	if not _is_dragging and dist >= TAP_THRESHOLD_PX:
		_is_dragging = true
	if _is_dragging:
		_dragging_actor.global_position = pos + _drag_offset


# ── 放開 ────────────────────────────────────────────────

func _on_release(pos: Vector2) -> void:
	if _dragging_actor == null:
		_is_dragging = false
		return

	_dragging_actor.z_index = 0  # 恢復 z-index

	var elapsed_ms := float(Time.get_ticks_msec()) - _press_time_ms
	var dist := pos.distance_to(_press_pos)

	if not _is_dragging and dist < TAP_THRESHOLD_PX and elapsed_ms < TAP_THRESHOLD_MS:
		_handle_tap(_dragging_actor)
	else:
		_handle_drag_end(_dragging_actor, pos)

	_dragging_actor = null
	_is_dragging = false


# ── Tap：施放主動技 ──────────────────────────────────────

func _handle_tap(actor: Node2D) -> void:
	if _battle_manager == null:
		return
	if not _battle_manager.has_method("get_ally_index"):
		return
	var idx: int = _battle_manager.call("get_ally_index", actor)
	if idx < 0:
		return

	if _battle_manager.has_method("can_trigger_ultimate") and \
	   _battle_manager.call("can_trigger_ultimate", idx):
		_battle_manager.call("trigger_player_ultimate", idx)


# ── Drag End：移動到最近格 ───────────────────────────────

func _handle_drag_end(actor: Node2D, release_pos: Vector2) -> void:
	if _grid_manager == null:
		# 沒有 GridManager，退回原始 origin
		if actor.has_method("set_home_position") and actor.has_method("get_origin_position"):
			actor.set_home_position(actor.get_origin_position())
		return

	var target_idx: int = _grid_manager.nearest_cell(release_pos)
	_grid_manager.try_move_actor(actor, target_idx)


# ── 工具方法 ─────────────────────────────────────────────

## 找距 pos 最近且在 HIT_RADIUS_PX 內的存活我方角色
func _find_nearest_ally(pos: Vector2) -> Node2D:
	if _battle_manager == null or not _battle_manager.has_method("get_ally_actors"):
		return null
	var allies: Array = _battle_manager.call("get_ally_actors")
	var best: Node2D = null
	var best_dist: float = HIT_RADIUS_PX
	for a in allies:
		if a == null:
			continue
		var actor := a as Node2D
		if actor == null:
			continue
		# 檢查 is_dead（duck-typing）
		if "is_dead" in actor and bool(actor.get("is_dead")):
			continue
		if not _pointer_hits_actor_visual(actor, pos):
			continue
		var d: float = pos.distance_to(actor.global_position)
		if d < best_dist:
			best_dist = d
			best = actor
	return best


func _pointer_hits_actor_visual(actor: Node2D, screen_pos: Vector2) -> bool:
	# 優先用 AnimatedSprite2D 當前幀外框做精準 hit test（AnimatedSprite2D 無 get_rect）。
	if "animated_sprite" in actor:
		var spr_v: Variant = actor.get("animated_sprite")
		if spr_v is AnimatedSprite2D:
			var spr: AnimatedSprite2D = spr_v as AnimatedSprite2D
			var frame_rect: Rect2 = _animated_sprite_frame_rect_local(spr).grow(8.0)
			if frame_rect.size.x > 0.0 and frame_rect.size.y > 0.0:
				var local: Vector2 = spr.to_local(screen_pos)
				if frame_rect.has_point(local):
					return true
	# 後援：圓形距離 + 下方防誤觸（血條/能量條多在角色根下方）。
	if screen_pos.y > actor.global_position.y + LOWER_HIT_GUARD_PX:
		return false
	return screen_pos.distance_to(actor.global_position) <= HIT_RADIUS_PX


func _animated_sprite_frame_rect_local(spr: AnimatedSprite2D) -> Rect2:
	if spr == null or spr.sprite_frames == null:
		return Rect2()
	var anim: StringName = spr.animation
	if anim.is_empty() or not spr.sprite_frames.has_animation(anim):
		var names: PackedStringArray = spr.sprite_frames.get_animation_names()
		if names.is_empty():
			return Rect2()
		anim = StringName(names[0])
	var frame_count: int = spr.sprite_frames.get_frame_count(anim)
	if frame_count <= 0:
		return Rect2()
	var idx: int = clampi(spr.frame, 0, frame_count - 1)
	var tex: Texture2D = spr.sprite_frames.get_frame_texture(anim, idx)
	if tex == null:
		return Rect2()
	var size: Vector2 = tex.get_size()
	if size.x <= 0.0 or size.y <= 0.0:
		return Rect2()
	var top_left: Vector2
	if spr.centered:
		top_left = -size * 0.5 + spr.offset
	else:
		top_left = spr.offset
	return Rect2(top_left, size)
