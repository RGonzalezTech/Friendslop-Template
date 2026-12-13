extends GutTest


## Shared fixture helpers for the orchestrator tests.
class OrchestratorTestBase:
	extends GutTest

	var _orchestrator: DeviceMappingOrchestrator
	var _saved_peer: MultiplayerPeer
	var _saved_bindings: Dictionary
	var _saved_provider: InputProvider
	var _saved_max_players: int

	func before_each() -> void:
		_saved_max_players = LobbyManager.current_lobby.max_players
		_saved_bindings = LocalCoopManager.get_bindings()
		_saved_provider = LocalCoopManager.input_provider
		# Report pads 0-2 as connected so restore_bindings re-binds them.
		var fake_provider: InputProvider = double(InputProvider).new()
		stub(fake_provider, "get_connected_joypads").to_return([0, 1, 2] as Array[int])
		LocalCoopManager.input_provider = fake_provider
		_saved_peer = LobbyManager.multiplayer.multiplayer_peer
		LocalCoopManager.restore_bindings({})
		_orchestrator = DeviceMappingOrchestrator.new()
		add_child_autofree(_orchestrator)

	func after_each() -> void:
		_free_lobby_players()
		LobbyManager.multiplayer.multiplayer_peer = _saved_peer
		LocalCoopManager.restore_bindings(_saved_bindings)
		LocalCoopManager.input_provider = _saved_provider

	func _use_offline_peer() -> void:
		LobbyManager.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

	func _peer_id() -> int:
		return LobbyManager.multiplayer.get_unique_id()

	func _free_lobby_players() -> void:
		for child in LobbyManager._lobby_players_container.get_children():
			# Immediate free so the player registry is cleaned before the next test.
			LobbyManager._lobby_players_container.remove_child(child)
			child.free()

	func _add_player(local_player_id: int) -> LobbyPlayer:
		var player := LobbyPlayer.new()
		player.peer_id = _peer_id()
		player.local_player_id = local_player_id
		LobbyManager._lobby_players_container.add_child(player)
		return player


class TestSnapshot:
	extends OrchestratorTestBase

	func test_revert_restores_snapshot_after_rebind() -> void:
		LocalCoopManager.bind_device(0, 1)
		_orchestrator.take_snapshot()

		LocalCoopManager.bind_device(0, 2)
		_orchestrator.revert_to_snapshot()

		assert_eq(LocalCoopManager.get_player_for_device(0), 1,
				"device 0 should be back on slot 1")

	func test_revert_moves_devices_added_after_snapshot_to_primary() -> void:
		LocalCoopManager.bind_device(0, 1)
		_orchestrator.take_snapshot()

		LocalCoopManager.bind_device(1, 2)
		_orchestrator.revert_to_snapshot()

		assert_eq(LocalCoopManager.get_player_for_device(0), 1,
				"device 0 should still be on slot 1")
		assert_eq(LocalCoopManager.get_player_for_device(1), LocalCoopManager.PRIMARY_SLOT,
				"device 1 was not in the snapshot, so it returns to the primary slot")

	func test_revert_keeps_rejection_handler_connected() -> void:
		_orchestrator.take_snapshot()
		_orchestrator.revert_to_snapshot()

		assert_true(LobbyManager.reject_add_player.is_connected(_orchestrator._on_reject_add_player),
				"reverting must not disconnect the node from reject_add_player")


class TestLifecycle:
	extends OrchestratorTestBase

	func test_connects_on_enter_and_disconnects_on_exit() -> void:
		var handler := _orchestrator._on_reject_add_player
		assert_true(LobbyManager.reject_add_player.is_connected(handler),
				"connected after entering the tree")

		remove_child(_orchestrator)
		assert_false(LobbyManager.reject_add_player.is_connected(handler),
				"disconnected after leaving the tree")
		add_child(_orchestrator)


