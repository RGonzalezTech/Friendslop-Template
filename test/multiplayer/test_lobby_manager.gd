extends BaseNetworkGutTest

var _lobby_manager: LobbyManagerCode
var _mock_scene_manager: SceneManagerCode

func before_each():
	setup_server()
	_lobby_manager = LobbyManagerCode.new()
	
	# Dependency Injection for SceneManager
	_mock_scene_manager = double(SceneManagerCode).new()
	
	_server_node.add_child(_lobby_manager)
	
	# OnReady sets the scene manager, so we need to set it after adding to tree
	_lobby_manager.scene_manager = _mock_scene_manager

func after_each():
	teardown_server()
	_mock_scene_manager.free()
	if _lobby_manager:
		_lobby_manager.free()

#region Lobby Setup

func test_reset_lobby_clears_players_and_state():
	# Setup "Nuclear" scenario
	# Add a child node manually to simulate players
	var dummy_player = Node.new()
	dummy_player.name = "999"
	_lobby_manager._lobby_players_container.add_child(dummy_player)
	
	_lobby_manager.current_lobby.host_id = 999
	_lobby_manager.current_lobby.state = Lobby.State.IN_GAME
	
	_lobby_manager.reset_lobby()
	
	# reset_lobby uses queue_free, so we must wait for it to be processed
	await wait_process_frames(2)
	
	assert_eq(_lobby_manager._lobby_players_container.get_child_count(), 0, "LobbyPlayers container should be empty")
	assert_eq(_lobby_manager.current_lobby.host_id, 1, "Host ID should reset to 1")
	assert_eq(_lobby_manager.current_lobby.state, Lobby.State.NOT_CONNECTED, "State should be NOT_CONNECTED")

func test_initialize_lobby_as_host_sets_server_state():
	# Verify setup
	assert_true(_lobby_manager.multiplayer.is_server(), "Should be server")
	
	_lobby_manager.initialize_lobby_as_host()
	
	assert_eq(_lobby_manager.current_lobby.host_id, _lobby_manager.multiplayer.get_unique_id(), "Host ID should match local ID")
	
	# Check if player was added
	var players = _lobby_manager.get_all_players()
	assert_eq(players.size(), 1, "Should have 1 player (host)")
	assert_eq(players[0].peer_id, _lobby_manager.multiplayer.get_unique_id(), "Player ID should match host")

#endregion

#region LobbyPlayer Handling

const PEER_IDS = [1, 20, 123, 456, 789, 10]
func test_creates_lobby_player_from_peer_id(peer_id = use_parameters(PEER_IDS)):
	var lobby_player = _lobby_manager.create_player(peer_id)
	assert_is(lobby_player, LobbyPlayer, "Lobby player should be a LobbyPlayer")
	assert_eq(lobby_player.peer_id, peer_id, "Lobby player peer ID should be %d" % [peer_id])
	assert_eq(lobby_player.local_player_id, DEFAULT_LOCAL_PLAYER_ID, "Lobby player local player ID should be %d" % [DEFAULT_LOCAL_PLAYER_ID])
	lobby_player.free()

func test_creates_guest_lobby_player_if_parent_exists(peer_id = use_parameters(PEER_IDS)):
	var lobby_player_before_parent = _lobby_manager.create_player(peer_id, 1)
	assert_null(lobby_player_before_parent, "Lobby player should be null before parent exists")
	
	# Create parent node
	var parent = _lobby_manager.create_player(peer_id)
	assert_not_null(parent, "Parent should not be null")
	assert_eq(parent.local_player_id, DEFAULT_LOCAL_PLAYER_ID, "Parent local player ID should be default")
	
	# "Spawn" it
	_lobby_manager._lobby_players_container.add_child(parent)
	
	var lobby_player = _lobby_manager.create_player(peer_id, 1)
	assert_is(lobby_player, LobbyPlayer, "Lobby player should be a LobbyPlayer")
	assert_eq(lobby_player.peer_id, peer_id, "Lobby player peer ID should be %d" % [peer_id])
	assert_eq(lobby_player.local_player_id, 1, "Lobby player local player ID should be 1")
	assert_eq(lobby_player._parent_lobby_player, parent, "Lobby player should have parent")
	lobby_player.free()
	parent.free()

const DEFAULT_LOCAL_PLAYER_ID = LobbyPlayer.DEFAULT_LOCAL_PLAYER_ID
# Peer ID, Local Player ID
const SPAWN_PARAMS: Array = [
	[1, DEFAULT_LOCAL_PLAYER_ID],
	[20, DEFAULT_LOCAL_PLAYER_ID],
	[123, -1],
	[456, 1],
	[789, 2],
	[10, 3]
]
# We just test with local_player_id = 0
# Because otherwise, we have to setup the environment
func test_spawn_function_creates_lobby_player():
	var peer_id = 2
	var result = _lobby_manager._spawn_player([peer_id, 0])
	
	assert_not_null(result, "Spawn result should not be null")
	assert_is(result, LobbyPlayer, "Result should be LobbyPlayer")
	assert_eq(result.peer_id, peer_id, "Peer ID should be %d" % [peer_id])
	assert_eq(result.local_player_id, 0, "Device index should be 0")
	# _spawn_player returns a node but doesn't add it to tree (MultiplayerSpawner does that)
	# So we should free it manually to avoid leaks, as success/failures might leave it dangling?
	# result is an Object.
	result.free()

