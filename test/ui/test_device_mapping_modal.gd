extends GutTest

const MODAL_SCENE := "res://scenes/ui/device_mapping/DeviceMappingModal.tscn"
const HOTPLUG_DEVICE: int = 7


## Builds a modal with a stubbed joypad list and restores `LocalCoopManager` afterward.
class ModalTestBase:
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
		_modal = _make_modal()

	func after_each() -> void:
		LocalCoopManager.unbind_device(HOTPLUG_DEVICE)
		LocalCoopManager.input_provider = _saved_provider
		LocalCoopManager.restore_bindings(_saved_bindings)

	func _make_modal() -> DeviceMappingModal:
		var modal: DeviceMappingModal = load(MODAL_SCENE).instantiate()
		add_child_autofree(modal)
		return modal

	func _pad_event(device: int, pressed: bool = true) -> InputEventJoypadButton:
		var ev := InputEventJoypadButton.new()
		ev.device = device
		ev.pressed = pressed
		return ev

	func _slot_of(row: DeviceRow) -> int:
		for i in _modal._columns.size():
			var col: PlayerColumn = _modal._columns[i]
			if col.is_ancestor_of(row):
				return i
		return -1


class TestDeviceMappingModalSmoke:
	extends ModalTestBase

	func test_is_popup_panel() -> void:
		assert_true(_modal is PopupPanel, "DeviceMappingModal should extend PopupPanel")

	func test_default_max_seats_is_four() -> void:
		assert_eq(_modal.max_seats, 4, "Default max_seats should be 4")

	func test_popup_creates_columns() -> void:
		_modal.show_modal()
		assert_eq(_modal._columns.size(), 4, "show_modal() should create 4 PlayerColumns")

	func test_popup_creates_rows_for_mkb_and_pads() -> void:
		_modal.show_modal()
		assert_true(_modal._device_rows.has(LocalCoopManager.MKB), "MKB row expected")
		assert_true(_modal._device_rows.has(0), "pad 0 row expected")
		assert_true(_modal._device_rows.has(1), "pad 1 row expected")

	func test_rows_placed_in_column_of_their_slot() -> void:
		LocalCoopManager.bind_device(1, 2)
		_modal.show_modal()
		assert_eq(_slot_of(_modal._device_rows[LocalCoopManager.MKB]), 0)
		assert_eq(_slot_of(_modal._device_rows[0]), 0)
		assert_eq(_slot_of(_modal._device_rows[1]), 2)

	func test_double_show_modal_does_not_duplicate() -> void:
		_modal.show_modal()
		_modal.show_modal()
		assert_eq(_modal._columns.size(), 4)
		assert_eq(_modal._device_rows.size(), 3)
		var container: Control = _modal.get_node("%ColumnsContainer")
		assert_eq(container.get_child_count(), 4, "no stale columns left behind")
		var total_rows := 0
		for col: PlayerColumn in _modal._columns:
			total_rows += col.get_node("%DeviceList").get_child_count()
		assert_eq(total_rows, 3, "no duplicate rows")


class TestNavigation:
	extends ModalTestBase

	func before_each() -> void:
		super.before_each()
		_modal.show_modal()

	func test_ui_right_wraps_last_slot_to_first() -> void:
		LocalCoopManager.bind_device(0, 3)
		_modal._on_input("ui_right", _pad_event(0))
		assert_eq(LocalCoopManager.get_player_for_device(0), 0)

	func test_ui_left_wraps_first_slot_to_last() -> void:
		_modal._on_input("ui_left", _pad_event(0))
		assert_eq(LocalCoopManager.get_player_for_device(0), 3)

	func test_ui_right_moves_one_slot() -> void:
		_modal._on_input("ui_right", _pad_event(0))
		assert_eq(LocalCoopManager.get_player_for_device(0), 1)

	func test_mkb_events_ignored() -> void:
		var ev := InputEventKey.new()
		_modal._on_input("ui_right", ev)
		var mkb_ev := _pad_event(LocalCoopManager.MKB)
		_modal._on_input("ui_right", mkb_ev)
		assert_eq(LocalCoopManager.get_player_for_device(LocalCoopManager.MKB), 0)
		assert_eq(LocalCoopManager.get_player_for_device(0), 0)

	func test_released_buttons_ignored() -> void:
		_modal._on_input("ui_right", _pad_event(0, false))
		assert_eq(LocalCoopManager.get_player_for_device(0), 0)

	func test_move_reparents_row_to_new_column() -> void:
		_modal._on_input("ui_right", _pad_event(0))
		assert_eq(_slot_of(_modal._device_rows[0]), 1)


