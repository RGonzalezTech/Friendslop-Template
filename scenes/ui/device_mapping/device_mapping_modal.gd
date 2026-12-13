class_name DeviceMappingModal
extends PopupPanel
## Modal for assigning input devices to local co-op seats.
##
## Owns the `PlayerColumn` grid and one `DeviceRow` per device. Moving a device
## means reparenting its row into the column of its new slot. Any close other
## than Confirm counts as a cancel. Rows are created and freed as gamepads are hot-plugged
## (`LocalCoopManager.device_bound`/`device_unbound`).

## Emitted when Confirm is pressed, just before the modal hides.
signal mapping_confirmed
## Emitted once when the modal closes without Confirm (Cancel, Esc, B, outside click).
signal mapping_cancelled

const COLUMN_SCENE := preload("res://scenes/ui/device_mapping/PlayerColumn.tscn")
const ROW_SCENE := preload("res://scenes/ui/device_mapping/DeviceRow.tscn")

@export var max_seats: int = 4

var _columns: Array[PlayerColumn] = []
var _device_rows: Dictionary[int, DeviceRow] = {}
var _action_router: ActionRouter
var _close_emitted: bool = false

@onready var _columns_container: HBoxContainer = %ColumnsContainer
@onready var _submit_btn: Button = %SubmitBtn
@onready var _cancel_btn: Button = %CancelBtn
@onready var _toast_panel: Panel = %ToastPanel
@onready var _toast_label: Label = %ToastLabel


func _enter_tree() -> void:
	if not LocalCoopManager.device_bound.is_connected(_on_device_bound):
		LocalCoopManager.device_bound.connect(_on_device_bound)
	if not LocalCoopManager.device_unbound.is_connected(_on_device_unbound):
		LocalCoopManager.device_unbound.connect(_on_device_unbound)


func _exit_tree() -> void:
	# Freed without a hide (e.g. scene change): still report the cancel exactly once.
	if not _close_emitted:
		_close_emitted = true
		mapping_cancelled.emit()
	if LocalCoopManager.device_bound.is_connected(_on_device_bound):
		LocalCoopManager.device_bound.disconnect(_on_device_bound)
	if LocalCoopManager.device_unbound.is_connected(_on_device_unbound):
		LocalCoopManager.device_unbound.disconnect(_on_device_unbound)


func _ready() -> void:
	# Priority router: sees left/right before focus navigation on the focused Confirm.
	_action_router = PriorityActionRouter.new()
	_action_router.device_id = ActionRouter.ALL
	_action_router.actions_to_monitor = ["ui_left", "ui_right"]
	_action_router.action_detected.connect(_on_input)
	add_child(_action_router)

	for btn: Button in [_submit_btn, _cancel_btn]:
		btn.focus_neighbor_left = btn.get_path()
		btn.focus_neighbor_right = btn.get_path()
	_submit_btn.pressed.connect(_on_submit_pressed)
	_cancel_btn.pressed.connect(_on_cancel_pressed)
	popup_hide.connect(_on_popup_hide)


## Builds the columns and device rows for the current bindings and shows the modal.
## Safe to call more than once: previous columns and rows are freed first.
func show_modal(max_seats_override: int = -1) -> void:
	if max_seats_override >= 0:
		max_seats = max_seats_override

	_close_emitted = false
	_build_columns()
	_build_device_rows()
	popup_centered()
	# A / Enter presses Confirm; left/right stay reserved for moving pads.
	_submit_btn.grab_focus()


## Hides the modal. Closing without Confirm emits `mapping_cancelled`.
func close() -> void:
	hide()


## Shows `message` in the toast panel for two seconds. Used for rejected-seat reasons.
func show_toast(message: String) -> void:
	_toast_label.text = message
	_toast_panel.visible = true
	var tween := create_tween()
	tween.tween_interval(2.0)
	tween.tween_property(_toast_panel, "visible", false, 0)


func _build_columns() -> void:
	# Rows live inside columns, so clear them first. Free synchronously so a
	# second show_modal() in the same frame can't see stale nodes.
	_clear_rows()
	for c in _columns:
		_columns_container.remove_child(c)
		c.free()
	_columns.clear()

	var active_slots := LocalCoopManager.get_active_slots()
	for i in range(max_seats):
		var col := COLUMN_SCENE.instantiate() as PlayerColumn
		_columns_container.add_child(col)
		col.set_slot(i)
		col.set_active(i in active_slots)
		_columns.append(col)


func _clear_rows() -> void:
	for row: DeviceRow in _device_rows.values():
		row.free()
	_device_rows.clear()


func _build_device_rows() -> void:
	_ensure_row(LocalCoopManager.MKB)
	for device_id in LocalCoopManager.input_provider.get_connected_joypads():
		_ensure_row(device_id)


## Creates the row for `device_id` if missing, then places it in its slot's column.
func _ensure_row(device_id: int) -> void:
	var row: DeviceRow = _device_rows.get(device_id)
	if row == null:
		row = ROW_SCENE.instantiate() as DeviceRow
		row.set_device_id(device_id)
		_device_rows[device_id] = row
	_place_row(row, LocalCoopManager.get_player_for_device(device_id))


func _place_row(row: DeviceRow, slot: int) -> void:
	if _columns.is_empty():
		return
	# A slot beyond max_seats shouldn't happen; fall back to the primary column.
	if slot < 0 or slot >= _columns.size():
		slot = LocalCoopManager.PRIMARY_SLOT
	_columns[slot].add_device_row(row)


func _on_device_bound(device_id: int, _slot: int) -> void:
	if _columns.is_empty():
		return
	_ensure_row(device_id)


func _on_device_unbound(device_id: int, _slot: int) -> void:
	var row: DeviceRow = _device_rows.get(device_id)
	if row == null:
		return
	_device_rows.erase(device_id)
	row.free()


func _on_input(action_name: String, event: InputEvent) -> void:
	var pad_event := event as InputEventJoypadButton
	if pad_event == null or not pad_event.pressed:
		return
	var device_id: int = pad_event.device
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
	_close_emitted = true
	mapping_confirmed.emit()
	hide()


func _on_cancel_pressed() -> void:
	hide()


func _on_popup_hide() -> void:
	if not _close_emitted:
		_close_emitted = true
		mapping_cancelled.emit()
	queue_free()