func test_get_players_by_peer_id(params = use_parameters(SPAWN_PARAMS)):
	var peer_id = params[0]
	var local_player_id = params[1]

	# We want to add a player with peer_id, local_player_id
	# and make sure that get_players(peer_id), returns a dictionary
	# with local_player_id mapped to the player node.
	
	assert_eq(_lobby_manager.get_players(peer_id), {}, "No players should be found for peer %d" % [peer_id])

	var result = _add_player(peer_id, local_player_id)

	var found_players = _lobby_manager.get_players(peer_id)
	assert_eq(found_players.size(), 1, "Should have 1 player for peer %d" % [peer_id])
	assert_eq(found_players[local_player_id], result, "Player node should be retrieved")

	# cleanup
	result.queue_free()
	await wait_process_frames(2)

	# test that the player is no longer found
	assert_eq(_lobby_manager.get_players(peer_id), {}, "No players should be found for peer %d" % [peer_id])

func test_gets_player_by_peer_and_local_id(params = use_parameters(SPAWN_PARAMS)):
	var peer_id = params[0]
	var local_player_id = params[1]
	
	assert_null(_lobby_manager.get_player(peer_id, local_player_id), "Player node should not exist before peer is connected")

	# manually spawn and add player
	var result = _add_player(peer_id, local_player_id)

	assert_eq(_lobby_manager.get_player(peer_id, local_player_id), result, "Player node should be retrieved")

	# cleanup
	result.queue_free()
	await wait_process_frames(2)
	assert_null(_lobby_manager.get_player(peer_id, local_player_id), "Player node should be removed for disconnected peer")

func test_get_local_player_returns_peer_one():
	var local_id = DEFAULT_LOCAL_PLAYER_ID
	assert_null(_lobby_manager.get_local_player(local_id), "Should not find local player before they exist")

	# p1 is another player (peer_id != 1)
	var p1 = _add_player(5, local_id)

	assert_null(_lobby_manager.get_local_player(local_id), "Should still not find local player (peer 5 != 1)")
	assert_eq(_lobby_manager.get_all_players().size(), 1, "Should have 1 total players, though not local")

	var p2 = _add_player(1, local_id)

	assert_eq(_lobby_manager.get_local_player(local_id), p2, "Should return the local player (peer 1)")
	assert_eq(_lobby_manager.get_all_players().size(), 2, "Should have 2 total players, including local")

	p1.queue_free()
	await wait_process_frames(2)

	assert_eq(_lobby_manager.get_local_player(local_id), p2, "Should still return the local player")
	assert_eq(_lobby_manager.get_all_players().size(), 1, "Should have 1 total players, including local")

	p2.queue_free()
	await wait_process_frames(2)

	assert_null(_lobby_manager.get_local_player(local_id), "Should not find local player after removal")
	assert_eq(_lobby_manager.get_all_players().size(), 0, "Should have 0 total players")

func test_get_local_players_returns_peer_one():
	assert_eq(_lobby_manager.get_local_players().size(), 0, "Should have 0 local players")

	# p1 is another player (peer_id != 1)
	var p1 = _add_player(5, 0)

	assert_eq(_lobby_manager.get_local_players().size(), 0, "Should still have 0 local players")
	assert_eq(_lobby_manager.get_all_players().size(), 1, "Should have 1 total players, though not local")

	var p2 = _add_player(1, 0)

	assert_eq(_lobby_manager.get_local_players().size(), 1, "Should have 1 local player")
	assert_eq(_lobby_manager.get_all_players().size(), 2, "Should have 2 total players, including local")

	p1.queue_free()
	await wait_process_frames(2)

	assert_eq(_lobby_manager.get_local_players().size(), 1, "Should have 1 local player")
	assert_eq(_lobby_manager.get_all_players().size(), 1, "Should have 1 total players, including local")

	p2.queue_free()
	await wait_process_frames(2)

	assert_eq(_lobby_manager.get_local_players().size(), 0, "Should have 0 local players")
	assert_eq(_lobby_manager.get_all_players().size(), 0, "Should have 0 total players")

