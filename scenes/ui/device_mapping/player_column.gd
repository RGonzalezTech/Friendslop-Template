class_name PlayerColumn
extends Control

@export var slot_index: int = 0
@export var row_height: float = 48.0

var _active: bool = false

@onready var _label: Label = $MarginContainer/VBoxContainer/Label
@onready var _status_label: Label = $MarginContainer/VBoxContainer/StatusLabel
@onready var _bg: ColorRect = $MarginContainer/VBoxContainer/BG


func set_slot(index: int) -> void:
	slot_index = index
	_label.text = "Player %d" % (index + 1)


func set_active(active: bool) -> void:
	_active = active
	_bg.color = Color.WHITE if active else Color(0.3, 0.3, 0.3)
	_status_label.text = "Active" if active else "Inactive"


func get_target_position_for_device(device_id: int) -> Vector2:
	var devices := LocalCoopManager.get_devices_for_player(slot_index)
	var idx := devices.find(device_id)
	if idx == -1:
		idx = devices.size()  # append at end if not found
	return global_position + Vector2(0, 155 + idx * row_height)


func _ready() -> void:
	_label.text = "Player %d" % (slot_index + 1)
	set_active(slot_index in LocalCoopManager.get_active_slots())
	LocalCoopManager.slot_activated.connect(_on_slot_activated)
	LocalCoopManager.slot_deactivated.connect(_on_slot_deactivated)


func _on_slot_activated(slot: int) -> void:
	if slot == slot_index:
		set_active(true)


func _on_slot_deactivated(slot: int) -> void:
	if slot == slot_index:
		set_active(false)
