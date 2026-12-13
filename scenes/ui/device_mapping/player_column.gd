class_name PlayerColumn
extends Control

@export var slot_index: int = 0

var _active: bool = false

@onready var _label: Label = %Label
@onready var _status_label: Label = %StatusLabel
@onready var _bg: ColorRect = %BG
@onready var _device_list: VBoxContainer = %DeviceList


func set_slot(index: int) -> void:
	slot_index = index
	_label.text = "Player %d" % (index + 1)


func set_active(active: bool) -> void:
	_active = active
	_bg.color = Color.WHITE if active else Color(0.3, 0.3, 0.3)
	_status_label.text = "Active" if active else "Inactive"


## Places `row` in this column's device list, reparenting it if it already has a parent.
func add_device_row(row: DeviceRow) -> void:
	if row.get_parent():
		row.reparent(_device_list, false)
	else:
		_device_list.add_child(row)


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
