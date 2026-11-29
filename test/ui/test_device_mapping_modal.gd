extends GutTest


class TestDeviceMappingModalSmoke:
	extends GutTest

	var _modal: DeviceMappingModal

	func before_each() -> void:
		var scene := load("res://scenes/ui/device_mapping/DeviceMappingModal.tscn")
		_modal = scene.instantiate()
		add_child_autofree(_modal)

	func test_is_popup_panel() -> void:
		assert_true(_modal is PopupPanel, "DeviceMappingModal should extend PopupPanel")

	func test_default_max_seats_is_four() -> void:
		assert_eq(_modal.max_seats, 4, "Default max_seats should be 4")

	func test_popup_creates_columns() -> void:
		_modal.show_modal()
		assert_eq(_modal._columns.size(), 4, "popup() should create 4 PlayerColumns")

	func test_popup_creates_mkb_row() -> void:
		_modal.show_modal()
		assert_true(_modal._device_rows.has(LocalCoopManager.MKB), "popup() should create MKB DeviceRow")

	func test_close_hides_and_queues_free() -> void:
		_modal.show_modal()
		_modal.close()
		assert_true(_modal.is_queued_for_deletion(), "close() should queue_free the modal")
