extends Node
class_name BuffSystem

const MAX_DAMAGE_BONUS := 0.60
const MAX_DAMAGE_REDUCTION := 0.40
const MAX_CC_EXTENSION := 0.50
const MAX_CRIT_RATE := 0.75
const MAX_COOLDOWN_REDUCTION := 0.50
const MAX_HP_MAX_BONUS := 1.00
const MAX_REGEN_PER_SEC := 0.10
const MAX_REGEN_DURATION_SEC := 30.0
const MAX_CONTROL_IMMUNITY_SEC := 20.0
const MAX_ATK_SPEED_BONUS := 0.80
const MAX_STATUS_RESIST := 0.80
const MAX_EVADE_CHANCE := 0.60
const MAX_ON_HIT_BURST := 0.50
const MAX_STAGGER_RESIST := 0.80
const MAX_PARTY_REGEN_PER_SEC := 0.08
const MAX_ALL_STATS_BONUS := 0.40
const MAX_SEAL_CAPTURE_RATE_FLAT := 0.50
const GLUTTON_MULTIPLIER := 1.30

# item_id -> profile dictionary.
# `buff_profiles` can override any default profile by item_id.
const DEFAULT_ELIXIR_PROFILES := {
	"sunflare_adrenaline": {"damage_pct": 0.18},
	"resonance_metallic_syrup": {"damage_pct": 0.12, "crit_rate_flat": 0.08},
	"emerald_scale_shield_brew": {"damage_reduction_pct": 0.22},
	"mirror_note_concerto": {"crit_rate_flat": 0.12},
	"frost_fire_harmony_dew": {"damage_pct": 0.10, "damage_reduction_pct": 0.10},
	"emerald_steel_fortificator": {"damage_reduction_pct": 0.16},
	"void_magma_pressure": {"damage_pct": 0.20},
	"fantasy_sun_nectar": {"damage_reduction_pct": 0.18},
	"crystal_vine_glaze": {"damage_reduction_pct": 0.15},
	"dessert_tonic": {"damage_pct": 0.08, "crit_rate_flat": 0.04},
	"aurora_chrono_elixir": {"cooldown_reduction_pct": 0.25},
	"pulsing_thorn_vitality": {"hp_max_pct": 0.25},
	"glass_slime_regeneration": {"regen_pct_per_sec": 0.02, "regen_duration_sec": 12.0},
	"unyielding_bone_essence": {"control_immunity_sec": 8.0},
	"phantom_wind_nectar": {"atk_speed_pct": 0.25},
	"void_starfall_panacea": {"random_dual_buff": true, "random_pool": ["damage_pct", "crit_rate_flat", "damage_reduction_pct", "atk_speed_pct"]},
	"moonlight_steel_heart_ointment": {"status_resist_pct": 0.40},
	"mirrored_mist_ghost_jelly": {"evade_chance_pct": 0.18},
	"dream_fire_burst_powder": {"damage_pct": 0.16, "on_hit_burst_pct": 0.10},
	"abyssal_magma_tonic": {"stagger_resist_pct": 0.50},
	"rainbow_silk_fizz": {"party_regen_pct_per_sec": 0.015},
	"ancient_sunlight_essence": {"all_stats_pct": 0.15},
	"thorn_gear_pulse_oil": {"regen_pct_per_sec": 0.015, "damage_reduction_pct": 0.08},
	"glass_bone_marrow": {"status_resist_pct": 0.35},
	"sub_zero_time_glaze": {"cooldown_reduction_pct": 0.12, "atk_speed_pct": 0.12},
	## 封印靈藥：僅增加封印最終成功率（加算後 clamp 0~1）。
	"soul_chain_binding_dew": {"seal_capture_rate_flat": 0.12}
}

@export var buff_profiles: Dictionary = {}

