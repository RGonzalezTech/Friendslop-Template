class_name DeviceMappingModal
extends PopupPanel

@export var max_seats: int = 4

signal mapping_confirmed
signal mapping_cancelled

var _columns: Array[PlayerColumn] = []
var _device_rows: Dictionary  # int -> DeviceRow
var _action_router: ActionRouter

@onready var _columns_container: HBoxContainer = %ColumnsContainer
@onready var _overlay: Control = %Overlay
@onready var _submit_btn: Button = %SubmitBtn
@onready var _cancel_btn: Button = %CancelBtn
@onready var _toast_panel: Panel = %ToastPanel
@onready var _toast_label: Label = %ToastLabel


func show_modal(max_seats_override: int = -1) -> void:
	if max_seats_override >= 0:
		max_seats = max_seats_override

	_build_columns()
	_build_device_rows()
	_setup_input()
	_submit_btn.visible = multiplayer.is_server()
	popup_centered()


func close() -> void:
	hide()
	queue_free()


func show_toast(message: String) -> void:
	_toast_label.text = message
	_toast_panel.visible = true
	var tween := create_tween()
	tween.tween_interval(2.0)
	tween.tween_property(_toast_panel, "visible", false, 0)


func _get_column(slot: int) -> PlayerColumn:
	if slot >= 0 and slot < _columns.size():
		return _columns[slot]
	return null


func _build_columns() -> void:
	for c in _columns:
		c.queue_free()
	_columns.clear()

	var ColumnScene := load("res://scenes/ui/device_mapping/PlayerColumn.tscn")
	var active_slots := LocalCoopManager.get_active_slots()
	for i in range(max_seats):
		var col := ColumnScene.instantiate() as PlayerColumn
		_columns_container.add_child(col)
		col.set_slot(i)
		col.set_active(i in active_slots)
		_columns.append(col)


func _build_device_rows() -> void:
	for row in _device_rows.values():
		row.queue_free()
	_device_rows.clear()

	var RowScene := load("res://scenes/ui/device_mapping/DeviceRow.tscn")

	# MKB row
	var mkb_row := RowScene.instantiate() as DeviceRow
	mkb_row.set_device_id(LocalCoopManager.MKB)
	_overlay.add_child(mkb_row)
	_device_rows[LocalCoopManager.MKB] = mkb_row

	# Gamepad rows
	for device_id in Input.get_connected_joypads():
		var row := RowScene.instantiate() as DeviceRow
		row.set_device_id(device_id)
		_overlay.add_child(row)
		_device_rows[device_id] = row


func _setup_input() -> void:
	_action_router = ActionRouter.new()
	_action_router.device_id = ActionRouter.ALL
	_action_router.actions_to_monitor = ["ui_left", "ui_right"]
	_action_router.action_detected.connect(_on_input)
	add_child(_action_router)


func _on_input(action_name: String, event: InputEvent) -> void:
	if not (event is InputEventJoypadButton):
		return
	if not event.pressed:
		return
	var device_id := event.device
	if device_id == LocalCoopManager.MKB:
		return

	var current_slot := LocalCoopManager.get_player_for_device(device_id)
	var new_slot: int
	if action_name == "ui_left":
		new_slot = wrapi(current_slot - 1, 0, max_seats)
	else:  # ui_right
		new_slot = wrapi(current_slot + 1, 0, max_seats)

	LocalCoopManager.bind_device(device_id, new_slot)


func _on_submit_pressed() -> void:
	mapping_confirmed.emit()
	close()


func _on_cancel_pressed() -> void:
	mapping_cancelled.emit()
	close()


func _ready() -> void:
	_submit_btn.pressed.connect(_on_submit_pressed)
	_cancel_btn.pressed.connect(_on_cancel_pressed)
	popup_hide.connect(queue_free)
