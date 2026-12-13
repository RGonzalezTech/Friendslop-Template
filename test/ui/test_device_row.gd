extends GutTest


class TestDeviceRowSmoke:
	extends GutTest

	var _row: DeviceRow

	func before_each() -> void:
		_row = DeviceRow.new()
		add_child_autofree(_row)

	func test_default_device_id_is_minus_one() -> void:
		assert_eq(_row.device_id, -1, "Default device_id should be -1")

	func test_set_device_id_gamepad() -> void:
		_row.set_device_id(0)
		assert_eq(_row.device_id, 0, "device_id should be 0 after set_device_id(0)")

	func test_set_device_id_mkb() -> void:
		_row.set_device_id(LocalCoopManager.MKB)
		assert_eq(_row.device_id, LocalCoopManager.MKB, "device_id should be MKB after set_device_id(MKB)")


class TestDeviceRowScene:
	extends GutTest

	var _row: DeviceRow

	func before_each() -> void:
		var scene: PackedScene = load("res://scenes/ui/device_mapping/DeviceRow.tscn")
		_row = scene.instantiate()
		add_child_autofree(_row)

	func test_scene_instantiates_as_device_row() -> void:
		assert_true(_row is DeviceRow, "DeviceRow.tscn root should be a DeviceRow")

	func test_label_text_for_mkb() -> void:
		_row.set_device_id(LocalCoopManager.MKB)
		var label: Label = _row.get_node("%Label")
		assert_eq(label.text, "Keyboard", "MKB row should read Keyboard")

	func test_label_text_for_gamepad() -> void:
		_row.set_device_id(2)
		var label: Label = _row.get_node("%Label")
		assert_eq(label.text, "Gamepad 2", "Gamepad row should read Gamepad N")

	func test_device_id_set_before_entering_tree_is_shown() -> void:
		var scene: PackedScene = load("res://scenes/ui/device_mapping/DeviceRow.tscn")
		var row: DeviceRow = scene.instantiate()
		row.set_device_id(3)
		add_child_autofree(row)
		var label: Label = row.get_node("%Label")
		assert_eq(label.text, "Gamepad 3", "_ready should relabel a row whose id was set before the tree")

	func test_does_not_free_itself_on_device_unbound() -> void:
		await get_tree().process_frame
		_row.set_device_id(0)
		LocalCoopManager.device_unbound.emit(0, 1)
		assert_false(_row.is_queued_for_deletion(), "DeviceRow is a dumb view; the modal owns its lifetime")
