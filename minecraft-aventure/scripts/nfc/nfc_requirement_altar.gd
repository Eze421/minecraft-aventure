extends Area3D

@onready var requirement: NfcRequirement = $NfcRequirement

@export var shot_name := "NfcCloseup"
@export var return_on_exit := true

var status_text := ""


func _ready() -> void:
	requirement.completed.connect(_on_requirement_completed)
	requirement.rejected.connect(_on_requirement_rejected)


func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	requirement.set_active(true)
	if TestScene.current != null:
		TestScene.current.switch_to_shot(shot_name)


func _on_body_exited(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	if return_on_exit:
		requirement.set_active(false)
	if TestScene.current != null:
		TestScene.current.return_to_player()


func _on_requirement_completed(item: Dictionary, reader_id: int) -> void:
	var item_name := requirement._item_name_from_catalog(str(item.get("id", "")))
	status_text = "✓ Correcto: %s desde lector %d." % [item_name, reader_id]
	print(status_text)


func _on_requirement_rejected(item: Dictionary, reader_id: int) -> void:
	status_text = "✗ No coincide: %s, lector %d." % [item.get("id", ""), reader_id]
	print(status_text)