class TestHotPlug:
	extends ModalTestBase

	func before_each() -> void:
		super.before_each()
		_modal.show_modal()

	func test_device_bound_for_new_device_creates_row_in_slot_column() -> void:
		LocalCoopManager.bind_device(HOTPLUG_DEVICE, 2)
		assert_true(_modal._device_rows.has(HOTPLUG_DEVICE))
		assert_eq(_slot_of(_modal._device_rows[HOTPLUG_DEVICE]), 2)

	func test_device_bound_for_known_device_does_not_duplicate_row() -> void:
		LocalCoopManager.bind_device(0, 1)
		assert_eq(_modal._device_rows.size(), 3)

	func test_device_unbound_frees_row() -> void:
		LocalCoopManager.bind_device(HOTPLUG_DEVICE, 2)
		var row: DeviceRow = _modal._device_rows[HOTPLUG_DEVICE]
		LocalCoopManager.unbind_device(HOTPLUG_DEVICE)
		assert_false(_modal._device_rows.has(HOTPLUG_DEVICE))
		assert_false(is_instance_valid(row), "row should be freed")

	func test_exit_tree_disconnects_from_manager() -> void:
		assert_true(LocalCoopManager.device_bound.is_connected(_modal._on_device_bound))
		_modal.get_parent().remove_child(_modal)
		assert_false(LocalCoopManager.device_bound.is_connected(_modal._on_device_bound))
		assert_false(LocalCoopManager.device_unbound.is_connected(_modal._on_device_unbound))
		_modal.free()


class TestDismissal:
	extends ModalTestBase

	func before_each() -> void:
		super.before_each()
		_modal.show_modal()
		watch_signals(_modal)

	func test_submit_emits_confirmed_not_cancelled() -> void:
		_modal.get_node("%SubmitBtn").pressed.emit()
		assert_signal_emitted(_modal, "mapping_confirmed")
		assert_signal_not_emitted(_modal, "mapping_cancelled")

	func test_hide_without_submit_emits_cancelled_once() -> void:
		_modal.hide()
		assert_signal_emit_count(_modal, "mapping_cancelled", 1)
		assert_signal_not_emitted(_modal, "mapping_confirmed")

	func test_cancel_button_emits_cancelled_once() -> void:
		_modal.get_node("%CancelBtn").pressed.emit()
		assert_signal_emit_count(_modal, "mapping_cancelled", 1)

	func test_dismissal_queues_free() -> void:
		_modal.hide()
		assert_true(_modal.is_queued_for_deletion())

	func test_submit_queues_free() -> void:
		_modal.get_node("%SubmitBtn").pressed.emit()
		assert_true(_modal.is_queued_for_deletion())


class TestFocus:
	extends ModalTestBase

	func before_each() -> void:
		super.before_each()
		_modal.show_modal()

	func test_confirm_button_has_focus_after_show() -> void:
		assert_true(_modal._submit_btn.has_focus(), "ui_accept should press Confirm")

	func test_buttons_keep_left_right_focus_on_themselves() -> void:
		for btn: Button in [_modal._submit_btn, _modal._cancel_btn]:
			assert_eq(btn.get_node(btn.focus_neighbor_left), btn, "left stays on %s" % btn.name)
			assert_eq(btn.get_node(btn.focus_neighbor_right), btn, "right stays on %s" % btn.name)

	func test_dpad_moves_pad_while_confirm_has_focus() -> void:
		# Through the real input pipeline: GUI focus navigation must not swallow the press.
		# Pad 0 because stock ui_right is stored as device 0, so only pad 0 triggers focus nav.
		assert_true(_modal._submit_btn.has_focus())
		for pressed: bool in [true, false]:
			var ev := _pad_event(0, pressed)
			ev.button_index = JOY_BUTTON_DPAD_RIGHT
			Input.parse_input_event(ev)
			await wait_process_frames(2)
		assert_eq(LocalCoopManager.get_player_for_device(0), 1, "Gamepad 0 should move to slot 1")
		assert_true(_modal._submit_btn.has_focus(), "Confirm keeps focus")


class TestExitTreeCancel:
	extends ModalTestBase

	var _cancelled: int = 0
	var _confirmed: int = 0

	func before_each() -> void:
		super.before_each()
		_cancelled = 0
		_confirmed = 0
		_modal.mapping_cancelled.connect(func() -> void: _cancelled += 1)
		_modal.mapping_confirmed.connect(func() -> void: _confirmed += 1)
		_modal.show_modal()

	func _free_modal() -> void:
		remove_child(_modal)
		_modal.free()

	func test_free_while_shown_emits_cancelled_once() -> void:
		_free_modal()
		assert_eq(_cancelled, 1)

	func test_hide_then_free_emits_cancelled_once() -> void:
		_modal.hide()
		_free_modal()
		assert_eq(_cancelled, 1)

	func test_confirmed_then_free_does_not_cancel() -> void:
		_modal._submit_btn.pressed.emit()
		_free_modal()
		assert_eq(_confirmed, 1)
		assert_eq(_cancelled, 0)


class TestSubmitVisibility:
	extends ModalTestBase

	var _client_root: Node

	func test_submit_visible_when_not_server() -> void:
		_client_root = Node.new()
		add_child_autofree(_client_root)
		var mp := SceneMultiplayer.new()
		get_tree().set_multiplayer(mp, _client_root.get_path())
		var peer := ENetMultiplayerPeer.new()
		peer.create_client("127.0.0.1", 9002)
		mp.multiplayer_peer = peer
		var modal: DeviceMappingModal = load(MODAL_SCENE).instantiate()
		_client_root.add_child(modal)
		assert_false(modal.multiplayer.is_server(), "precondition: modal is on a client peer")
		modal.show_modal()
		assert_true(modal.get_node("%SubmitBtn").visible, "Submit must show on every peer")
		peer.close()
		modal.free()