func test_multiple_local_players_on_same_peer():
	assert_eq(_lobby_manager.get_local_players().size(), 0, "Initial count should be 0")

	# Add local player 1 (device 0)
	var lp1 = _add_player(1, 0)
	# Add local player 2 (device 1)
	var lp2 = _add_player(1, 1)

	assert_eq(_lobby_manager.get_local_players().size(), 2, "Should have 2 local players")
	assert_eq(_lobby_manager.get_local_player(0), lp1, "Device 0 should be lp1")
	assert_eq(_lobby_manager.get_local_player(1), lp2, "Device 1 should be lp2")

	# Removal of one
	lp1.queue_free()
	await wait_process_frames(2)
	assert_eq(_lobby_manager.get_local_players().size(), 1, "Should have 1 local player after removing device 0")
	assert_null(_lobby_manager.get_local_player(0), "Device 0 should be null")
	assert_eq(_lobby_manager.get_local_player(1), lp2, "Device 1 should still be lp2")

	# Removal of other
	lp2.queue_free()
	await wait_process_frames(2)
	assert_eq(_lobby_manager.get_local_players().size(), 0, "Should have 0 local players")

func test_get_all_players_returns_an_array():
	assert_eq(_lobby_manager.get_all_players().size(), 0, "Should have 0 total players")

	# Add local player 1 (device 0)
	var lp1 = _add_player(1, 0)
	# Add local player 2 (device 1)
	var lp2 = _add_player(1, 1)

	assert_eq(_lobby_manager.get_all_players().size(), 2, "Should have 2 total players")
	assert_eq(_lobby_manager.get_all_players()[0], lp1, "First player should be lp1")
	assert_eq(_lobby_manager.get_all_players()[1], lp2, "Second player should be lp2")

	# Removal of one
	lp1.queue_free()
	await wait_process_frames(2)
	assert_eq(_lobby_manager.get_all_players().size(), 1, "Should have 1 total player after removing device 0")
	assert_eq(_lobby_manager.get_all_players()[0], lp2, "First player should be lp2")

	# Removal of other
	lp2.queue_free()
	await wait_process_frames(2)
	assert_eq(_lobby_manager.get_all_players().size(), 0, "Should have 0 total players")

func test_get_all_player_peer_ids_returns_integer_array():
	assert_eq(_lobby_manager.get_all_player_peer_ids().size(), 0, "Should have 0 total peer ids")

	# Add local player 1 (device 0)
	var lp1 = _add_player(1, 0)
	# Add local player 2 (device 1)
	var lp2 = _add_player(1, 1)
	# Add remote player 3 (peer_id 2)
	var rp1 = _add_player(2, 0)

	assert_eq(_lobby_manager.get_all_player_peer_ids(), [1, 2], "Should have peer ids 1 and 2")
	
	# Removal of one
	lp1.queue_free()
	await wait_process_frames(2)
	assert_eq(_lobby_manager.get_all_player_peer_ids(), [1, 2], "Should have peer ids 1 and 2")
	
	# Removal of other
	lp2.queue_free()
	await wait_process_frames(2)
	assert_eq(_lobby_manager.get_all_player_peer_ids(), [2], "Should have peer id 2")
	
	# Removal of remote
	rp1.queue_free()
	await wait_process_frames(2)
	assert_eq(_lobby_manager.get_all_player_peer_ids(), [], "Should have 0 total peer ids")

func test_emits_status_update_for_spawned_lobby_players(params = use_parameters(SPAWN_PARAMS)):
	var peer_id = params[0]
	var local_player_id = params[1]
	
	watch_signals(_lobby_manager)
	
	# Manual node addition (simulates MultiplayerSpawner behavior)
	var p_node = _add_player(peer_id, local_player_id)

	# updating the player emits the player_status_update signal
	assert_signal_not_emitted(_lobby_manager.player_status_update)
	p_node.status = LobbyPlayer.Status.SYNCED
	assert_signal_emitted_with_parameters(_lobby_manager.player_status_update, [peer_id, local_player_id, LobbyPlayer.Status.SYNCED])

	p_node.free()

func test_emits_player_joined_and_left(params = use_parameters(SPAWN_PARAMS)):
	var peer_id = params[0]
	var local_player_id = params[1]
	
	watch_signals(_lobby_manager)
	
	# player_joined
	assert_signal_not_emitted(_lobby_manager.player_joined)
	
	# Manual node addition (simulates MultiplayerSpawner behavior)
	var p_node = _add_player(peer_id, local_player_id)
	assert_signal_emitted_with_parameters(_lobby_manager.player_joined, [peer_id, local_player_id])
	
	# player_left
	assert_signal_not_emitted(_lobby_manager.player_left)
	_lobby_manager._lobby_players_container.remove_child(p_node)
	assert_signal_emitted_with_parameters(_lobby_manager.player_left, [peer_id, local_player_id])

	# cleanup
	p_node.free()

func test_spawn_and_remove_lobby_player_on_peer_connection():
	# Test _on_peer_connected
	var peer_id = 456

	assert_null(_lobby_manager.get_player(peer_id), "Player node should not exist before peer is connected")
	_lobby_manager._on_peer_connected(peer_id)
	var p = _lobby_manager.get_player(peer_id)
	assert_not_null(p, "Player node should be spawned for connected peer")

	# Test _on_peer_disconnected
	_lobby_manager._on_peer_disconnected(peer_id)
	await wait_process_frames(2) # queue_free
	assert_null(_lobby_manager.get_player(peer_id), "Player node should be removed for disconnected peer")