class TestCommit:
	extends OrchestratorTestBase

	var _rejections: Array = []

	func before_each() -> void:
		super.before_each()
		_use_offline_peer()
		_free_lobby_players()
		_add_player(LocalCoopManager.PRIMARY_SLOT)
		_rejections = []
		_orchestrator.seat_rejected.connect(
				func(local_player_id: int, reason: String) -> void:
					_rejections.append([local_player_id, reason]))

	func after_each() -> void:
		LobbyManager.current_lobby.max_players = _saved_max_players
		super.after_each()

	func test_commit_adds_seat_for_active_guest_slot() -> void:
		LocalCoopManager.bind_device(0, 1)

		_orchestrator.commit_mapping()

		assert_not_null(LobbyManager.get_player(_peer_id(), 1),
				"guest LobbyPlayer for slot 1 should exist after commit")

	func test_commit_removes_guest_seat_without_devices() -> void:
		_add_player(2)
		assert_not_null(LobbyManager.get_player(_peer_id(), 2), "precondition: guest exists")

		_orchestrator.commit_mapping()
		await get_tree().process_frame

		assert_null(LobbyManager.get_player(_peer_id(), 2),
				"guest seat with no devices should be removed")

	func test_commit_keeps_guest_seat_that_still_has_devices() -> void:
		var guest := _add_player(1)
		LocalCoopManager.bind_device(0, 1)

		_orchestrator.commit_mapping()
		await get_tree().process_frame

		assert_eq(LobbyManager.get_player(_peer_id(), 1), guest,
				"existing guest seat with devices should be left alone")

	func test_commit_twice_in_one_session_adds_nothing_new() -> void:
		LocalCoopManager.bind_device(0, 1)

		_orchestrator.commit_mapping()
		var count: int = LobbyManager.get_local_players().size()
		_orchestrator.commit_mapping()

		assert_eq(LobbyManager.get_local_players().size(), count,
				"second commit must not change the seat count")
		assert_eq(count, 2, "primary + one guest")

	func test_second_commit_in_same_session_is_ignored() -> void:
		LocalCoopManager.bind_device(0, 1)
		_orchestrator.commit_mapping()
		assert_not_null(LobbyManager.get_player(_peer_id(), 1), "precondition: seat 1 added")

		LocalCoopManager.bind_device(0, LocalCoopManager.PRIMARY_SLOT)
		_orchestrator.commit_mapping()
		await get_tree().process_frame

		assert_not_null(LobbyManager.get_player(_peer_id(), 1),
				"a second commit in the same session must not remove the seat")

	func test_commit_does_not_request_primary_seat_when_missing() -> void:
		# A client that has not replicated its primary seat yet.
		_free_lobby_players()

		_orchestrator.commit_mapping()
		await get_tree().process_frame

		assert_eq(_rejections.size(), 0, "no rejection from requesting the primary seat")
		assert_null(LobbyManager.get_player(_peer_id(), LocalCoopManager.PRIMARY_SLOT),
				"commit must never request the primary seat")

	func test_commit_moving_guest_pad_in_full_lobby_keeps_new_seat() -> void:
		_add_player(1)
		LobbyManager.current_lobby.max_players = 2  # primary + seat 1 = full
		LocalCoopManager.bind_device(0, 2)
		_rejections = []

		_orchestrator.commit_mapping()
		await get_tree().process_frame

		assert_not_null(LobbyManager.get_player(_peer_id(), 2), "seat 2 should exist")
		assert_null(LobbyManager.get_player(_peer_id(), 1), "seat 1 should be gone")
		assert_eq(_rejections.size(), 0, "no rejection")
		assert_eq(LocalCoopManager.get_player_for_device(0), 2, "pad stays on seat 2")

	func test_snapshot_allows_commit_in_a_new_session() -> void:
		LocalCoopManager.bind_device(0, 1)
		_orchestrator.commit_mapping()

		_orchestrator.take_snapshot()
		LocalCoopManager.bind_device(0, LocalCoopManager.PRIMARY_SLOT)
		_orchestrator.commit_mapping()
		await get_tree().process_frame

		assert_null(LobbyManager.get_player(_peer_id(), 1),
				"a new session should be able to commit and remove the seat")


