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

	func after_each() -> void:
		# Disconnect to prevent stale signal connections keeping RefCounted alive
		if LobbyManager.reject_add_player.is_connected(_orchestrator._on_reject_add_player):
			LobbyManager.reject_add_player.disconnect(_orchestrator._on_reject_add_player)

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
		assert_false(LobbyManager.reject_add_player.is_connected(_orchestrator._on_reject_add_player),
			"revert should disconnect reject_add_player signal")

	func test_revert_unbinds_new_devices_not_in_snapshot() -> void:
		# Setup snapshot: device 0 on slot 1, MKB on slot 0
		_orchestrator._snapshot = {0: 1, -1: 0}

		# Apply snapshot state
		LocalCoopManager.bind_device(0, 1)

		# Bind a NEW device (not in snapshot) to guest slot 2
		LocalCoopManager.bind_device(1, 2)

		_orchestrator.revert_to_snapshot()

		# Device 0 should still be on slot 1 (from snapshot)
		assert_eq(LocalCoopManager.get_player_for_device(0), 1,
				"device 0 should still be on slot 1 after revert")
		# Device 1 was NOT in snapshot — should be moved back to primary slot
		assert_eq(LocalCoopManager.get_player_for_device(1), LocalCoopManager.PRIMARY_SLOT,
				"device 1 should be moved to slot 0 after revert")


class TestCommit:
	extends GutTest

	var _orchestrator: DeviceMappingOrchestrator

	func _peer_id() -> int:
		var mp := LobbyManager.multiplayer
		if mp and mp.multiplayer_peer:
			return mp.get_unique_id()
		return 1

	func before_each() -> void:
		# Reset LocalCoopManager state
		LocalCoopManager._device_to_slot.clear()
		LocalCoopManager._slot_to_devices.clear()
		LocalCoopManager._bind_internal(LocalCoopManager.MKB, LocalCoopManager.PRIMARY_SLOT)
		# Clear any LobbyPlayer nodes left from previous tests
		for child in LobbyManager._lobby_players_container.get_children():
			child.queue_free()
		# Ensure a multiplayer peer exists so add_local_player / remove_local_player work
		if not LobbyManager.multiplayer.multiplayer_peer:
			var offline := OfflineMultiplayerPeer.new()
			LobbyManager.multiplayer.multiplayer_peer = offline
		_orchestrator = DeviceMappingOrchestrator.new()

	func after_each() -> void:
		if LobbyManager.reject_add_player.is_connected(_orchestrator._on_reject_add_player):
			LobbyManager.reject_add_player.disconnect(_orchestrator._on_reject_add_player)

	func test_commit_sets_committed_flag() -> void:
		_orchestrator.commit_mapping()
		assert_true(_orchestrator._committed, "commit_mapping should set _committed to true")

	func test_commit_does_nothing_if_already_committed() -> void:
		var peer_id: int = _peer_id()

		# Create a host player that should survive the guarded second commit
		var host_player: LobbyPlayer = LobbyPlayer.new()
		host_player.peer_id = peer_id
		host_player.local_player_id = LocalCoopManager.PRIMARY_SLOT
		LobbyManager._lobby_players_container.add_child(host_player)

		_orchestrator._committed = true

		# Call commit again — should return immediately via the guard.
		_orchestrator.commit_mapping()

		assert_true(_orchestrator._committed, "_committed should remain true")
		assert_eq(_orchestrator._snapshot, {}, "snapshot should be unchanged when guard fires")
		# Verify pre-existing host player survives the guarded second commit
		assert_not_null(LobbyManager.get_player(peer_id, LocalCoopManager.PRIMARY_SLOT),
				"host player should survive guarded commit")

	func test_commit_adds_new_seats() -> void:
		var peer_id: int = _peer_id()

		# Create a host player so the spawner can find it for guest creation
		var host_player: LobbyPlayer = LobbyPlayer.new()
		host_player.peer_id = peer_id
		host_player.local_player_id = LocalCoopManager.PRIMARY_SLOT
		LobbyManager._lobby_players_container.add_child(host_player)

		# Bind device 0 to guest slot 1
		LocalCoopManager.bind_device(0, 1)

		_orchestrator.commit_mapping()

		assert_true(_orchestrator._committed, "commit should set _committed to true")
		# Verify side effect: a LobbyPlayer now exists for slot 1
		assert_not_null(LobbyManager.get_player(peer_id, 1),
				"guest LobbyPlayer for slot 1 should exist after commit")

	func test_commit_removes_empty_seats() -> void:
		var peer_id: int = _peer_id()

		# Create host player
		var host_player: LobbyPlayer = LobbyPlayer.new()
		host_player.peer_id = peer_id
		host_player.local_player_id = LocalCoopManager.PRIMARY_SLOT
		LobbyManager._lobby_players_container.add_child(host_player)

		# Create a guest player at slot 2 with NO devices bound to that slot
		var guest_player: LobbyPlayer = LobbyPlayer.new()
		guest_player.peer_id = peer_id
		guest_player.local_player_id = 2
		LobbyManager._lobby_players_container.add_child(guest_player)

		# Verify guest exists before commit
		assert_not_null(LobbyManager.get_player(peer_id, 2),
				"guest player should exist before commit")

		_orchestrator.commit_mapping()

		# queue_free() is deferred — wait for idle frame to process deletion
		await get_tree().process_frame

		assert_true(_orchestrator._committed, "commit should set _committed to true")
		# Verify side effect: guest player at slot 2 was removed (no devices in slot)
		assert_null(LobbyManager.get_player(peer_id, 2),
				"guest player for slot 2 should be removed after commit")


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

	func after_each() -> void:
		if LobbyManager.reject_add_player.is_connected(_orchestrator._on_reject_add_player):
			LobbyManager.reject_add_player.disconnect(_orchestrator._on_reject_add_player)

	func test_rejection_reverts_binding_and_toasts() -> void:
		# Setup: device 0 on slot 1
		LocalCoopManager._device_to_slot[0] = 1
		LocalCoopManager._add_device_to_slot_list(0, 1)

		_orchestrator._on_reject_add_player(1, "lobby full")

		assert_eq(LocalCoopManager.get_player_for_device(0), 0, "device should be reverted to slot 0")
		assert_called(_modal_double, "show_toast")

	func test_reject_add_player_signal_triggers_handler() -> void:
		# Setup: device 0 on slot 1
		LocalCoopManager._device_to_slot[0] = 1
		LocalCoopManager._add_device_to_slot_list(0, 1)

		# Emit the signal — the orchestrator connected to this signal in _init
		LobbyManager.reject_add_player.emit(1, "lobby full")

		# Verify the handler fired: device reverted to slot 0
		assert_eq(LocalCoopManager.get_player_for_device(0), 0,
				"device should be reverted to slot 0 via signal")
		assert_called(_modal_double, "show_toast")
