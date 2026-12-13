extends GutTest
## Integration tests: real `DeviceMappingModal` + real `DeviceMappingOrchestrator`.

const MODAL_SCENE := preload("res://scenes/ui/device_mapping/DeviceMappingModal.tscn")


## Shared fixture: stub joypads, offline lobby with a primary seat, restored in `after_each`.
class IntegrationTestBase:
	extends GutTest

	var _orchestrator: DeviceMappingOrchestrator
	var _modal: DeviceMappingModal
	var _saved_peer: MultiplayerPeer
	var _saved_bindings: Dictionary
	var _saved_provider: InputProvider
	var _saved_max_players: int

	func before_each() -> void:
		_saved_bindings = LocalCoopManager.get_bindings()
		_saved_provider = LocalCoopManager.input_provider
		var fake_provider: InputProvider = double(InputProvider).new()
		stub(fake_provider, "get_connected_joypads").to_return([0, 1, 2] as Array[int])
		LocalCoopManager.input_provider = fake_provider
		_saved_peer = LobbyManager.multiplayer.multiplayer_peer
		_saved_max_players = LobbyManager.current_lobby.max_players
		LobbyManager.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		LocalCoopManager.restore_bindings({})
		_free_lobby_players()
		var primary := LobbyPlayer.new()
		primary.peer_id = _peer_id()
		primary.local_player_id = LocalCoopManager.PRIMARY_SLOT
		LobbyManager._lobby_players_container.add_child(primary)

		_orchestrator = DeviceMappingOrchestrator.new()
		add_child_autofree(_orchestrator)
		_modal = MODAL_SCENE.instantiate() as DeviceMappingModal
		add_child(_modal)
		_orchestrator.attach(_modal)
		_modal.show_modal()

	func after_each() -> void:
		if is_instance_valid(_modal):
			_modal.free()
		_free_lobby_players()
		LobbyManager.current_lobby.max_players = _saved_max_players
		LobbyManager.multiplayer.multiplayer_peer = _saved_peer
		LocalCoopManager.restore_bindings(_saved_bindings)
		LocalCoopManager.input_provider = _saved_provider

	func _peer_id() -> int:
		return LobbyManager.multiplayer.get_unique_id()

	func _free_lobby_players() -> void:
		for child in LobbyManager._lobby_players_container.get_children():
			LobbyManager._lobby_players_container.remove_child(child)
			child.free()

	func _press_submit() -> void:
		_modal._submit_btn.pressed.emit()


class TestConfirm:
	extends IntegrationTestBase

	func test_confirm_adds_seat_for_moved_device() -> void:
		LocalCoopManager.bind_device(0, 1)

		_press_submit()

		assert_not_null(LobbyManager.get_player(_peer_id(), 1),
				"guest seat for slot 1 should exist after Submit")
		assert_eq(LocalCoopManager.get_player_for_device(0), 1,
				"confirmed bindings are kept")


class TestCancel:
	extends IntegrationTestBase

	func test_dismiss_restores_bindings() -> void:
		LocalCoopManager.bind_device(0, 1)

		_modal.hide()

		assert_eq(LocalCoopManager.get_player_for_device(0), LocalCoopManager.PRIMARY_SLOT,
				"device returns to its snapshot slot")
		assert_null(LobbyManager.get_player(_peer_id(), 1), "no seat is added on cancel")

	func test_cancel_button_restores_bindings() -> void:
		LocalCoopManager.bind_device(1, 2)

		_modal._cancel_btn.pressed.emit()

		assert_eq(LocalCoopManager.get_player_for_device(1), LocalCoopManager.PRIMARY_SLOT)


class TestRejection:
	extends IntegrationTestBase

	func test_rejection_while_open_shows_toast() -> void:
		LocalCoopManager.bind_device(0, 1)

		LobbyManager.reject_add_player.emit(1, "lobby full")

		assert_eq(LocalCoopManager.get_player_for_device(0), LocalCoopManager.PRIMARY_SLOT)
		assert_eq(_modal._toast_label.text, "lobby full")
		assert_true(_modal._toast_panel.visible)

	func test_rejection_after_modal_freed_reverts_without_error() -> void:
		LobbyManager.current_lobby.max_players = 1  # no room: rejection fires during commit
		LocalCoopManager.bind_device(0, 1)

		_press_submit()
		await get_tree().process_frame  # modal queue_frees itself

		assert_false(is_instance_valid(_modal), "precondition: modal is gone")
		assert_eq(LocalCoopManager.get_player_for_device(0), LocalCoopManager.PRIMARY_SLOT,
				"rejected device is back on slot 0")
		assert_true(LobbyManager.reject_add_player.is_connected(_orchestrator._on_reject_add_player),
				"orchestrator stays connected after confirm")

		# A late rejection after the modal is gone must not error and still reverts.
		LocalCoopManager.bind_device(1, 2)
		LobbyManager.reject_add_player.emit(2, "late")
		assert_eq(LocalCoopManager.get_player_for_device(1), LocalCoopManager.PRIMARY_SLOT)

	func test_rejection_after_modal_freed_without_close_does_not_crash() -> void:
		LocalCoopManager.bind_device(0, 1)
		_modal.free()

		LobbyManager.reject_add_player.emit(1, "lobby full")

		assert_eq(LocalCoopManager.get_player_for_device(0), LocalCoopManager.PRIMARY_SLOT)

	func test_second_attach_toasts_once() -> void:
		_modal.hide()
		await get_tree().process_frame
		var second := MODAL_SCENE.instantiate() as DeviceMappingModal
		add_child_autofree(second)
		_orchestrator.attach(second)
		second.show_modal()
		LocalCoopManager.bind_device(0, 1)

		LobbyManager.reject_add_player.emit(1, "full")

		assert_eq(second._toast_label.text, "full")
		assert_eq(_orchestrator.seat_rejected.get_connections().size(), 1,
				"only the live modal's handler is connected")