func test_update_player_status_updates_found_local_players():
	# Base player (It's a mocked player)
	var new_player = _add_player(1, 0)

	# Update the status on a guest player (fails silently)
	_lobby_manager.update_player_status(LobbyPlayer.Status.SYNCED, 1)
	assert_not_called(new_player.set_status)

	# Update status on the host player (succeeds)
	_lobby_manager.update_player_status(LobbyPlayer.Status.SYNCED, 0)
	assert_called(new_player.set_status.bind(LobbyPlayer.Status.SYNCED))

	# Now that it exists, the status update should go through
	var second_player = _add_player(1, 1)
	_lobby_manager.update_player_status(LobbyPlayer.Status.SYNCED, 1)
	assert_called(second_player.set_status.bind(LobbyPlayer.Status.SYNCED))

func test_update_all_local_player_status_updates_all_found_local_players():
	var p1 = _add_player(1, 0)
	var p2 = _add_player(1, 1)
	var p3 = _add_player(2, 0) # Remote player

	_lobby_manager.update_all_local_player_status(LobbyPlayer.Status.SYNCED)
	# Both should have been called
	assert_called(p1.set_status.bind(LobbyPlayer.Status.SYNCED))
	assert_called(p2.set_status.bind(LobbyPlayer.Status.SYNCED))
	# Third should _not_ have been called
	assert_not_called(p3.set_status)

func test_update_player_name_only_updates_host():
	var p1 = _add_player(1, 0)
	var p2 = _add_player(1, 1)
	var p3 = _add_player(2, 0) # Remote player

	_lobby_manager.update_player_name("New Name")
	# Host player name delegation is tested on LobbyPlayer
	assert_called(p1.update_player_name.bind("New Name"))
	assert_not_called(p2.update_player_name)
	assert_not_called(p3.update_player_name)

#endregion

#region 89-default-player-names: Starting Names

func test_first_player_starts_as_player_1():
	_lobby_manager.initialize_lobby_as_host()
	assert_eq(_lobby_manager.get_player(1).player_name, "Player 1", "Host should start as Player 1")

func test_each_player_gets_the_next_starting_name():
	_lobby_manager._add_player(1)
	_lobby_manager._add_player(20)
	_lobby_manager._add_player(30)
	assert_eq(_get_player_names([1, 20, 30]), ["Player 1", "Player 2", "Player 3"])

func test_starting_name_is_reused_after_a_player_leaves():
	_lobby_manager._add_player(1)
	_lobby_manager._add_player(20)
	_lobby_manager._add_player(30)

	_lobby_manager._on_peer_disconnected(20)
	await wait_process_frames(2)
	_lobby_manager._add_player(40)

	assert_eq(_get_player_names([1, 30, 40]), ["Player 1", "Player 3", "Player 2"],
		"The new player takes the freed number and the others keep their names")

func test_starting_name_ignores_players_queued_for_deletion():
	_lobby_manager._add_player(1)
	_lobby_manager._add_player(20)

	_lobby_manager._on_peer_disconnected(20)
	_lobby_manager._add_player(30) # Same frame: peer 20's node still exists

	assert_eq(_lobby_manager.get_player(30).player_name, "Player 2")

func test_starting_name_skips_number_taken_by_a_rename():
	_lobby_manager._add_player(1)
	_lobby_manager.get_player(1).player_name = "Player 2"

	_lobby_manager._add_player(20)
	_lobby_manager._add_player(30)

	assert_eq(_get_player_names([1, 20, 30]), ["Player 2", "Player 1", "Player 3"])

func test_guests_derive_their_name_and_do_not_use_up_a_number():
	_lobby_manager._add_player(1)
	_lobby_manager._add_player(1, 1)
	_lobby_manager._add_player(20)

	assert_eq(_lobby_manager.get_player(1, 1).player_name, "Player 1 (1)", "Guest name comes from its parent")
	assert_eq(_lobby_manager.get_player(20).player_name, "Player 2", "Guests should not take a number")

func _get_player_names(peer_ids: Array) -> Array:
	return peer_ids.map(func(peer_id: int) -> String: return _lobby_manager.get_player(peer_id).player_name)

#endregion

#region Scene Management

func test_scene_transition_on_map_change():
	var test_path = "res://scenes/maps/TestMap.tscn"
	
	# Trigger map change
	_lobby_manager.current_lobby.active_scene_path = test_path
	
	# Assert that SceneManager.start_transition_to was called with the correct path
	assert_called(_mock_scene_manager.start_transition_to.bind(test_path))

func test_connection_shutdown_resets_lobby_and_returns_to_menu():
	var reason = "Kicked for being too cool"
	_lobby_manager._on_connection_shutdown(reason)
	
	assert_eq(_lobby_manager.disconnection_reason, reason, "Reason should be stored")
	assert_called(_mock_scene_manager.go_to_main_menu)
	# Verify lobby reset
	assert_eq(_lobby_manager.current_lobby.state, Lobby.State.NOT_CONNECTED)

