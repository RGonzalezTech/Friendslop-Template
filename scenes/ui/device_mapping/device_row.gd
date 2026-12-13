class_name DeviceRow
extends Control
## Dumb view of one input device. Placement is the parent container's job.

@export var device_id: int = -1

@onready var _label: Label = %Label


func _ready() -> void:
	_update_label()


func set_device_id(id: int) -> void:
	device_id = id
	_update_label()


func _update_label() -> void:
	if not _label:
		return
	if device_id == LocalCoopManager.MKB:
		_label.text = "Keyboard"
	else:
		_label.text = "Gamepad %d" % device_id
