extends GutTest

const MODAL_SCENE := "res://scenes/ui/device_mapping/DeviceMappingModal.tscn"


class TestModalLayout:
	extends GutTest

	var _modal: DeviceMappingModal
	var _saved_provider: InputProvider
	var _saved_bindings: Dictionary

	func before_each() -> void:
		_saved_provider = LocalCoopManager.input_provider
		_saved_bindings = LocalCoopManager.get_bindings()
		var mock = double(InputProvider).new()
		var pads: Array[int] = [0, 1]
		stub(mock, "get_connected_joypads").to_return(pads)
		LocalCoopManager.input_provider = mock
		LocalCoopManager.bind_device(0, 0)
		LocalCoopManager.bind_device(1, 0)
		_modal = load(MODAL_SCENE).instantiate()
		add_child_autofree(_modal)

	func after_each() -> void:
		LocalCoopManager.input_provider = _saved_provider
		LocalCoopManager.restore_bindings(_saved_bindings)

	func _slot_of(row: DeviceRow) -> int:
		for i in _modal._columns.size():
			var col: PlayerColumn = _modal._columns[i]
			if col.is_ancestor_of(row):
				return i
		return -1

	func test_columns_are_labelled_and_indexed_by_slot() -> void:
		_modal.show_modal()
		for i in _modal._columns.size():
			var col: PlayerColumn = _modal._columns[i]
			assert_eq(col.slot_index, i, "column %d knows its slot" % i)
			var label: Label = col.get_node("%Label")
			assert_eq(label.text, "Player %d" % (i + 1), "column %d label" % i)

	func test_columns_reflect_active_slots_on_open() -> void:
		LocalCoopManager.bind_device(0, 1)
		_modal.show_modal()
		var statuses: Array[String] = []
		for col: PlayerColumn in _modal._columns:
			var status: Label = col.get_node("%StatusLabel")
			statuses.append(status.text)
		assert_eq(statuses[1], "Active", "slot 1 holds pad 0")
		assert_eq(statuses[2], "Inactive")
		assert_eq(statuses[3], "Inactive")

	func test_rows_show_their_device_label() -> void:
		_modal.show_modal()
		var pad_row: DeviceRow = _modal._device_rows[0]
		var mkb_row: DeviceRow = _modal._device_rows[LocalCoopManager.MKB]
		var pad_label: Label = pad_row.get_node("%Label")
		var mkb_label: Label = mkb_row.get_node("%Label")
		assert_eq(pad_row.device_id, 0)
		assert_eq(pad_label.text, "Gamepad 0")
		assert_eq(mkb_label.text, "Keyboard")

	func test_max_seats_override_clamps_out_of_range_slot() -> void:
		LocalCoopManager.bind_device(0, 1)
		LocalCoopManager.bind_device(1, 2)
		_modal.show_modal(2)
		assert_eq(_modal._columns.size(), 2, "override limits the columns")
		assert_eq(_slot_of(_modal._device_rows[0]), 1, "in-range slot kept")
		assert_eq(_slot_of(_modal._device_rows[1]), 0, "slot beyond max_seats falls back to primary")
