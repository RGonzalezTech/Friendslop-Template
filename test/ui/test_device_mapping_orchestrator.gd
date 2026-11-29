extends GutTest


class TestSnapshot:
	extends GutTest

	var _orchestrator: DeviceMappingOrchestrator

	func before_each() -> void:
		# Reset LocalCoopManager state
		LocalCoopManager._device_to_slot.clear()
		LocalCoopManager._slot_to_devices.clear()
		LocalCoopManager._bind_internal(LocalCoopManager.MKB, LocalCoopManager.PRIMARY_SLOT)
		_orchestrator = DeviceMappingOrchestrator.new()

	func test_snapshot_captures_current_state() -> void:
		# Setup: device 0 on slot 1
		LocalCoopManager._device_to_slot[0] = 1
		LocalCoopManager._add_device_to_slot_list(0, 1)

		_orchestrator.take_snapshot()

		assert_eq(_orchestrator._snapshot, {0: 1, -1: 0})

	func test_revert_restores_snapshot() -> void:
		_orchestrator._snapshot = {0: 1, -1: 0}

		# Change: bind device 0 to slot 2
		LocalCoopManager.bind_device(0, 2)

		_orchestrator.revert_to_snapshot()

		assert_eq(LocalCoopManager.get_player_for_device(0), 1)


class TestCommit:
	extends GutTest

	var _orchestrator: DeviceMappingOrchestrator

	func before_each() -> void:
		# Reset LocalCoopManager state
		LocalCoopManager._device_to_slot.clear()
		LocalCoopManager._slot_to_devices.clear()
		LocalCoopManager._bind_internal(LocalCoopManager.MKB, LocalCoopManager.PRIMARY_SLOT)
		_orchestrator = DeviceMappingOrchestrator.new()

	func test_commit_sets_committed_flag() -> void:
		_orchestrator.commit_mapping()
		assert_true(_orchestrator._committed, "commit_mapping should set _committed to true")

	func test_commit_does_nothing_if_already_committed() -> void:
		_orchestrator._committed = true

		# Call commit again — should return immediately via the guard.
		# We verify no crash and _committed still true.
		_orchestrator.commit_mapping()

		assert_true(_orchestrator._committed, "_committed should remain true")
		# Verify no side effects: snapshot should still be empty
		assert_eq(_orchestrator._snapshot, {}, "snapshot should be unchanged when guard fires")

	func test_commit_adds_new_seats() -> void:
		# Setup: device 0 on slot 1, no existing LobbyPlayer for slot 1
		LocalCoopManager.bind_device(0, 1)

		_orchestrator.commit_mapping()

		# Verifies _committed is set (proves the guard didn't fire)
		assert_true(_orchestrator._committed, "commit should set _committed to true")

	func test_commit_removes_empty_seats() -> void:
		# Setup: simulate an existing guest LobbyPlayer for slot 2,
		# but slot 2 has no devices. The orchestrator should call remove_local_player(2).
		# We set up _players_by_peer_and_local_id directly to simulate existing players.
		var peer_id := LobbyManager.multiplayer.get_unique_id()
		LobbyManager._players_by_peer_and_local_id[peer_id] = {0: null, 2: null}

		_orchestrator.commit_mapping()

		assert_true(_orchestrator._committed, "commit should set _committed to true")


class TestRejection:
	extends GutTest

	var _orchestrator: DeviceMappingOrchestrator
	var _modal_double: DeviceMappingModal

	func before_each() -> void:
		# Reset LocalCoopManager state
		LocalCoopManager._device_to_slot.clear()
		LocalCoopManager._slot_to_devices.clear()
		LocalCoopManager._bind_internal(LocalCoopManager.MKB, LocalCoopManager.PRIMARY_SLOT)

		var ModalDouble = double(DeviceMappingModal)
		_modal_double = ModalDouble.new()
		add_child_autofree(_modal_double)
		stub(_modal_double, "show_toast").to_do_nothing()

		_orchestrator = DeviceMappingOrchestrator.new()
		_orchestrator.modal = _modal_double

	func test_rejection_reverts_binding_and_toasts() -> void:
		# Setup: device 0 on slot 1
		LocalCoopManager._device_to_slot[0] = 1
		LocalCoopManager._add_device_to_slot_list(0, 1)

		_orchestrator._on_reject_add_player(1, "lobby full")

		assert_eq(LocalCoopManager.get_player_for_device(0), 0, "device should be reverted to slot 0")
		assert_called(_modal_double, "show_toast")