class TestRejection:
	extends OrchestratorTestBase

	var _rejections: Array = []

	func before_each() -> void:
		super.before_each()
		_rejections = []
		_orchestrator.seat_rejected.connect(
				func(local_player_id: int, reason: String) -> void:
					_rejections.append([local_player_id, reason]))

	func test_rejection_reverts_binding_and_emits_seat_rejected() -> void:
		LocalCoopManager.bind_device(0, 1)

		_orchestrator._on_reject_add_player(1, "lobby full")

		assert_eq(LocalCoopManager.get_player_for_device(0), LocalCoopManager.PRIMARY_SLOT,
				"device should be reverted to the primary slot")
		assert_eq(_rejections, [[1, "lobby full"]])

	func test_reject_signal_triggers_handler() -> void:
		LocalCoopManager.bind_device(0, 1)

		LobbyManager.reject_add_player.emit(1, "lobby full")

		assert_eq(LocalCoopManager.get_player_for_device(0), LocalCoopManager.PRIMARY_SLOT)
		assert_eq(_rejections.size(), 1)

	func test_rejection_after_commit_still_reverts_and_emits() -> void:
		_use_offline_peer()
		_free_lobby_players()
		_add_player(LocalCoopManager.PRIMARY_SLOT)
		LobbyManager.current_lobby.max_players = 1  # no room: host-side reject fires sync
		LocalCoopManager.bind_device(0, 1)

		_orchestrator.commit_mapping()

		assert_eq(LocalCoopManager.get_player_for_device(0), LocalCoopManager.PRIMARY_SLOT,
				"rejection after commit must still revert the device")
		assert_eq(_rejections.size(), 1, "seat_rejected emitted once")
		assert_eq(_rejections[0][1], "lobby full")

	func test_seat_already_exists_rejection_keeps_live_seat_devices() -> void:
		_use_offline_peer()
		_free_lobby_players()
		_add_player(LocalCoopManager.PRIMARY_SLOT)
		_add_player(1)
		LocalCoopManager.bind_device(0, 1)

		_orchestrator._on_reject_add_player(1, "seat already exists")

		assert_eq(LocalCoopManager.get_player_for_device(0), 1,
				"a live seat keeps its devices")
		assert_eq(_rejections.size(), 0, "no seat_rejected for a live seat")

	func test_seat_already_exists_rejection_keeps_devices_even_without_local_player() -> void:
		# The server has the seat; the client just hasn't replicated it yet.
		LocalCoopManager.bind_device(0, 1)

		_orchestrator._on_reject_add_player(1, "seat already exists")

		assert_eq(LocalCoopManager.get_player_for_device(0), 1)
		assert_eq(_rejections.size(), 0)


class TestAttach:
	extends OrchestratorTestBase

	const MODAL_SCENE := preload("res://scenes/ui/device_mapping/DeviceMappingModal.tscn")

	var _modal: DeviceMappingModal

	func before_each() -> void:
		super.before_each()
		_modal = MODAL_SCENE.instantiate() as DeviceMappingModal
		add_child_autofree(_modal)

	func test_attach_twice_connects_once_without_error() -> void:
		_orchestrator.attach(_modal)
		_orchestrator.attach(_modal)

		assert_eq(_modal.mapping_confirmed.get_connections().size(), 1)
		assert_eq(_modal.mapping_cancelled.get_connections().size(), 1)

	func test_cancel_restores_bindings_from_attach_time() -> void:
		LocalCoopManager.bind_device(0, 1)
		_orchestrator.attach(_modal)

		LocalCoopManager.bind_device(0, 2)
		_modal.mapping_cancelled.emit()

		assert_eq(LocalCoopManager.get_player_for_device(0), 1,
				"cancel should restore the bindings from when the modal was attached")

	func test_second_attach_keeps_first_snapshot() -> void:
		_orchestrator.attach(_modal)
		LocalCoopManager.bind_device(0, 1)

		_orchestrator.attach(_modal)
		_modal.mapping_cancelled.emit()

		assert_eq(LocalCoopManager.get_player_for_device(0), LocalCoopManager.PRIMARY_SLOT,
				"a repeated attach must not re-snapshot the later bindings")

	func test_attach_does_not_route_rejections_to_modal() -> void:
		_orchestrator.attach(_modal)
		_modal.show_modal()
		LocalCoopManager.bind_device(0, 1)

		LobbyManager.reject_add_player.emit(1, "lobby full")

		assert_false(_modal._toast_panel.visible, "orchestrator no longer toasts on the modal")
		assert_eq(_orchestrator.seat_rejected.get_connections().size(), 0)
