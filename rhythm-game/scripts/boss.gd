class_name Boss
extends Enemy

signal phase_changed(phase: int)

@export var boss_name: String = "Boss"
@export var gimmick: String = "none"  
@export var phase_thresholds: Array = [0.66, 0.33]  
@export var phase_chart_dirs: Array = []  
@export var minion_type: String = ""   
@export var minions_per_phase: int = 2
@export var reward: Dictionary = {"type": "max_hp", "amount": 20}
@export var enrage_damage_mult: float = 1.75
@export var leech_heal: float = 4.0
@export var restart_chart_on_phase: bool = true
@export var phase_events: Array = []
@export var phase_death_note_chance: Array = [] 

var phase: int = 0


func _init() -> void:
	max_hp = 300.0
	collision_radius = 34.0
	sprite_height = 112.0
	chase_speed = 55.0
	aggro_radius = 420.0
	color = Color("b8458e")

func damage_taken(amount: float, judgment: String) -> float:
	if gimmick == "armor":
		match judgment:
			"Perfect":
				return amount
			"Good":
				return amount * 0.5
			_:
				return 0.0
	return amount

func damage_to_player(amount: float) -> float:
	if gimmick == "enrage" and phase >= 1:
		return amount * enrage_damage_mult
	return amount

func on_player_miss() -> float:
	if gimmick == "leech" and not dead:
		var before: float = hp
		hp = minf(max_hp, hp + leech_heal)
		return hp - before
	return 0.0


func take_hit(amount: float) -> void:
	super(amount)
	if dead:
		return
	var fraction: float = hp / max_hp
	while phase < phase_thresholds.size() and fraction <= float(phase_thresholds[phase]):
		phase += 1
		if phase - 1 < phase_chart_dirs.size(): 
			chart_dir = str(phase_chart_dirs[phase - 1])
			chart_pool.clear()
			random_chart = true
			_last_chart = ""
		phase_changed.emit(phase)

func battle_options() -> Dictionary:
	var events: Array = chart_events.duplicate()
	if phase < phase_events.size() and phase_events[phase] is Array:
		events.append_array(phase_events[phase])
	var chance: float = death_note_chance
	if phase < phase_death_note_chance.size():
		chance = float(phase_death_note_chance[phase])
	return {"events": events, "death_note_chance": chance}


func phase_message() -> String:
	if minion_type != "":
		return "%s CALLS FOR HELP!" % boss_name.to_upper()
	if gimmick == "enrage":
		return "%s IS ENRAGED!" % boss_name.to_upper()
	return "%s: PHASE %d" % [boss_name.to_upper(), phase + 1]


func intro_text() -> String:
	var tagline: String = ""
	match gimmick:
		"enrage":
			tagline = "hits harder when hurt"
		"leech":
			tagline = "heals when you miss"
		"armor":
			tagline = "Bad hits bounce off"
	if tagline == "":
		return "BOSS: %s" % boss_name.to_upper()
	return "BOSS: %s  -  %s" % [boss_name.to_upper(), tagline]
