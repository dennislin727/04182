extends CanvasLayer
class_name BattleDebugLayer

@export var battle_manager_path: NodePath
@export var enemy_zone_path: NodePath
@export var mid_zone_path: NodePath
@export var ally_zone_path: NodePath
@export var enemy_hit_area_path: NodePath
@export var ally_hit_area_path: NodePath
@export var skill_target_marker_path: NodePath
@export var grid_manager_path: NodePath
## 是否顯示詳細 debug overlay（圓圈、zone 矩形等）
@export var debug_enabled: bool = true
## 是否顯示 3×3 格位灰色提示方塊（獨立於 debug_enabled）；預設關閉以免正式戰鬥／封印時干擾畫面。
@export var grid_visual_enabled: bool = false

var _battle_manager: BattleManager
var _enemy_zone: Control
var _mid_zone: Control
var _ally_zone: Control
var _enemy_hit_area: Area2D
var _ally_hit_area: Area2D
var _skill_target_marker: Node2D
var _grid_manager: BattleGridManager
var _draw_node: Control


func _ready() -> void:
	layer = 40
	_resolve_nodes()
	_draw_node = Control.new()
	_draw_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_draw_node)
	_draw_node.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw_node.draw.connect(_on_draw_overlay)
	set_process(true)


func _process(_delta: float) -> void:
	_draw_node.queue_redraw()


func _input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if event.is_action_pressed("ui_select"):
		debug_enabled = not debug_enabled
		_draw_node.queue_redraw()


func _resolve_nodes() -> void:
	_battle_manager = get_node_or_null(battle_manager_path) as BattleManager
	_enemy_zone = get_node_or_null(enemy_zone_path) as Control
	_mid_zone = get_node_or_null(mid_zone_path) as Control
	_ally_zone = get_node_or_null(ally_zone_path) as Control
	_enemy_hit_area = get_node_or_null(enemy_hit_area_path) as Area2D
	_ally_hit_area = get_node_or_null(ally_hit_area_path) as Area2D
	_skill_target_marker = get_node_or_null(skill_target_marker_path) as Node2D
	_grid_manager = get_node_or_null(grid_manager_path) as BattleGridManager


func _on_draw_overlay() -> void:
	# 格位灰色方塊：獨立於 debug_enabled，讓開發期間始終可見
	_draw_grid_cells()
	if not debug_enabled:
		return
	_draw_zone_rect(_enemy_zone, Color(1.0, 0.25, 0.25, 0.28), "EnemyZone")
	_draw_zone_rect(_mid_zone, Color(1.0, 0.85, 0.2, 0.22), "MidZone")
	_draw_zone_rect(_ally_zone, Color(0.25, 1.0, 0.45, 0.28), "AllyZone")
	_draw_area_circle(_enemy_hit_area, Color(1.0, 0.35, 0.35, 0.65), "EnemyHitArea")
	_draw_area_circle(_ally_hit_area, Color(0.35, 0.9, 0.55, 0.65), "AllyHitArea")
	_draw_skill_target_marker()
	_draw_actor_points()


func _draw_zone_rect(zone: Control, color: Color, title: String) -> void:
	if zone == null:
		return
	var rect := Rect2(zone.global_position, zone.size)
	_draw_node.draw_rect(rect, Color(color.r, color.g, color.b, color.a * 0.25), true)
	_draw_node.draw_rect(rect, color, false, 2.0)
	_draw_node.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 14), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)


func _draw_area_circle(area: Area2D, color: Color, title: String) -> void:
	if area == null:
		return
	var radius := 56.0
	for c in area.get_children():
		if c is CollisionShape2D:
			var shape: Shape2D = (c as CollisionShape2D).shape
			if shape is CircleShape2D:
				radius = (shape as CircleShape2D).radius
				break
	var pos := area.global_position
	_draw_node.draw_circle(pos, radius, Color(color.r, color.g, color.b, color.a * 0.2))
	_draw_node.draw_arc(pos, radius, 0.0, TAU, 48, color, 2.0)
	_draw_node.draw_string(ThemeDB.fallback_font, pos + Vector2(-radius, -radius - 6), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, color)


func _draw_skill_target_marker() -> void:
	if _skill_target_marker == null:
		return
	var p := _skill_target_marker.global_position
	var c := Color(0.6, 0.85, 1.0, 0.9)
	_draw_node.draw_circle(p, 10.0, Color(c.r, c.g, c.b, 0.2))
	_draw_node.draw_line(p + Vector2(-14, 0), p + Vector2(14, 0), c, 2.0)
	_draw_node.draw_line(p + Vector2(0, -14), p + Vector2(0, 14), c, 2.0)
	_draw_node.draw_string(ThemeDB.fallback_font, p + Vector2(14, -8), "SkillTarget", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, c)


func _draw_actor_points() -> void:
	if _battle_manager == null or not is_instance_valid(_battle_manager):
		return
	if Engine.is_editor_hint():
		return
	if not _battle_manager.has_method("get_ally_actors"):
		return
	for actor in _battle_manager.get_ally_actors():
		if actor == null:
			continue
		_draw_node.draw_circle(actor.global_position, 5.0, Color(0.2, 1.0, 0.55, 0.95))
	for actor in _battle_manager.get_enemy_actors():
		if actor == null:
			continue
		_draw_node.draw_circle(actor.global_position, 5.0, Color(1.0, 0.25, 0.25, 0.95))


## 繪製 3×3 格位灰色方塊提示（grid_visual_enabled 控制開關，獨立於 debug_enabled）
func _draw_grid_cells() -> void:
	if not grid_visual_enabled:
		return
	if _grid_manager == null:
		return
	var positions: Array[Vector2] = _grid_manager.get_all_cell_positions()
	var cell_size: Vector2 = _grid_manager.get_cell_size()
	var half_w: float = cell_size.x * 0.5
	var half_h: float = cell_size.y * 0.5
	# 留 4px 間距，避免方塊緊貼在一起
	const INSET: float = 4.0
	var fill_col := Color(0.55, 0.55, 0.55, 0.15)
	var border_col := Color(0.75, 0.75, 0.75, 0.70)
	for i in range(positions.size()):
		var center: Vector2 = positions[i]
		var rect := Rect2(
			center.x - half_w + INSET,
			center.y - half_h + INSET,
			cell_size.x - INSET * 2.0,
			cell_size.y - INSET * 2.0
		)
		_draw_node.draw_rect(rect, fill_col, true)
		_draw_node.draw_rect(rect, border_col, false, 2.0)
