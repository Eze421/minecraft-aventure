extends Node3D

@export var half_size := 8
@export var grass_item := 1
@export var cell_size := 2.0

@onready var ground: GridMap = $Ground
@onready var player: CharacterBody3D = $Player
@onready var camera: CinematicCamera = $Player/Camera3D
@onready var crafting_table: NfcCraftingTable3x3 = $CraftingTable


func _ready() -> void:
	ground.cell_size = Vector3.ONE * cell_size
	ground.mesh_library = load("res://tiles/Bloques.tres")
	ground.clear()
	for x in range(-half_size, half_size + 1):
		for z in range(-half_size, half_size + 1):
			ground.set_cell_item(Vector3i(x, -1, z), grass_item)

	if not player.patrol_point_reached.is_connected(_on_patrol_point_reached):
		player.patrol_point_reached.connect(_on_patrol_point_reached)
	if not player.patrol_completed.is_connected(_on_patrol_completed):
		player.patrol_completed.connect(_on_patrol_completed)
	call_deferred("_show_overview")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		match event.keycode:
			KEY_0:
				camera.return_to_follow()
			KEY_1:
				_show_overview()
			KEY_2:
				_switch_to_shot("RoutePoint1")
			KEY_3:
				_switch_to_shot("RoutePoint2")
			KEY_4:
				_switch_to_shot("RoutePoint3")
			KEY_5:
				_switch_to_shot("RoutePoint4")
			KEY_6:
				activate_crafting_table()
			KEY_7:
				deactivate_crafting_table()


func _show_overview() -> void:
	_switch_to_shot("RouteOverview")


func _on_patrol_point_reached(index: int, _point_name: String) -> void:
	_switch_to_shot("RoutePoint%d" % (index + 1))


func _on_patrol_completed() -> void:
	if camera != null:
		camera.return_to_follow()


func _switch_to_shot(shot_name: String) -> void:
	if camera == null:
		push_warning("GrassRouteScene: no se encontró la CinematicCamera del jugador.")
		return
	var shot := get_node_or_null("CinematicShots/%s" % shot_name) as CinematicShot
	if shot == null:
		push_warning("GrassRouteScene: no existe el plano '%s'." % shot_name)
		return
	camera.play_shot(shot)


func activate_crafting_table() -> void:
	if crafting_table != null:
		crafting_table.activate()


func deactivate_crafting_table() -> void:
	if crafting_table != null:
		crafting_table.deactivate()
