@tool
class_name NfcCraftingTable3x3
extends Area3D

signal table_activated
signal table_deactivated
signal grid_changed(grid: Array[String])
signal item_placed(index: int, item_id: String, reader_id: int)
signal recipe_matched(recipe_id: String, result_item_id: String)
signal recipe_failed(recipe_id: String)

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
var _grid_icons: Array[TextureRect] = []
var _status_label: Label
var _catalog: Dictionary = {}
var _players_in_table: Array[CharacterBody3D] = []
var _recipes: Dictionary = {}
var _result_icon: TextureRect
var _result_label: Label
var selected_recipe_id := ""
var configured_recipe_id := ""

var _invalid_timers: Array[Timer] = [null, null, null, null, null, null, null, null, null]
var _invalid_cells: Dictionary = {}


func _get_property_list() -> Array[Dictionary]:
	_load_recipes_for_inspector()
	var options: PackedStringArray = PackedStringArray()
	var recipe_ids := _recipes.keys()
	recipe_ids.sort()
	for recipe_id in recipe_ids:
		var found: Variant = _recipes.get(recipe_id, {})
		var recipe: Dictionary = found if found is Dictionary else {}
		options.append("%s:%s" % [str(recipe.get("name", recipe_id)), str(recipe_id)])
	if options.is_empty():
		options.append("Ninguna:")
	return [{
		"name": "Receta/Receta asignada",
		"type": TYPE_STRING,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": ",".join(options),
		"usage": PROPERTY_USAGE_DEFAULT,
	}]


func _get(property: StringName) -> Variant:
	if property == &"Receta/Receta asignada":
		return configured_recipe_id
	return null


func _set(property: StringName, value: Variant) -> bool:
	if property == &"Receta/Receta asignada":
		_load_recipes_for_inspector()
		configured_recipe_id = _normalize_recipe_id(value)
		selected_recipe_id = configured_recipe_id
		_update_recipe_preview()
		return true
	return false


func _load_recipes_for_inspector() -> void:
	var file := FileAccess.open("res://data/recipes.json", FileAccess.READ)
	if file == null:
		push_warning("NfcCraftingTable3x3: no se encontró data/recipes.json")
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		_recipes = parsed
	configured_recipe_id = _normalize_recipe_id(configured_recipe_id)
	if not configured_recipe_id.is_empty() and _recipes.has(configured_recipe_id):
		selected_recipe_id = configured_recipe_id
		return
	for recipe_id in _recipes:
		if selected_recipe_id.is_empty():
			selected_recipe_id = str(recipe_id)
			break


func _ready() -> void:
	_load_catalog()
	_load_recipes()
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
	check_selected_recipe()

	var recipe := get_selected_recipe()
	var pattern: Variant = recipe.get("pattern", [])
	var expected := ""
	if pattern is Array and index < pattern.size():
		expected = str(pattern[index])
	if not item_id.is_empty() and item_id != expected:
		_schedule_invalid_removal(index, item_id)
		_update_overlay()


func clear_cell(index: int) -> void:
	if index >= 0 and index < _invalid_timers.size():
		var timer := _invalid_timers[index]
		if is_instance_valid(timer):
			timer.stop()
			timer.queue_free()
			_invalid_timers[index] = null
		_invalid_cells.erase(index)
	set_cell_item(index, "")


func clear_grid() -> void:
	for index in range(_invalid_timers.size()):
		var timer := _invalid_timers[index]
		if is_instance_valid(timer):
			timer.stop()
			timer.queue_free()
		_invalid_timers[index] = null
	_invalid_cells.clear()
	for index in range(_grid.size()):
		_grid[index] = ""
		_refresh_cell(index)
	grid_changed.emit(get_grid())
	_update_overlay()
	if _status_label != null:
		_status_label.text = "Cuadrícula limpiada. Receta: %s" % str(get_selected_recipe().get("name", "Ninguna"))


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
			check_selected_recipe()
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


func _load_recipes() -> void:
	var file := FileAccess.open("res://data/recipes.json", FileAccess.READ)
	if file == null:
		push_warning("NfcCraftingTable3x3: no se encontró data/recipes.json")
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		_recipes = parsed
	configured_recipe_id = _normalize_recipe_id(configured_recipe_id)
	if not configured_recipe_id.is_empty() and _recipes.has(configured_recipe_id):
		selected_recipe_id = configured_recipe_id
		return
	for recipe_id in _recipes:
		if selected_recipe_id.is_empty():
			selected_recipe_id = str(recipe_id)
			break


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


