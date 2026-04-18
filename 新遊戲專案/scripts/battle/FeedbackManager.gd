extends Node
class_name FeedbackManager

@export var battle_config: BattleConfigResource
@export var loot_target_path: NodePath

@onready var loot_target: Node2D = get_node_or_null(loot_target_path)

func play_critical_bounce(target: Node2D) -> void:
	if battle_config == null:
		return
	var duration = float(battle_config.battle_rules.get("crit_bounce_duration_sec", 0.0))
	var bounce_offset = Vector2(0.0, float(battle_config.feedback_settings.get("crit_bounce_offset_y", 0.0)))
	var start_position := target.global_position
	var tween := create_tween()
	tween.tween_property(target, "global_position", start_position + bounce_offset, duration)
	tween.tween_property(target, "global_position", start_position, duration)

func spawn_and_magnet_loot(origin: Vector2, item_id: String, amount: int, source: String) -> void:
	if battle_config == null:
		return
	var loot_node := Node2D.new()
	loot_node.global_position = origin
	add_child(loot_node)

	var lift_duration = float(battle_config.projectile_settings.get("travel_time_sec", 0.2))
	var lift_offset = Vector2(0.0, float(battle_config.feedback_settings.get("loot_lift_offset_y", 0.0)))
	var tween := create_tween()
	tween.tween_property(loot_node, "global_position", origin + lift_offset, lift_duration)
	if loot_target != null:
		tween.tween_property(loot_node, "global_position", loot_target.global_position, lift_duration)
	tween.finished.connect(loot_node.queue_free)

	if has_node("/root/EconomySignals"):
		get_node("/root/EconomySignals").emit_signal("item_granted", item_id, amount, source)


func spawn_seal_capture_orb(origin_world: Vector2) -> void:
	if battle_config == null:
		return
	var frames: Resource = load("res://assets/battle_seal/light/soul_orb_frames.tres")
	if frames == null or not (frames is SpriteFrames):
		return
	var anim := AnimatedSprite2D.new()
	anim.sprite_frames = frames as SpriteFrames
	anim.play(&"default")
	anim.scale = Vector2(2.4, 2.4)
	anim.global_position = origin_world
	add_child(anim)
	var lift_duration: float = float(battle_config.projectile_settings.get("travel_time_sec", 0.2))
	var lift_offset: Vector2 = Vector2(0.0, float(battle_config.feedback_settings.get("loot_lift_offset_y", 0.0)))
	var tw := create_tween()
	tw.tween_property(anim, "global_position", origin_world + lift_offset, lift_duration)
	if loot_target != null:
		tw.tween_property(anim, "global_position", loot_target.global_position, lift_duration)
	tw.finished.connect(anim.queue_free)
