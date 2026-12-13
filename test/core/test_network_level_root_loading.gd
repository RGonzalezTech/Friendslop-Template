extends GutTest

## When does `NetworkLevelRoot` tell `SceneManager` the level is loaded?
## Clients must wait for every `HandshakeSpawner` in the level to finish its
## replay, so players don't pop in after the loading screen fades (#11).


class FakeSceneManager extends SceneManagerCode:
	var marked_count: int = 0
	## Called at the moment the level marks itself loaded.
	var on_marked: Callable

	func mark_scene_as_loaded(_node: Node) -> void:
		marked_count += 1
		if on_marked.is_valid():
			on_marked.call()


class MockSpawnableResource extends SpawnableResource:
	func spawn(_params: Dictionary) -> Node:
		return Node.new()

	func teardown(node: Node) -> void:
		node.queue_free()


class TestLevelLoadGate:
	extends BaseNetworkGutTest

	var server_sm: FakeSceneManager
	var client_sm: FakeSceneManager

	func before_each() -> void:
		server_sm = autofree(FakeSceneManager.new())
		client_sm = autofree(FakeSceneManager.new())
		setup_server()
		setup_client()
		await wait_process_frames(2) # let the client connect

	func after_each() -> void:
		for child in _server_node.get_children():
			child.free()
		for child in _client_node.get_children():
			child.free()
		teardown_client()
		teardown_server()

	## Builds a level root named "Level", optionally with an "Entities" container
	## and a "Spawner" `HandshakeSpawner` under it. Paths match on server and client.
	func make_level(scene_manager: SceneManagerCode, with_spawner: bool) -> NetworkLevelRoot:
		var root := NetworkLevelRoot.new()
		root.name = "Level"
		root.scene_manager = scene_manager

		if with_spawner:
			var container := Node.new()
			container.name = "Entities"
			root.add_child(container)

			var spawner := HandshakeSpawner.new()
			spawner.name = "Spawner"
			spawner.spawn_path = NodePath("../Entities")
			spawner.spawnables["mock_unit"] = MockSpawnableResource.new()
			root.add_child(spawner)

		return root

	## Marks the engine errors from an RPC sent to a missing "Level/Spawner" as
	## expected. One missed RPC logs several (node not found, null node, bad packet).
	func _handle_missed_broadcast_errors() -> void:
		var handled := 0
		for err in get_errors():
			if err.is_engine_error() and not err.handled:
				err.handled = true
				handled += 1
		assert_gt(handled, 0, "The missed broadcast should have logged engine errors")

	func test_level_without_spawners_marks_loaded_in_ready() -> void:
		var level := make_level(client_sm, false)
		_client_node.add_child(level)

		assert_eq(client_sm.marked_count, 1, "Nothing to wait for, so mark loaded right away")

	func test_server_level_marks_loaded_in_ready() -> void:
		var level := make_level(server_sm, true)
		_server_node.add_child(level)

		assert_eq(server_sm.marked_count, 1, "Server spawners are always synced")

	func test_client_waits_for_spawner_replay() -> void:
		# Server already has the world running with an entity in it (late joiner).
		var server_level := make_level(server_sm, true)
		_server_node.add_child(server_level)
		var server_spawner: HandshakeSpawner = server_level.get_node("Spawner")
		server_spawner.spawn("mock_unit", {})
		await wait_process_frames(2)
		# The live broadcast hits a client that has no level yet, so the engine
		# reports the missing node. That's the late-join case the replay fixes.
		_handle_missed_broadcast_errors()

		var client_level := make_level(client_sm, true)
		var client_container: Node = client_level.get_node("Entities")
		var counts_at_mark: Array[int] = []
		client_sm.on_marked = func(): counts_at_mark.append(client_container.get_child_count())
		_client_node.add_child(client_level)

		assert_eq(client_sm.marked_count, 0, "Client should hold the loading screen until the replay lands")

		await wait_until(func(): return client_sm.marked_count > 0, 2.0)

		assert_eq(counts_at_mark, [1], "Replayed entity should exist when the level is marked loaded")

	func test_client_marks_loaded_after_timeout_if_spawner_never_syncs() -> void:
		# No server level, so the replay request can never be answered.
		var level := make_level(client_sm, true)
		level.spawner_sync_timeout = 0.1
		_client_node.add_child(level)
		assert_eq(client_sm.marked_count, 0)

		await wait_seconds(0.2)

		assert_eq(client_sm.marked_count, 1, "Should give up waiting and mark loaded anyway")

	func test_freed_level_never_marks_loaded() -> void:
		var level := make_level(client_sm, true)
		level.spawner_sync_timeout = 0.1
		_client_node.add_child(level)
		level.free()

		await wait_seconds(0.2)

		assert_eq(client_sm.marked_count, 0, "A level that left the tree should not mark itself loaded")

	func test_spawners_outside_the_level_are_ignored() -> void:
		var stray_container := Node.new()
		stray_container.name = "StrayEntities"
		_client_node.add_child(stray_container)
		var stray := HandshakeSpawner.new()
		stray.name = "StraySpawner"
		stray.spawn_path = stray_container.get_path()
		_client_node.add_child(stray)

		var level := make_level(client_sm, false)
		_client_node.add_child(level)

		assert_eq(client_sm.marked_count, 1, "Only spawners under this level should gate loading")
