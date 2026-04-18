extends Resource
class_name MonsterResource

@export var monster_id: String = ""
@export var display_name: String = ""
@export_enum("fire", "water", "wood", "neutral") var attribute: String = "neutral"

@export var base_stats: Dictionary = {
	"hp": 0,
	"atk": 0,
	"def": 0,
	"speed": 0,
	"crit_rate": 0.0,
	"crit_damage": 1.5
}

@export var skills: Array[Dictionary] = []

@export_file("*.tres") var sprite_frames_path: String = ""
@export var is_boss: bool = false

## 戰鬥封印：是否可封印、殘血門檻、基礎成功率（僅與當前血量比例加算；屬性／天氣不影響）。
@export var sealable: bool = false
@export_range(0.01, 1.0, 0.01) var seal_hp_threshold: float = 0.35
@export_range(0.0, 1.0, 0.01) var base_capture_rate: float = 0.35
## 封印成功後入庫的寵物 `.tres`（用於 `form_id` 與精華 `item_id`）。
@export_file("*.tres") var capture_pet_resource_path: String = ""

# is_boss=true 時由戰鬥系統決定啟用下列能力，不在 Resource 內硬寫行為。
@export var boss_flags: Dictionary = {
	"has_cut_in": true,
	"has_special_windup": true,
	"interruptible_by_cc_ultimate": true
}