func calculate_prebattle_modifiers(selected_item_ids: PackedStringArray, personality: String) -> Dictionary:
	var damage_bonus := 0.0
	var damage_reduction := 0.0
	var cc_extension := 0.0
	var crit_rate_bonus := 0.0
	var cooldown_reduction := 0.0
	var hp_max_bonus := 0.0
	var regen_pct_per_sec := 0.0
	var regen_duration_sec := 0.0
	var control_immunity_sec := 0.0
	var atk_speed_bonus := 0.0
	var status_resist_bonus := 0.0
	var evade_chance_bonus := 0.0
	var on_hit_burst_bonus := 0.0
	var stagger_resist_bonus := 0.0
	var party_regen_pct_per_sec := 0.0
	var all_stats_bonus := 0.0
	var seal_capture_rate_flat := 0.0
	var has_random_dual_buff := false
	var random_pool: PackedStringArray = PackedStringArray()

	for item_id in selected_item_ids:
		var profile := _profile_for_item(item_id)
		damage_bonus += float(profile.get("damage_pct", 0.0))
		damage_reduction += float(profile.get("damage_reduction_pct", 0.0))
		cc_extension += float(profile.get("cc_duration_pct", 0.0))
		crit_rate_bonus += float(profile.get("crit_rate_flat", 0.0))
		cooldown_reduction += float(profile.get("cooldown_reduction_pct", 0.0))
		hp_max_bonus += float(profile.get("hp_max_pct", 0.0))
		regen_pct_per_sec += float(profile.get("regen_pct_per_sec", 0.0))
		regen_duration_sec += float(profile.get("regen_duration_sec", 0.0))
		control_immunity_sec += float(profile.get("control_immunity_sec", 0.0))
		atk_speed_bonus += float(profile.get("atk_speed_pct", 0.0))
		status_resist_bonus += float(profile.get("status_resist_pct", 0.0))
		evade_chance_bonus += float(profile.get("evade_chance_pct", 0.0))
		on_hit_burst_bonus += float(profile.get("on_hit_burst_pct", 0.0))
		stagger_resist_bonus += float(profile.get("stagger_resist_pct", 0.0))
		party_regen_pct_per_sec += float(profile.get("party_regen_pct_per_sec", 0.0))
		all_stats_bonus += float(profile.get("all_stats_pct", 0.0))
		seal_capture_rate_flat += float(profile.get("seal_capture_rate_flat", 0.0))

		has_random_dual_buff = has_random_dual_buff or bool(profile.get("random_dual_buff", false))
		var profile_pool = profile.get("random_pool", [])
		if profile_pool is Array:
			for entry in profile_pool:
				var key := String(entry)
				if not key.is_empty() and not random_pool.has(key):
					random_pool.append(key)

	if personality == "glutton":
		damage_bonus = _scaled_by_glutton(damage_bonus)
		damage_reduction = _scaled_by_glutton(damage_reduction)
		cc_extension = _scaled_by_glutton(cc_extension)
		crit_rate_bonus = _scaled_by_glutton(crit_rate_bonus)
		cooldown_reduction = _scaled_by_glutton(cooldown_reduction)
		hp_max_bonus = _scaled_by_glutton(hp_max_bonus)
		regen_pct_per_sec = _scaled_by_glutton(regen_pct_per_sec)
		regen_duration_sec = _scaled_by_glutton(regen_duration_sec)
		control_immunity_sec = _scaled_by_glutton(control_immunity_sec)
		atk_speed_bonus = _scaled_by_glutton(atk_speed_bonus)
		status_resist_bonus = _scaled_by_glutton(status_resist_bonus)
		evade_chance_bonus = _scaled_by_glutton(evade_chance_bonus)
		on_hit_burst_bonus = _scaled_by_glutton(on_hit_burst_bonus)
		stagger_resist_bonus = _scaled_by_glutton(stagger_resist_bonus)
		party_regen_pct_per_sec = _scaled_by_glutton(party_regen_pct_per_sec)
		all_stats_bonus = _scaled_by_glutton(all_stats_bonus)
		seal_capture_rate_flat = _scaled_by_glutton(seal_capture_rate_flat)

	return {
		"damage_pct": clampf(damage_bonus, 0.0, MAX_DAMAGE_BONUS),
		"damage_reduction_pct": clampf(damage_reduction, 0.0, MAX_DAMAGE_REDUCTION),
		"cc_duration_pct": clampf(cc_extension, 0.0, MAX_CC_EXTENSION),
		"crit_rate_flat": clampf(crit_rate_bonus, 0.0, MAX_CRIT_RATE),
		"cooldown_reduction_pct": clampf(cooldown_reduction, 0.0, MAX_COOLDOWN_REDUCTION),
		"hp_max_pct": clampf(hp_max_bonus, 0.0, MAX_HP_MAX_BONUS),
		"regen_pct_per_sec": clampf(regen_pct_per_sec, 0.0, MAX_REGEN_PER_SEC),
		"regen_duration_sec": clampf(regen_duration_sec, 0.0, MAX_REGEN_DURATION_SEC),
		"control_immunity_sec": clampf(control_immunity_sec, 0.0, MAX_CONTROL_IMMUNITY_SEC),
		"atk_speed_pct": clampf(atk_speed_bonus, 0.0, MAX_ATK_SPEED_BONUS),
		"status_resist_pct": clampf(status_resist_bonus, 0.0, MAX_STATUS_RESIST),
		"evade_chance_pct": clampf(evade_chance_bonus, 0.0, MAX_EVADE_CHANCE),
		"on_hit_burst_pct": clampf(on_hit_burst_bonus, 0.0, MAX_ON_HIT_BURST),
		"stagger_resist_pct": clampf(stagger_resist_bonus, 0.0, MAX_STAGGER_RESIST),
		"party_regen_pct_per_sec": clampf(party_regen_pct_per_sec, 0.0, MAX_PARTY_REGEN_PER_SEC),
		"all_stats_pct": clampf(all_stats_bonus, 0.0, MAX_ALL_STATS_BONUS),
		"seal_capture_rate_flat": clampf(seal_capture_rate_flat, 0.0, MAX_SEAL_CAPTURE_RATE_FLAT),
		"random_dual_buff": has_random_dual_buff,
		"random_pool": random_pool
	}


func _profile_for_item(item_id: String) -> Dictionary:
	var defaults: Dictionary = DEFAULT_ELIXIR_PROFILES.get(item_id, {})
	var overrides: Dictionary = buff_profiles.get(item_id, {})
	if overrides.is_empty():
		return defaults
	var merged := defaults.duplicate(true)
	for key in overrides.keys():
		merged[key] = overrides[key]
	return merged


func _scaled_by_glutton(value: float) -> float:
	return value * GLUTTON_MULTIPLIER
