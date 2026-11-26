extends CharacterBody3D


const SPEED = 5.0
const JUMP_VELOCITY = 4.5

@export var patrol_enabled := false
@export var patrol_speed := 3.0
@export_node_path("Node3D") var patrol_route_path: NodePath
@export var patrol_loop := true
@export_range(0.02, 2.0, 0.02) var patrol_arrival_distance := 0.12

signal patrol_point_reached(index: int, point_name: String)
signal patrol_completed

var _patrol_route: Node3D
var _patrol_points: Array[Node3D] = []
var _patrol_index := 0
var _patrol_finished := false

@onready var _animation_player: AnimationPlayer = get_node_or_null("steve/AnimationPlayer") as AnimationPlayer
@onready var _left_arm: Node3D = get_node_or_null("steve/Node_17/waist/body/leftArm") as Node3D
@onready var _right_arm: Node3D = get_node_or_null("steve/Node_17/waist/body/rightArm") as Node3D
@onready var _left_leg: Node3D = get_node_or_null("steve/Node_17/waist/body/leftLeg") as Node3D
@onready var _right_leg: Node3D = get_node_or_null("steve/Node_17/waist/body/rightLeg") as Node3D

var _left_arm_rest: Vector3
var _right_arm_rest: Vector3
var _left_leg_rest: Vector3
var _right_leg_rest: Vector3
var _walk_phase := 0.0
var _attack_time := 0.0
var _swimming := false


func play_attack(duration := 0.45) -> void:
	_attack_time = max(duration, 0.05)


func set_swimming(value: bool) -> void:
	_swimming = value


func _ready() -> void:
	add_to_group("player")
	_left_arm_rest = _left_arm.rotation if _left_arm != null else Vector3.ZERO
	_right_arm_rest = _right_arm.rotation if _right_arm != null else Vector3.ZERO
	_left_leg_rest = _left_leg.rotation if _left_leg != null else Vector3.ZERO
	_right_leg_rest = _right_leg.rotation if _right_leg != null else Vector3.ZERO
	if _animation_player != null:
		_animation_player.stop()
	_setup_patrol_route()

func _setup_patrol_route() -> void:
	if not patrol_enabled:
		return
	_patrol_route = get_node_or_null(patrol_route_path) as Node3D
	if _patrol_route == null:
		return
	_patrol_points.clear()
	for child in _patrol_route.get_children():
		var point := child as Node3D
		if point != null:
			_patrol_points.append(point)


func _patrol_physics(delta: float) -> void:
	if _patrol_finished:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	if _patrol_points.is_empty():
		velocity = Vector3.ZERO
		return

	var target := _patrol_points[_patrol_index].global_position
	var flat_target := Vector3(target.x, global_position.y, target.z)
	var to_target := flat_target - global_position

	if to_target.length() <= patrol_arrival_distance:
		global_position = Vector3(target.x, global_position.y, target.z)
		velocity.x = 0.0
		velocity.z = 0.0
		patrol_point_reached.emit(_patrol_index, _patrol_points[_patrol_index].name)

		if _patrol_index < _patrol_points.size() - 1:
			_patrol_index += 1
		elif patrol_loop:
			_patrol_index = 0
		else:
			_patrol_finished = true
			patrol_completed.emit()
		return

	var direction := to_target.normalized()
	velocity.x = direction.x * patrol_speed
	velocity.z = direction.z * patrol_speed

	var look_direction := Vector3(direction.x, 0.0, direction.z)
	if look_direction.length() > 0.01:
		rotation.y = lerp_angle(rotation.y, atan2(-look_direction.x, -look_direction.z), 8.0 * delta)


