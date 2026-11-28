extends CharacterBody2D
class_name Player

signal died

@export var max_hp: float = 100.0
@export_file("*.png", "*.webp", "*.jpg") var sprite_path: String = "res://assets/leftcircle.png"
@export var move_speed: float = 220.0
@export var acceleration: float = 1500.0  
@export var friction: float = 1700.0 
@export var turn_boost: float = 1.5  
@export var collision_radius: float = 20.0
@export var sprite_height: float = 64.0
@export var art_faces_right: bool = true
@export var color: Color = Color("4fc3f7")

var hp: float = 100.0
var dead: bool = false
var can_move: bool = true  
var lunge: Vector2 = Vector2.ZERO
var hurt_flash: float = 0.0
var heal_flash: float = 0.0
var beat_pulse: float = 0.0
var sprite: Texture2D = null
var looking_left: bool = false
var walk_t: float = 0.0


func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	hp = max_hp
	if ResourceLoader.exists(sprite_path):
		sprite = load(sprite_path)
	var shape: CollisionShape2D = CollisionShape2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = collision_radius
	shape.shape = circle
	add_child(shape)
	Conductor.beat.connect(_on_beat)


func _on_beat(_beat_number: int) -> void:
	if not can_move: 
		beat_pulse = 1.0


func _physics_process(delta: float) -> void:
	var dir: Vector2 = Vector2.ZERO
	if can_move and not dead:
		dir.x = float(Input.is_physical_key_pressed(KEY_D) or Input.is_action_pressed("ui_right")) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_action_pressed("ui_left"))
		dir.y = float(Input.is_physical_key_pressed(KEY_S) or Input.is_action_pressed("ui_down")) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"))
		dir = dir.limit_length(1.0)

	var wanted: Vector2 = dir * move_speed
	var rate: float = friction
	if dir != Vector2.ZERO:
		rate = acceleration
		if velocity.dot(wanted) < 0.0:
			rate *= turn_boost
	velocity = velocity.move_toward(wanted, rate * delta)
	move_and_slide()

	if absf(velocity.x) > 8.0:
		looking_left = velocity.x < 0.0


func face(target_pos: Vector2) -> void:
	looking_left = target_pos.x < global_position.x
	queue_redraw()


func _process(delta: float) -> void:
	lunge = lunge.lerp(Vector2.ZERO, 1.0 - exp(-18.0 * delta))
	hurt_flash = maxf(0.0, hurt_flash - delta * 5.0)
	heal_flash = maxf(0.0, heal_flash - delta * 3.0)
	beat_pulse = maxf(0.0, beat_pulse - delta * 4.0)
	walk_t += delta * 14.0 * clampf(velocity.length() / move_speed, 0.0, 1.0)
	queue_redraw()


func attack_toward(target_pos: Vector2) -> void:
	lunge = (target_pos - global_position).normalized() * 24.0


func take_hit(amount: float) -> void:
	if dead:
		return
	hp = maxf(0.0, hp - amount)
	hurt_flash = 1.0
	if hp <= 0.0:
		dead = true
		died.emit()


func heal(amount: float) -> void:
	if dead:
		return
	hp = minf(max_hp, hp + amount)
	heal_flash = 1.0


func _draw() -> void:
	var moving: float = clampf(velocity.length() / move_speed, 0.0, 1.0)
	var bob: Vector2 = Vector2(0.0, -absf(sin(walk_t)) * 4.0 * moving)
	var squash: float = 1.0 + 0.05 * sin(walk_t * 2.0) * moving

	draw_set_transform(Vector2(0.0, collision_radius * 0.9), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, collision_radius * (1.0 - 0.12 * absf(sin(walk_t)) * moving), Color(0, 0, 0, 0.3))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	var tint: Color = Color(1.0, 1.0 - 0.7 * hurt_flash, 1.0 - 0.7 * hurt_flash)
	tint = tint.lerp(Color(0.5, 1.0, 0.55), 0.6 * heal_flash)
	if sprite != null:
		var h: float = sprite_height * (1.0 + 0.12 * beat_pulse)
		var w: float = h * float(sprite.get_width()) / float(sprite.get_height())
		var flip: bool = looking_left == art_faces_right
		draw_set_transform(lunge + bob, 0.0, Vector2((-1.0 if flip else 1.0) / squash, squash))
		draw_texture_rect(sprite, Rect2(-w * 0.5, -h * 0.5, w, h), false, tint)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		var r: float = collision_radius + 5.0 * beat_pulse
		draw_circle(lunge + bob, r, color.lerp(tint, 0.5))
		var eye: Vector2 = Vector2(-6.0 if looking_left else 6.0, -4.0)
		draw_circle(lunge + bob + eye, 3.5, Color(0.1, 0.1, 0.2))
