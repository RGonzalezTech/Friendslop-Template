class_name DeviceRow
extends Control

@export var device_id: int = -1
@export var lerp_speed: float = 10.0

var _target_position: Vector2

@onready var _icon: TextureRect = $MarginContainer/HBoxContainer/Icon
@onready var _label: Label = $MarginContainer/HBoxContainer/Label


func set_device_id(id: int) -> void:
	device_id = id
	_update_label()


func _ready() -> void:
	if _icon:
		_icon.texture = preload("res://icon.svg")
	_update_label()
	_target_position = global_position
	LocalCoopManager.device_bound.connect(_on_device_moved)
	LocalCoopManager.device_unbound.connect(_on_device_unbound)


func _process(delta: float) -> void:
	global_position = global_position.lerp(_target_position, lerp_speed * delta)


func _on_device_moved(dev_id: int, _slot: int) -> void:
	if dev_id != device_id:
		return
	_recalculate_target()


func _on_device_unbound(dev_id: int, _slot: int) -> void:
	if dev_id != device_id:
		return
	# Device unbound — go to slot 0 visually
	_recalculate_target()
	queue_free()


func _recalculate_target() -> void:
	var slot := LocalCoopManager.get_player_for_device(device_id)
	var modal := _find_modal()
	if not modal:
		return
	# Duck-typed: DeviceMappingModal._get_column(slot) returns a PlayerColumn.
	# Both types will exist after Tasks 3 & 4 are complete.
	var column = modal._get_column(slot)
	if column:
		_target_position = column.get_target_position_for_device(device_id)


func _find_modal() -> Control:
	var p := get_parent()
	while p:
		if p.has_method("_get_column"):
			return p
		p = p.get_parent()
	return null


func _update_label() -> void:
	if not _label:
		return
	if device_id == LocalCoopManager.MKB:
		_label.text = "Keyboard"
	else:
		_label.text = "Gamepad %d" % device_id
