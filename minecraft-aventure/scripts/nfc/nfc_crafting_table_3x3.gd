@tool
class_name NfcCraftingTable3x3
extends Area3D

signal table_activated
signal table_deactivated
signal grid_changed(grid: Array[String])
signal item_placed(index: int, item_id: String, reader_id: int)

@export_range(1, 9, 1) var reader_row1_col1 := 1
@export_range(1, 9, 1) var reader_row1_col2 := 2
@export_range(1, 9, 1) var reader_row1_col3 := 3
@export_range(1, 9, 1) var reader_row2_col1 := 4
@export_range(1, 9, 1) var reader_row2_col2 := 5
@export_range(1, 9, 1) var reader_row2_col3 := 6
@export_range(1, 9, 1) var reader_row3_col1 := 7
@export_range(1, 9, 1) var reader_row3_col2 := 8
@export_range(1, 9, 1) var reader_row3_col3 := 9

@export var auto_activate_on_enter := true
@export var return_camera_on_exit := true
@export var clear_grid_on_exit := false
@export var overlay_visible_by_default := false
@export_range(0.1, 2.0, 0.05) var player_attack_duration := 0.45

@onready var craft_camera: Camera3D = $CraftCamera
@onready var grid_root: Node3D = $GridSlots

var active := false
var _grid: Array[String] = ["", "", "", "", "", "", "", "", ""]
var _previous_camera: Camera3D
var _overlay: CanvasLayer
var _grid_labels: Array[Label] = []
var _status_label: Label
var _catalog: Dictionary = {}
var _players_in_table: Array[CharacterBody3D] = []


func _ready() -> void:
	_load_catalog()
	_build_overlay()
	if overlay_visible_by_default:
		activate()
	if not Engine.is_editor_hint():
		NfcHttp.item_received.connect(_on_item_received)


func activate() -> void:
	if active:
		return
	active = true
	_previous_camera = get_viewport().get_camera_3d()
	if craft_camera != null:
		craft_camera.look_at(global_position + Vector3.UP * 0.55, Vector3.UP)
		craft_camera.make_current()
	if _overlay != null:
		_overlay.visible = true
	table_activated.emit()
	_update_overlay()


func deactivate() -> void:
	if not active:
		return
	active = false
	if _overlay != null:
		_overlay.visible = false
	if is_instance_valid(_previous_camera):
		_previous_camera.make_current()
	if clear_grid_on_exit:
		clear_grid()
	table_deactivated.emit()


func get_grid() -> Array[String]:
	return _grid.duplicate()


func get_item(index: int) -> String:
	if index < 0 or index >= _grid.size():
		return ""
	return _grid[index]


func set_cell_item(index: int, item_id: String) -> void:
	if index < 0 or index >= _grid.size():
		push_warning("NfcCraftingTable3x3: índice fuera de rango: %d" % index)
		return
	_grid[index] = item_id
	_refresh_cell(index)
	grid_changed.emit(get_grid())
	_update_overlay()


func clear_cell(index: int) -> void:
	set_cell_item(index, "")


func clear_grid() -> void:
	for index in range(_grid.size()):
		_grid[index] = ""
		_refresh_cell(index)
	grid_changed.emit(get_grid())
	_update_overlay()


func reader_for_cell(index: int) -> int:
	var readers := [
		reader_row1_col1, reader_row1_col2, reader_row1_col3,
		reader_row2_col1, reader_row2_col2, reader_row2_col3,
		reader_row3_col1, reader_row3_col2, reader_row3_col3,
	]
	return readers[index] if index >= 0 and index < readers.size() else 0


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		var player := body as CharacterBody3D
		if player != null and not _players_in_table.has(player):
			_players_in_table.append(player)
		if auto_activate_on_enter:
			activate()


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group("player"):
		var player := body as CharacterBody3D
		if player != null:
			_players_in_table.erase(player)
		if return_camera_on_exit:
			deactivate()


