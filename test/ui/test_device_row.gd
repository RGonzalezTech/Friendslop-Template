extends GutTest


class TestDeviceRowSmoke:
	extends GutTest

	var _row: DeviceRow

	func before_each() -> void:
		_row = DeviceRow.new()
		add_child_autofree(_row)

	func test_is_device_row() -> void:
		assert_not_null(_row, "DeviceRow should have been instantiated")
		assert_true(_row is DeviceRow, "DeviceRow should be a DeviceRow instance")

	func test_default_device_id_is_minus_one() -> void:
		assert_eq(_row.device_id, -1, "Default device_id should be -1")

	func test_set_device_id_gamepad() -> void:
		_row.set_device_id(0)
		assert_eq(_row.device_id, 0, "device_id should be 0 after set_device_id(0)")

	func test_set_device_id_mkb() -> void:
		_row.set_device_id(LocalCoopManager.MKB)
		assert_eq(_row.device_id, LocalCoopManager.MKB, "device_id should be MKB after set_device_id(MKB)")

	func test_device_unbound_queues_free() -> void:
		await get_tree().process_frame
		_row.set_device_id(0)
		LocalCoopManager.device_unbound.emit(0, 1)
		assert_true(_row.is_queued_for_deletion(), "DeviceRow should queue_free on device_unbound")