func _item_icon(item_id: String) -> Texture2D:
	if item_id.is_empty():
		return null
	var found: Variant = _catalog.get(item_id, {})
	var item: Dictionary = found if found is Dictionary else {}
	var item_type := str(item.get("type", ""))
	var icon_path := ""
	match item_type:
		"wood", "crafting_table": icon_path = "res://assets/Items/oak_planks.png"
		"stone": icon_path = "res://assets/Items/flint.png"
		"iron", "gold_ingot": icon_path = "res://assets/Items/items_iron_ingot.png"
		"diamond": icon_path = "res://assets/Items/items_diamond.png"
		"sticks": icon_path = "res://assets/Items/items_stick.png"
		"coal": icon_path = "res://assets/Items/coal.png"
		"iron_pickaxe": icon_path = "res://assets/Items/items_diamond_pickaxe.png"
		"iron_sword": icon_path = "res://assets/Items/items_iron_sword.png"
		_: icon_path = ""
	if icon_path.is_empty():
		return null
	return load(icon_path) as Texture2D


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

	var sprite := Sprite3D.new()
	sprite.name = "ItemIcon"
	sprite.texture = _item_icon(item_id)
	sprite.pixel_size = 0.006
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.position.y = 0.95
	marker.add_child(sprite)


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

	var recipe_ids := _recipes.keys()
	recipe_ids.sort()
	var recipe_label := Label.new()
	recipe_label.text = "Receta asignada: " + str(get_selected_recipe().get("name", "Ninguna"))
	recipe_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(recipe_label)

	var recipe_row := HBoxContainer.new()
	recipe_row.alignment = BoxContainer.ALIGNMENT_CENTER
	recipe_row.add_theme_constant_override("separation", 10)
	_result_icon = TextureRect.new()
	_result_icon.custom_minimum_size = Vector2(72, 72)
	_result_icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	_result_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_result_icon.texture_filter = Control.TEXTURE_FILTER_NEAREST
	recipe_row.add_child(_result_icon)

	_result_label = Label.new()
	_result_label.text = "Resultado"
	_result_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	recipe_row.add_child(_result_label)
	layout.add_child(recipe_row)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	layout.add_child(grid)

	_grid_icons.clear()
	for index in range(9):
		var cell := TextureRect.new()
		cell.name = "SlotIcon%d" % (index + 1)
		cell.custom_minimum_size = Vector2(78, 78)
		cell.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		cell.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		cell.texture_filter = Control.TEXTURE_FILTER_NEAREST
		grid.add_child(cell)
		_grid_icons.append(cell)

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
	_update_recipe_preview()
	var recipe := get_selected_recipe()
	var pattern: Variant = recipe.get("pattern", [])
	for index in range(_grid_icons.size()):
		var expected := ""
		if pattern is Array and index < pattern.size():
			expected = str(pattern[index])
		var placed := _grid[index]
		var icon := _grid_icons[index]

		if not expected.is_empty():
			if not placed.is_empty() and placed != expected:
				icon.texture = _item_icon(placed)
				icon.modulate = Color(1, 0.25, 0.25, 1)
			elif placed == expected:
				icon.texture = _item_icon(expected)
				icon.modulate = Color.WHITE
			else:
				icon.texture = _item_icon(expected)
				icon.modulate = Color(1, 1, 1, 0.18)
		elif not placed.is_empty():
			icon.texture = _item_icon(placed)
			icon.modulate = Color(1, 0.35, 0.35, 1)
		else:
			icon.texture = null
			icon.modulate = Color.WHITE


func _trigger_player_attacks() -> void:
	for player in _players_in_table:
		if is_instance_valid(player) and player.has_method("play_attack"):
			player.play_attack(player_attack_duration)


func set_selected_recipe(recipe_id: String) -> void:
	if _recipes.has(recipe_id):
		selected_recipe_id = recipe_id
	elif not _recipes.is_empty():
		selected_recipe_id = str(_recipes.keys()[0])
	_update_recipe_preview()


func get_selected_recipe() -> Dictionary:
	var found: Variant = _recipes.get(selected_recipe_id, {})
	return found if found is Dictionary else {}


func check_selected_recipe() -> bool:
	var recipe := get_selected_recipe()
	var pattern: Variant = recipe.get("pattern", [])
	if not pattern is Array:
		recipe_failed.emit(selected_recipe_id)
		return false
	for index in range(9):
		var expected := ""
		if index < pattern.size():
			expected = str(pattern[index])
		if _grid[index] != expected:
			recipe_failed.emit(selected_recipe_id)
			return false
	var result_item_id := str(recipe.get("result", ""))
	if not result_item_id.is_empty():
		recipe_matched.emit(selected_recipe_id, result_item_id)
		if _status_label != null:
			_status_label.text = "✓ Receta correcta: %s → %s" % [str(recipe.get("name", selected_recipe_id)), _item_name(result_item_id)]
	return true


func _update_recipe_preview() -> void:
	if _result_icon == null:
		return
	var recipe := get_selected_recipe()
	if recipe.is_empty():
		_result_icon.texture = null
		if _result_label != null:
			_result_label.text = "Sin receta"
		return
	var result_id := str(recipe.get("result", ""))
	_result_icon.texture = _item_icon(result_id)
	_result_icon.modulate = Color.WHITE
	if _result_label != null:
		_result_label.text = _item_name(result_id)


func _normalize_recipe_id(value: Variant) -> String:
	var raw := str(value).strip_edges()
	if raw.is_empty():
		return ""
	if _recipes.has(raw):
		return raw
	if ":" in raw:
		var key := raw.get_slice(":", 1).strip_edges()
		if _recipes.has(key):
			return key
	var key_by_name := ""
	for recipe_id in _recipes:
		var found: Variant = _recipes.get(recipe_id, {})
		var recipe: Dictionary = found if found is Dictionary else {}
		if raw == str(recipe.get("name", recipe_id)):
			key_by_name = str(recipe_id)
			break
	return key_by_name


func _schedule_invalid_removal(index: int, item_id: String) -> void:
	var old_timer := _invalid_timers[index]
	if is_instance_valid(old_timer):
		old_timer.stop()
		old_timer.queue_free()

	_invalid_cells[index] = true
	var timer := Timer.new()
	timer.name = "InvalidRemoval%d" % (index + 1)
	timer.one_shot = true
	timer.wait_time = 2.0
	timer.autostart = false
	add_child(timer)
	_invalid_timers[index] = timer
	timer.timeout.connect(func():
		if _grid[index] == item_id:
			clear_cell(index)
		_invalid_cells.erase(index)
		timer.queue_free()
		_invalid_timers[index] = null
	)
	timer.start()