func _on_item_received(item_id: String, reader_id: int, _item: Dictionary) -> void:
	if not active:
		return
	_trigger_player_attacks()
	for index in range(9):
		if reader_for_cell(index) == reader_id:
			set_cell_item(index, item_id)
			item_placed.emit(index, item_id, reader_id)
			if _status_label != null:
				_status_label.text = "Celda %d-%d: %s (lector %d)" % [
					index / 3 + 1,
					index % 3 + 1,
					_item_name(item_id),
					reader_id,
				]
			return
	if _status_label != null:
		_status_label.text = "Lectura del lector %d sin celda asignada." % reader_id


func _load_catalog() -> void:
	var file := FileAccess.open("res://data/items.json", FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		_catalog = parsed


func _item_name(item_id: String) -> String:
	var found: Variant = _catalog.get(item_id, {})
	var item: Dictionary = found if found is Dictionary else {}
	return str(item.get("name", item_id if not item_id.is_empty() else "Vacío"))


func _item_color(item_id: String) -> Color:
	var found: Variant = _catalog.get(item_id, {})
	var item: Dictionary = found if found is Dictionary else {}
	match str(item.get("type", "")):
		"wood", "sticks", "crafting_table":
			return Color("#a66a38")
		"stone", "coal":
			return Color("#6d7476")
		"iron", "iron_pickaxe":
			return Color("#bfcbd2")
		"gold_ingot":
			return Color("#e6c229")
		"diamond":
			return Color("#48d7d1")
		_:
			return Color("#d7d0bd")


func refresh_grid() -> void:
	for index in range(_grid.size()):
		_refresh_cell(index)


func _refresh_cell(index: int) -> void:
	if grid_root == null:
		return
	var marker := grid_root.get_node_or_null("Slot%d" % (index + 1)) as Marker3D
	if marker == null:
		return
	for child in marker.get_children():
		child.queue_free()

	var item_id := _grid[index]
	if item_id.is_empty():
		return

	var cube := MeshInstance3D.new()
	cube.name = "Item_%s" % item_id
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.55, 0.55, 0.55)
	cube.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = _item_color(item_id)
	material.roughness = 0.65
	cube.material_override = material
	cube.position.y = 0.38
	marker.add_child(cube)

	var label := Label3D.new()
	label.name = "ItemLabel"
	label.text = _item_name(item_id)
	label.font_size = 34
	label.pixel_size = 0.006
	label.outline_size = 8
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 1.0
	marker.add_child(label)


func build_overlay() -> void:
	_build_overlay()


func _build_overlay() -> void:
	if Engine.is_editor_hint():
		return
	_overlay = CanvasLayer.new()
	_overlay.name = "CraftingOverlay"
	_overlay.layer = 100
	_overlay.visible = overlay_visible_by_default
	add_child(_overlay)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	panel.offset_left = -310.0
	panel.offset_top = -220.0
	panel.offset_right = -30.0
	panel.offset_bottom = 220.0
	_overlay.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	margin.add_child(layout)

	var title := Label.new()
	title.text = "Mesa de crafteo 3 × 3"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(title)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	layout.add_child(grid)

	for index in range(9):
		var cell := Label.new()
		cell.custom_minimum_size = Vector2(78, 78)
		cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cell.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		grid.add_child(cell)
		_grid_labels.append(cell)

	_status_label = Label.new()
	_status_label.text = "Entrá al área para activar la mesa."
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(250, 48)
	layout.add_child(_status_label)

	var clear_button := Button.new()
	clear_button.text = "Limpiar cuadrícula"
	clear_button.pressed.connect(clear_grid)
	layout.add_child(clear_button)
	_update_overlay()


func _update_overlay() -> void:
	for index in range(_grid_labels.size()):
		var item_id := _grid[index]
		var reader_id := reader_for_cell(index)
		_grid_labels[index].text = "[%d]\n%s" % [reader_id, _item_name(item_id)]


func _trigger_player_attacks() -> void:
	for player in _players_in_table:
		if is_instance_valid(player) and player.has_method("play_attack"):
			player.play_attack(player_attack_duration)
