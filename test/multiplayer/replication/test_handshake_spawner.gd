extends BaseNetworkGutTest

# --- Mocks ---
class MockSpawnableResource extends SpawnableResource:
	func spawn(params: Dictionary) -> Node:
		var n = Node.new()
		n.name = "MockUnit"
		n.set_meta("test_hp", params.get("hp", 0))
		return n
	
	func teardown(node: Node) -> void:
		node.queue_free()

# --- Test Variables ---
var server_spawner: HandshakeSpawner
var client_spawner: HandshakeSpawner
var server_container: Node
var client_container: Node
var mock_resource: MockSpawnableResource

func before_each():
	setup_server()
	setup_client()
	
	# 1. Setup Test Resources & Containers
	mock_resource = MockSpawnableResource.new()
	
	server_container = Node.new()
	server_container.name = "Entities"
	_server_node.add_child(server_container)
	
	client_container = Node.new()
	client_container.name = "Entities"
	_client_node.add_child(client_container)
	
	# 2. Setup Spawners
	server_spawner = HandshakeSpawner.new()
	server_spawner.name = "Spawner"
	server_spawner.spawn_path = server_container.get_path()
	server_spawner.spawnables["mock_unit"] = mock_resource
	_server_node.add_child(server_spawner)
	
	client_spawner = HandshakeSpawner.new()
	client_spawner.name = "Spawner"
	client_spawner.spawn_path = client_container.get_path()
	client_spawner.spawnables["mock_unit"] = mock_resource
	_client_node.add_child(client_spawner)

	# 3. Wait for connection
	await wait_process_frames(2)

func after_each():
	teardown_client()
	teardown_server()
	# Clear test containers and spawners from the base nodes
	for child in _server_node.get_children():
		child.free()
	for child in _client_node.get_children():
		child.free()

# --- Tests ---

func test_spawn_replicates_to_client():
	watch_signals(client_spawner)
	
	# 1. Server calls spawn
	server_spawner.spawn("mock_unit", {"hp": 100})
	
	# 2. Wait for RPC
	await wait_process_frames(2)
	
	# 3. Verify Server side
	assert_eq(server_container.get_child_count(), 1, "Server should have spawned node")
	
	# 4. Verify Client side
	assert_eq(client_container.get_child_count(), 1, "Client should have spawned node")
	assert_signal_emitted(client_spawner, "spawned", "Client spawner should emit 'spawned'")
	
	if client_container.get_child_count() > 0:
		var node = client_container.get_child(0)
		assert_eq(node.get_meta("test_hp"), 100, "Spawn parameters should be passed")

func test_despawn_replicates_to_client():
	# Setup: Spawn something first
	server_spawner.spawn("mock_unit", {})
	await wait_process_frames(2)
	
	var server_entity = server_container.get_child(0)
	var s_id = server_entity.get_meta("s_id")
	
	watch_signals(client_spawner)
	
	# 1. Server calls despawn
	server_spawner.despawn_id(s_id)
	
	# 2. Wait for RPC
	await wait_process_frames(2)
	
	# 3. Verify
	assert_eq(client_container.get_child_count(), 0, "Client should have removed node")
	assert_signal_emitted(client_spawner, "despawned")

func test_late_join_catchup():
	# 1. Server spawns an entity BEFORE client is "ready"
	server_spawner.spawn("mock_unit", {"hp": 50})
	
	# HandshakeRetryTimer inside the client spawner should automatically 
	# request a replay since the nodes are newly added.
	
	# Wait for the catch-up handshake
	await wait_process_frames(2)
	
	assert_eq(client_container.get_child_count(), 1, "Client should receive existing entities via catchup")
	
	if client_container.get_child_count() > 0:
		var node = client_container.get_child(0)
		assert_eq(node.get_meta("test_hp"), 50, "Catchup params should be correct")

# --- Sync state (used by NetworkLevelRoot to hold the loading screen) ---

func test_spawner_joins_group():
	assert_true(server_spawner.is_in_group(HandshakeSpawner.GROUP), "Server spawner should be in the group")
	assert_true(client_spawner.is_in_group(HandshakeSpawner.GROUP), "Client spawner should be in the group")

func test_server_spawner_is_synced_immediately():
	assert_true(server_spawner.is_synced(), "Server owns the world state, so it is always synced")

func test_client_spawner_syncs_after_replay_ack():
	watch_signals(client_spawner)
	assert_false(client_spawner.is_synced(), "Client should not be synced before the replay")

	await wait_for_signal(client_spawner.synced, 2.0)

	assert_true(client_spawner.is_synced(), "Client should be synced after the replay ack")
	assert_signal_emit_count(client_spawner, "synced", 1)

func test_replayed_entities_exist_when_synced_fires():
	server_spawner.spawn("mock_unit", {"hp": 7})
	await wait_process_frames(1)
	# Drop whatever the live broadcast delivered, so only the replay can restore it.
	for child in client_container.get_children():
		child.free()
	client_spawner._spawned.clear()

	var counts: Array[int] = []
	client_spawner.synced.connect(func(): counts.append(client_container.get_child_count()))
	await wait_for_signal(client_spawner.synced, 2.0)

	assert_eq(counts, [1], "Replayed entities should be in the tree before synced fires")

# --- Freed nodes ---
# A tracked node can be freed without going through the spawner. Reading it must stay safe:
# storing a freed object in an object-typed variable is a runtime error in Godot.

func _track_freed_node(spawner: HandshakeSpawner) -> String:
	var request: SpawnRequest = SpawnRequest.new("mock_unit", {"hp": 1})
	var node: Node = Node.new()
	request.node = node
	node.free()
	spawner._spawned[request.spawn_id] = request
	return request.spawn_id

func test_replay_survives_a_freed_node():
	var s_id: String = _track_freed_node(server_spawner)

	await wait_for_signal(client_spawner.synced, 2.0)

	assert_true(client_spawner.is_synced(), "The replay should reach its ack")
	assert_true(client_spawner._spawned.has(s_id), "The entity should be replayed with its last params")

func test_despawn_survives_a_freed_node():
	var s_id: String = _track_freed_node(server_spawner)
	watch_signals(server_spawner)

	server_spawner.despawn_id(s_id)

	assert_false(server_spawner._spawned.has(s_id), "The entity should be forgotten")
	assert_signal_emitted_with_parameters(server_spawner, "despawned", [s_id])