func test_scene_load_failed_returns_to_menu_with_reason():
	var reason = "File corrupted"
	_lobby_manager._on_scene_load_failed(reason)
	
	assert_eq(_lobby_manager.disconnection_reason, reason, "Reason should be stored")
	assert_called(_mock_scene_manager.go_to_main_menu)
	
func test_updates_player_status_on_scene_loading_update():
	var lp1 = _add_player(1, DEFAULT_LOCAL_PLAYER_ID)
	var lp2 = _add_player(1, 1) # Local guest player
	var rp1 = _add_player(2, 0) # Remote player 1
	var rp2 = _add_player(3, 0) # Remote player 2
	
	# Simulate transition start (is_loading = true)
	_lobby_manager._on_scene_loading_update(true)
	assert_called(lp1.set_status.bind(LobbyPlayer.Status.SCENE_LOADING))
	assert_called(lp2.set_status.bind(LobbyPlayer.Status.SCENE_LOADING))
	assert_not_called(rp1.set_status)
	assert_not_called(rp2.set_status)
	
	# Simulate transition end (is_loading = false)
	_lobby_manager._on_scene_loading_update(false)
	assert_called(lp1.set_status.bind(LobbyPlayer.Status.SYNCED))
	assert_called(lp2.set_status.bind(LobbyPlayer.Status.SYNCED))
	assert_not_called(rp1.set_status)
	assert_not_called(rp2.set_status)

#endregion

#region 43-lobby-join-requests: Capacity Gating

func test_peer_connected_accepted_when_lobby_has_room():
	_lobby_manager.current_lobby.max_players = 4

	var peer_id = 456
	assert_null(_lobby_manager.get_player(peer_id), "No player before connect")

	_lobby_manager._on_peer_connected(peer_id)

	var p = _lobby_manager.get_player(peer_id)
	assert_not_null(p, "Player should be spawned when lobby has room")
	await wait_process_frames(2)

func test_peer_connected_rejected_when_lobby_full():
	_lobby_manager.current_lobby.max_players = 1
	_add_player(1, 0)  # fill the only slot

	var peer_id = 789
	_lobby_manager._on_peer_connected(peer_id)

	# 789 is a fake peer, so ENet reports it unknown. The error is evidence that
	# the full-lobby branch called disconnect_peer() on it.
	assert_engine_error("peers.has(p_peer)")
	var players = _lobby_manager.get_players(peer_id)
	assert_eq(players.size(), 0, "No players should be spawned for rejected peer")

#endregion

#region 43-lobby-join-requests: _request_add_player RPC

func test_request_add_player_success():
	var host_id = _lobby_manager.multiplayer.get_unique_id()
	_add_player(host_id, 0)

	_lobby_manager._request_add_player.rpc_id(1, 1)
	await wait_process_frames(2)

	var guest = _lobby_manager.get_player(host_id, 1)
	assert_not_null(guest, "Guest player should be spawned")
	assert_eq(guest.local_player_id, 1, "Guest should have local_player_id=1")

func test_request_add_player_rejected_when_full():
	_lobby_manager.current_lobby.max_players = 1

	var host_id = _lobby_manager.multiplayer.get_unique_id()
	_add_player(host_id, 0)

	watch_signals(_lobby_manager)

	_lobby_manager._request_add_player.rpc_id(1, 1)
	await wait_process_frames(2)

	assert_null(_lobby_manager.get_player(host_id, 1), "Guest should NOT be spawned when full")

func test_request_add_player_rejected_no_host():
	var host_id = _lobby_manager.multiplayer.get_unique_id()

	_lobby_manager._request_add_player.rpc_id(1, 1)
	await wait_process_frames(2)

	assert_null(_lobby_manager.get_player(host_id, 1), "Guest should NOT be spawned without host player")

func test_request_add_player_guest_success():
	var host_id = _lobby_manager.multiplayer.get_unique_id()
	_add_player(host_id, 0)

	_lobby_manager._request_add_player.rpc_id(1, 1)
	await wait_process_frames(2)

	var guest = _lobby_manager.get_player(host_id, 1)
	assert_not_null(guest, "Guest player should be spawned")
	assert_eq(guest.local_player_id, 1, "Guest should have local_player_id=1")
	assert_eq(guest._parent_lobby_player, _lobby_manager.get_player(host_id, 0), "Guest should reference host as parent")

#endregion

#region 43-lobby-join-requests: _request_remove_player RPC

func test_request_remove_player_removes_guest():
	var host_id = _lobby_manager.multiplayer.get_unique_id()
	_add_player(host_id, 0)
	var guest = _add_player(host_id, 1)

	var count_before = _lobby_manager._lobby_players_container.get_child_count()

	_lobby_manager._request_remove_player.rpc_id(1, 1)
	await wait_process_frames(2)

	assert_null(_lobby_manager.get_player(host_id, 1), "Guest should be removed")
	assert_eq(_lobby_manager._lobby_players_container.get_child_count(), count_before - 1, "Container should have one fewer child")

