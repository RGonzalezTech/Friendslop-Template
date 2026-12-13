extends GutTest


class TestPlayerColumnSmoke:
	extends GutTest

	var _col: PlayerColumn

	func before_each() -> void:
		var scene := load("res://scenes/ui/device_mapping/PlayerColumn.tscn")
		_col = scene.instantiate()
		add_child_autofree(_col)

	func test_is_control_node() -> void:
		assert_true(_col is Control, "PlayerColumn should extend Control")

	func test_set_slot_updates_label() -> void:
		_col.set_slot(2)
		var label: Label = _col.get_node("MarginContainer/VBoxContainer/Label")
		assert_eq(label.text, "Player 3", "set_slot(2) should set label to Player 3")

	func test_set_active_true_updates_status() -> void:
		_col.set_active(true)
		var status: Label = _col.get_node("MarginContainer/VBoxContainer/StatusLabel")
		assert_eq(status.text, "Active", "set_active(true) should set status to Active")

	func test_set_active_false_updates_status() -> void:
		_col.set_active(false)
		var status: Label = _col.get_node("MarginContainer/VBoxContainer/StatusLabel")
		assert_eq(status.text, "Inactive", "set_active(false) should set status to Inactive")

	func test_set_active_true_changes_bg_color() -> void:
		_col.set_active(true)
		var bg: ColorRect = _col.get_node("MarginContainer/VBoxContainer/BG")
		assert_eq(bg.color, Color.WHITE, "set_active(true) should set BG to WHITE")

	func test_set_active_false_changes_bg_color() -> void:
		_col.set_active(false)
		var bg: ColorRect = _col.get_node("MarginContainer/VBoxContainer/BG")
		assert_eq(bg.color, Color(0.3, 0.3, 0.3), "set_active(false) should set BG to grey")


class TestPlayerColumnLiveState:
	extends GutTest

	var _col: PlayerColumn

	func before_each() -> void:
		var scene: PackedScene = load("res://scenes/ui/device_mapping/PlayerColumn.tscn")
		_col = scene.instantiate()

	func _title() -> String:
		var label: Label = _col.get_node("%Label")
		return label.text

	func _status() -> String:
		var label: Label = _col.get_node("%StatusLabel")
		return label.text

	func test_ready_titles_from_exported_slot_index() -> void:
		_col.slot_index = 2
		add_child_autofree(_col)
		assert_eq(_title(), "Player 3", "_ready should title the column from slot_index")

	func test_ready_marks_primary_slot_active() -> void:
		_col.slot_index = 0
		add_child_autofree(_col)
		assert_eq(_status(), "Active", "slot 0 is always active, so _ready should show Active")

	func test_activates_when_its_slot_activates() -> void:
		add_child_autofree(_col)
		_col.set_slot(2)
		_col.set_active(false) # _ready showed Active for the default slot 0
		LocalCoopManager.slot_activated.emit(2)
		assert_eq(_status(), "Active", "column should turn Active when its slot activates")

	func test_ignores_other_slots_activation() -> void:
		add_child_autofree(_col)
		_col.set_slot(2)
		_col.set_active(false) # _ready showed Active for the default slot 0
		LocalCoopManager.slot_activated.emit(3)
		assert_eq(_status(), "Inactive", "another slot activating should not change this column")

	func test_deactivates_when_its_slot_deactivates() -> void:
		add_child_autofree(_col)
		_col.set_slot(2)
		_col.set_active(true)
		LocalCoopManager.slot_deactivated.emit(2)
		assert_eq(_status(), "Inactive", "column should turn Inactive when its slot deactivates")

	func test_ignores_other_slots_deactivation() -> void:
		add_child_autofree(_col)
		_col.set_slot(2)
		_col.set_active(true)
		LocalCoopManager.slot_deactivated.emit(3)
		assert_eq(_status(), "Active", "another slot deactivating should not change this column")


class TestPlayerColumnDeviceList:
	extends GutTest

	var _col_a: PlayerColumn
	var _col_b: PlayerColumn
	var _row_scene: PackedScene

	func before_each() -> void:
		var scene: PackedScene = load("res://scenes/ui/device_mapping/PlayerColumn.tscn")
		_col_a = scene.instantiate()
		_col_b = scene.instantiate()
		add_child_autofree(_col_a)
		add_child_autofree(_col_b)
		_row_scene = load("res://scenes/ui/device_mapping/DeviceRow.tscn")

	func _make_row(device_id: int) -> DeviceRow:
		var row: DeviceRow = _row_scene.instantiate()
		row.set_device_id(device_id)
		return row

	func test_add_device_row_parents_unparented_row_under_device_list() -> void:
		var row := _make_row(0)
		_col_a.add_device_row(row)
		assert_eq(row.get_parent(), _col_a.get_node("%DeviceList"), "row should live in the device list")

	func test_add_device_row_reparents_row_from_overlay() -> void:
		var overlay := Control.new()
		add_child_autofree(overlay)
		var row := _make_row(0)
		overlay.add_child(row)
		_col_a.add_device_row(row)
		assert_eq(row.get_parent(), _col_a.get_node("%DeviceList"), "row should move out of its old parent")
		assert_eq(overlay.get_child_count(), 0, "old parent should be empty")

	func test_moving_row_between_columns_empties_source() -> void:
		var row := _make_row(0)
		_col_a.add_device_row(row)
		_col_b.add_device_row(row)
		assert_eq(_col_a.get_node("%DeviceList").get_child_count(), 0, "column A should be empty")
		assert_eq(_col_b.get_node("%DeviceList").get_child_count(), 1, "column B should hold the row")
		assert_eq(row.get_parent(), _col_b.get_node("%DeviceList"))

	func test_multiple_rows_stack_in_order() -> void:
		var r0 := _make_row(0)
		var r1 := _make_row(1)
		_col_a.add_device_row(r0)
		_col_a.add_device_row(r1)
		var list: Control = _col_a.get_node("%DeviceList")
		assert_eq(list.get_child(0), r0)
		assert_eq(list.get_child(1), r1)

	func test_scene_loads_and_instantiates() -> void:
		assert_true(_col_a is PlayerColumn)

