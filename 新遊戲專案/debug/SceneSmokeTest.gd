extends SceneTree

var MUST_LOAD_SCENES: Array[String] = [
	"res://scenes/BattleScene.tscn",
	"res://scenes/battle/StageTemplate.tscn",
	"res://scenes/battle/BattleHUD.tscn",
	"res://scenes/battle/SealingSystem.tscn",
	"res://scenes/battle/VFXManager.tscn",
]

var MUST_INSTANTIATE_SCENES: Array[String] = [
	"res://scenes/battle/BattleHUD.tscn",
	"res://scenes/battle/SealingSystem.tscn",
	"res://scenes/battle/VFXManager.tscn",
	"res://scenes/battle/actors/BattleActor2D.tscn",
	"res://scenes/battle/layout/BattleGrid.tscn",
	"res://scenes/battle/StageTemplate.tscn",
]
var _bgm_manager: Node


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("[SceneSmokeTest] START")
	_bgm_manager = root.get_node_or_null("/root/BgmManager")
	if _bgm_manager != null and _bgm_manager.has_method("set_test_mode_silent"):
		_bgm_manager.call("set_test_mode_silent", true)
	var ok: bool = true
	for scene_path in MUST_LOAD_SCENES:
		ok = _assert_scene_loads(scene_path) and ok
	for scene_path in MUST_INSTANTIATE_SCENES:
		var scene_ok: bool = await _assert_scene_instantiates(scene_path)
		ok = scene_ok and ok
	if ok:
		print("[SceneSmokeTest] SUCCESS")
		await _cleanup_before_exit()
		quit(0)
	else:
		print("[SceneSmokeTest] FAIL")
		await _cleanup_before_exit()
		quit(1)


func _assert_scene_loads(scene_path: String) -> bool:
	if not ResourceLoader.exists(scene_path):
		print("[SceneSmokeTest] FAIL missing: %s" % scene_path)
		return false
	var ps: PackedScene = load(scene_path) as PackedScene
	if ps == null:
		print("[SceneSmokeTest] FAIL load packed scene: %s" % scene_path)
		return false
	print("[SceneSmokeTest] OK load: %s" % scene_path)
	return true


func _assert_scene_instantiates(scene_path: String) -> bool:
	var ps: PackedScene = load(scene_path) as PackedScene
	if ps == null:
		print("[SceneSmokeTest] FAIL instantiate load: %s" % scene_path)
		return false
	var inst: Node = ps.instantiate()
	if inst == null:
		print("[SceneSmokeTest] FAIL instantiate null: %s" % scene_path)
		return false
	root.add_child(inst)
	await process_frame
	inst.queue_free()
	await process_frame
	print("[SceneSmokeTest] OK instantiate: %s" % scene_path)
	return true


func _cleanup_before_exit() -> void:
	if _bgm_manager != null and _bgm_manager.has_method("_release_players_for_shutdown"):
		_bgm_manager.call("_release_players_for_shutdown")
	if _bgm_manager != null and _bgm_manager.has_method("set_test_mode_silent"):
		_bgm_manager.call("set_test_mode_silent", false)
	await process_frame
	await process_frame