func test_request_remove_player_refuses_host():
	var host_id = _lobby_manager.multiplayer.get_unique_id()
	_add_player(host_id, 0)

	var count_before = _lobby_manager._lobby_players_container.get_child_count()

	_lobby_manager._request_remove_player.rpc_id(1, 0)
	await wait_process_frames(2)

	assert_not_null(_lobby_manager.get_player(host_id, 0), "Host should NOT be removed")
	assert_eq(_lobby_manager._lobby_players_container.get_child_count(), count_before, "Container should not change")

func test_request_remove_player_nonexistent():
	var count_before = _lobby_manager._lobby_players_container.get_child_count()

	_lobby_manager._request_remove_player.rpc_id(1, 99)
	await wait_process_frames(2)

	assert_eq(_lobby_manager._lobby_players_container.get_child_count(), count_before, "Container should not change")

#endregion

#region 43-lobby-join-requests: has_room() / container tracking

func test_has_room_when_empty():
	assert_true(_lobby_manager.has_room(), "Should have room when container is empty")

func test_has_room_when_full():
	_lobby_manager.current_lobby.max_players = 2
	_add_player(1, 0)
	_add_player(2, 0)
	assert_false(_lobby_manager.has_room(), "Should NOT have room when container equals max_players")

func test_has_room_after_player_removed():
	_lobby_manager.current_lobby.max_players = 2
	_add_player(1, 0)
	var p2 = _add_player(2, 0)
	assert_false(_lobby_manager.has_room(), "Full before removal")

	p2.queue_free()
	await wait_process_frames(2)
	assert_true(_lobby_manager.has_room(), "Should have room after player removed")

func test_has_room_ignores_players_queued_for_deletion():
	_lobby_manager.current_lobby.max_players = 2
	_add_player(1, 0)
	var p2 = _add_player(2, 0)
	assert_false(_lobby_manager.has_room(), "Full before queue_free")

	p2.queue_free()
	assert_true(_lobby_manager.has_room(), "A player queued for deletion no longer counts")

func test_has_room_after_reset():
	_lobby_manager.current_lobby.max_players = 1
	_add_player(1, 0)
	assert_false(_lobby_manager.has_room(), "Full before reset")

	_lobby_manager.reset_lobby()
	await wait_process_frames(2)
	assert_true(_lobby_manager.has_room(), "Should have room after reset")

func test_has_room_matches_container():
	var host_id = _lobby_manager.multiplayer.get_unique_id()

	assert_eq(_lobby_manager.has_room(), _lobby_manager._lobby_players_container.get_child_count() < _lobby_manager.current_lobby.max_players,
		"has_room should match container vs max_players initially")

	_add_player(host_id, 0)
	assert_eq(_lobby_manager.has_room(), _lobby_manager._lobby_players_container.get_child_count() < _lobby_manager.current_lobby.max_players,
		"has_room should match container after add 1")

	_add_player(host_id, 1)
	assert_eq(_lobby_manager.has_room(), _lobby_manager._lobby_players_container.get_child_count() < _lobby_manager.current_lobby.max_players,
		"has_room should match container after add 2")

	_add_player(2, 0)
	assert_eq(_lobby_manager.has_room(), _lobby_manager._lobby_players_container.get_child_count() < _lobby_manager.current_lobby.max_players,
		"has_room should match container after add 3")

#endregion

#region 43-lobby-join-requests: _reject_add_player signal

func test_reject_add_player_emits_signal():
	watch_signals(_lobby_manager)

	_lobby_manager._reject_add_player(1, "lobby full")
	await wait_process_frames(1)

	assert_signal_emitted_with_parameters(_lobby_manager.reject_add_player, [1, "lobby full"])

#endregion

func _add_player(peer_id: int, local_player_id: int) -> LobbyPlayer:
	var params := [peer_id, local_player_id]
	var lobby_player = double(LobbyPlayer).new()
	lobby_player.peer_id = peer_id
	lobby_player.local_player_id = local_player_id
	_lobby_manager._lobby_players_container.add_child(lobby_player)
	return lobby_player