func _update_body_animation(delta: float) -> void:
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var moving := horizontal_speed > 0.35
	if moving:
		_walk_phase += delta * clamp(horizontal_speed * 1.8, 3.0, 10.0)
	else:
		_walk_phase = lerpf(_walk_phase, 0.0, 1.0 - exp(-delta * 4.0))

	_attack_time = maxf(_attack_time - delta, 0.0)
	var walk_swing := sin(_walk_phase) if moving else 0.0
	var idle_swing := sin(Time.get_ticks_msec() * 0.002) * 0.025

	var left_arm_pose := _left_arm_rest
	var right_arm_pose := _right_arm_rest
	var left_leg_pose := _left_leg_rest
	var right_leg_pose := _right_leg_rest

	if moving and not _swimming:
		left_arm_pose.x += walk_swing * 0.48
		right_arm_pose.x -= walk_swing * 0.48
		left_leg_pose.x -= walk_swing * 0.38
		right_leg_pose.x += walk_swing * 0.38
	else:
		left_arm_pose.x += idle_swing
		right_arm_pose.x -= idle_swing

	if not is_on_floor() and not _swimming:
		left_arm_pose.x = lerpf(left_arm_pose.x, _left_arm_rest.x - 0.55, 0.25)
		right_arm_pose.x = lerpf(right_arm_pose.x, _right_arm_rest.x - 0.55, 0.25)
		left_leg_pose.x = lerpf(left_leg_pose.x, _left_leg_rest.x + 0.25, 0.18)
		right_leg_pose.x = lerpf(right_leg_pose.x, _right_leg_rest.x - 0.25, 0.18)

	if _swimming:
		var swim_swing := sin(_walk_phase * 1.4) * 0.85
		left_arm_pose.x = _left_arm_rest.x - swim_swing
		right_arm_pose.x = _right_arm_rest.x + swim_swing
		left_leg_pose.x = _left_leg_rest.x + sin(_walk_phase) * 0.25
		right_leg_pose.x = _right_leg_rest.x - sin(_walk_phase) * 0.25

	if _attack_time > 0.0:
		var attack_progress: float = 1.0 - clamp(_attack_time / 0.45, 0.0, 1.0)
		var strike: float = sin(attack_progress * PI)
		right_arm_pose.x = lerpf(right_arm_pose.x, _right_arm_rest.x - 1.45, strike)

	if _left_arm != null:
		_left_arm.rotation = _left_arm.rotation.lerp(left_arm_pose, 1.0 - exp(-delta * 12.0))
	if _right_arm != null:
		_right_arm.rotation = _right_arm.rotation.lerp(right_arm_pose, 1.0 - exp(-delta * 12.0))
	if _left_leg != null:
		_left_leg.rotation = _left_leg.rotation.lerp(left_leg_pose, 1.0 - exp(-delta * 10.0))
	if _right_leg != null:
		_right_leg.rotation = _right_leg.rotation.lerp(right_leg_pose, 1.0 - exp(-delta * 10.0))


func _physics_process(delta: float) -> void:
	_update_body_animation(delta)
	# Add the gravity.
	if not is_on_floor():
		velocity += get_gravity() * delta

	if patrol_enabled:
		if not is_on_floor():
			_patrol_physics(delta)
		else:
			_patrol_physics(delta)
		move_and_slide()
		return

	# Handle jump.
	if Input.is_action_just_pressed("ui_accept") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	# El movimiento se alinea con la cámara isométrica actual, no con el mundo.
	var input_dir: Vector2 = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var wasd_dir := Vector2(
		float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
		float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W))
	)
	input_dir = (input_dir + wasd_dir).limit_length()
	var direction := Vector3.ZERO
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var camera_right := camera.global_transform.basis.x
		var camera_forward := -camera.global_transform.basis.z
		camera_right.y = 0.0
		camera_forward.y = 0.0
		direction = (camera_right.normalized() * input_dir.x - camera_forward.normalized() * input_dir.y).normalized()
	if direction:
		velocity.x = direction.x * SPEED
		velocity.z = direction.z * SPEED
	else:
		velocity.x = move_toward(velocity.x, 0, SPEED)
		velocity.z = move_toward(velocity.z, 0, SPEED)

	move_and_slide()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_pressed() and not event.is_echo() and event.keycode == KEY_F:
		play_attack()