class TestAddLocalPlayer:
	extends BaseNetworkGutTest

	var _server_lobby_manager: LobbyManagerCode
	var _client_lobby_manager: LobbyManagerCode

	func after_each():
		# Free managers while peers are still open, so despawns don't hit a closed peer.
		if _server_lobby_manager:
			_server_lobby_manager.free()
		if _client_lobby_manager:
			_client_lobby_manager.free()
		teardown_server()
		teardown_client()

	func test_add_local_player_as_host_bypasses_rpc():
		setup_server()
		_server_lobby_manager = LobbyManagerCode.new()
		_server_node.add_child(_server_lobby_manager)
		var mock_sm = double(SceneManagerCode).new()
		_server_lobby_manager.scene_manager = mock_sm

		var host_id = _server_lobby_manager.multiplayer.get_unique_id()
		# Add host player first (required for guest creation)
		_server_lobby_manager._add_player(host_id, 0)
		await wait_process_frames(2)
		# Call wrapper
		_server_lobby_manager.add_local_player(1)
		await wait_process_frames(2)
		var guest = _server_lobby_manager.get_player(host_id, 1)
		assert_not_null(guest, "Guest player should be spawned directly on host")
		assert_eq(guest.peer_id, host_id, "Guest should have correct peer_id")
		assert_eq(guest.local_player_id, 1, "Guest should have local_player_id=1")

	func _make_host_manager_with_host_player() -> int:
		setup_server()
		_server_lobby_manager = LobbyManagerCode.new()
		_server_node.add_child(_server_lobby_manager)
		_server_lobby_manager.scene_manager = double(SceneManagerCode).new()
		var host_id: int = _server_lobby_manager.multiplayer.get_unique_id()
		_server_lobby_manager._add_player(host_id, 0)
		await wait_process_frames(2)
		return host_id

	func test_add_local_player_as_host_rejects_when_lobby_full():
		var host_id: int = await _make_host_manager_with_host_player()
		_server_lobby_manager.current_lobby.max_players = 1
		watch_signals(_server_lobby_manager)

		_server_lobby_manager.add_local_player(1)
		await wait_process_frames(2)

		assert_null(_server_lobby_manager.get_player(host_id, 1), "No guest should be added when full")
		assert_signal_emitted_with_parameters(_server_lobby_manager.reject_add_player, [1, "lobby full"])

	func test_add_local_player_as_host_rejects_duplicate_seat():
		var host_id: int = await _make_host_manager_with_host_player()
		_server_lobby_manager.add_local_player(1)
		await wait_process_frames(2)
		var count_before: int = _server_lobby_manager._lobby_players_container.get_child_count()
		watch_signals(_server_lobby_manager)

		_server_lobby_manager.add_local_player(1)
		await wait_process_frames(2)

		assert_eq(_server_lobby_manager._lobby_players_container.get_child_count(), count_before,
			"Duplicate add must not spawn a second node")
		assert_signal_emitted_with_parameters(_server_lobby_manager.reject_add_player, [1, "seat already exists"])

	func test_add_local_player_as_host_rejects_without_primary_player():
		setup_server()
		_server_lobby_manager = LobbyManagerCode.new()
		_server_node.add_child(_server_lobby_manager)
		_server_lobby_manager.scene_manager = double(SceneManagerCode).new()
		watch_signals(_server_lobby_manager)

		_server_lobby_manager.add_local_player(1)
		await wait_process_frames(2)

		assert_eq(_server_lobby_manager._lobby_players_container.get_child_count(), 0)
		assert_signal_emitted_with_parameters(_server_lobby_manager.reject_add_player, [1, "no host player for peer"])

	func test_request_add_player_local_call_uses_own_peer_id():
		var host_id: int = await _make_host_manager_with_host_player()

		# Direct call: get_remote_sender_id() is 0, must resolve to our own peer id.
		_server_lobby_manager._request_add_player(1)
		await wait_process_frames(2)

		assert_not_null(_server_lobby_manager.get_player(host_id, 1), "Local-call sender id 0 should map to host peer")

	## Builds a LobbyManager on both server and client under the same node name, so
	## client RPCs resolve on the server, then waits for the client to connect.
	## The server spawns the client's primary player on connect. Returns the client's peer id.
	func _setup_server_and_connected_client() -> int:
		_setup_named_server()
		return await _setup_connected_client()

	func _setup_named_server() -> void:
		setup_server()
		_server_lobby_manager = LobbyManagerCode.new()
		_server_lobby_manager.name = "LobbyManager"
		_server_node.add_child(_server_lobby_manager)
		_server_lobby_manager.scene_manager = double(SceneManagerCode).new()

	func _setup_connected_client() -> int:
		setup_client()
		_client_lobby_manager = LobbyManagerCode.new()
		_client_lobby_manager.name = "LobbyManager"
		_client_node.add_child(_client_lobby_manager)
		_client_lobby_manager.scene_manager = double(SceneManagerCode).new()

		assert_true(await wait_for_client_connected(), "Client should connect before sending RPCs")
		await wait_process_frames(2)
		return _client_node.multiplayer.get_unique_id()

	func test_add_local_player_as_client_uses_rpc():
		var client_id := await _setup_server_and_connected_client()
		assert_not_null(_server_lobby_manager.get_player(client_id, 0), "Server should have spawned the client's primary player")

		# On client, add_local_player sends RPC to server, no local spawn
		var count_before = _client_lobby_manager._lobby_players_container.get_child_count()
		_client_lobby_manager.add_local_player(1)
		assert_eq(_client_lobby_manager._lobby_players_container.get_child_count(), count_before,
			"Client should not spawn player locally; dispatches RPC to server instead")
		await wait_process_frames(4)
		assert_not_null(_server_lobby_manager.get_player(client_id, 1), "Server should spawn the guest from the RPC")

	func test_remove_local_player_as_host_calls_direct():
		setup_server()
		_server_lobby_manager = LobbyManagerCode.new()
		_server_node.add_child(_server_lobby_manager)
		var mock_sm = double(SceneManagerCode).new()
		_server_lobby_manager.scene_manager = mock_sm

		var host_id = _server_lobby_manager.multiplayer.get_unique_id()
		_server_lobby_manager._add_player(host_id, 0)
		_server_lobby_manager._add_player(host_id, 1)
		await wait_process_frames(2)
		var count_before = _server_lobby_manager._lobby_players_container.get_child_count()
		_server_lobby_manager.remove_local_player(1)
		await wait_process_frames(2)
		assert_null(_server_lobby_manager.get_player(host_id, 1), "Guest should be removed directly on host")
		assert_eq(_server_lobby_manager._lobby_players_container.get_child_count(), count_before - 1,
			"Container should have one fewer child")

	func test_remove_local_player_refuses_default_id():
		setup_server()
		_server_lobby_manager = LobbyManagerCode.new()
		_server_node.add_child(_server_lobby_manager)
		var mock_sm = double(SceneManagerCode).new()
		_server_lobby_manager.scene_manager = mock_sm

		var host_id = _server_lobby_manager.multiplayer.get_unique_id()
		_server_lobby_manager._add_player(host_id, 0)
		await wait_process_frames(2)

		var count_before = _server_lobby_manager._lobby_players_container.get_child_count()
		_server_lobby_manager.remove_local_player(0)
		await wait_process_frames(2)
		# DEFAULT_LOCAL_PLAYER_ID (0) is guarded — host player must NOT be removed
		assert_not_null(_server_lobby_manager.get_player(host_id, 0), "Host player should NOT be removed")
		assert_eq(_server_lobby_manager._lobby_players_container.get_child_count(), count_before,
			"Container should not change when removing DEFAULT_LOCAL_PLAYER_ID")

	func test_remove_local_player_as_client_uses_rpc():
		var client_id := await _setup_server_and_connected_client()
		_server_lobby_manager._add_player(client_id, 1)
		await wait_process_frames(4)
		assert_not_null(_server_lobby_manager.get_player(client_id, 1), "Precondition: server has the guest")

		# On client, remove_local_player sends RPC to server; no local effect
		var count_before = _client_lobby_manager._lobby_players_container.get_child_count()
		_client_lobby_manager.remove_local_player(1)
		assert_eq(_client_lobby_manager._lobby_players_container.get_child_count(), count_before,
			"Client should not remove player locally; dispatches RPC to server instead")
		await wait_process_frames(4)
		assert_null(_server_lobby_manager.get_player(client_id, 1), "Server should remove the guest from the RPC")

	func test_request_remove_player_ignored_on_client():
		var client_id := await _setup_server_and_connected_client()
		_server_lobby_manager._add_player(client_id, 1)
		await wait_process_frames(4)
		var client_guest := _client_lobby_manager.get_player(client_id, 1)
		assert_not_null(client_guest, "Precondition: guest replicated to the client")

		# Direct call: sender id 0 maps to the client's own id.
		_client_lobby_manager._request_remove_player(1)
		await wait_process_frames(2)

		assert_true(is_instance_valid(client_guest), "Client must not free seats itself")
		if is_instance_valid(client_guest):
			assert_false(client_guest.is_queued_for_deletion(), "Client must not queue seats for deletion")

	func test_client_sees_the_same_names_as_the_server():
		_setup_named_server()
		_server_lobby_manager._add_player(1)
		_server_lobby_manager._add_player(1, 1)
		_server_lobby_manager._add_player(50)
		# Renamed before the client joins
		_server_lobby_manager.get_player(1).player_name = "Captain"

		var client_id := await _setup_connected_client()
		await wait_process_frames(4)

		var expected := {"1_0": "Captain", "1_1": "Captain (1)", "50_0": "Player 2", "%d_0" % client_id: "Player 1"}
		assert_eq(_get_names_by_node(_server_lobby_manager), expected, "Server names")
		assert_eq(_get_names_by_node(_client_lobby_manager), expected, "Client names")

	func test_client_creates_players_with_their_starting_name():
		await _setup_server_and_connected_client()
		var names_on_join: Array[String] = []
		_client_lobby_manager.player_joined.connect(func(peer_id: int, local_player_id: int) -> void:
			names_on_join.append(_client_lobby_manager.get_player(peer_id, local_player_id).player_name))

		_server_lobby_manager._add_player(50)
		await wait_process_frames(4)

		assert_eq(names_on_join, ["Player 2"] as Array[String], "The name should be set before player_joined")

	func _get_names_by_node(lobby_manager: LobbyManagerCode) -> Dictionary:
		var names := {}
		for player in lobby_manager.get_all_players():
			names[str(player.name)] = player.player_name
		return names
