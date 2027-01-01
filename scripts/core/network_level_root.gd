class_name NetworkLevelRoot
extends Node

## Abstract node responsible for announcing ready players when loading
## into new scenes.

## Server-Side: Emitted when a player becomes ready to start gameplay.
signal player_ready_for_gameplay(peer_id: int, local_player_id: int)

## Emitted when every spawner this level waits on is synced, or the wait timed out.
signal _spawners_settled

## Reference to the ready status for convenience.
const SYNCED = LobbyPlayer.Status.SYNCED

## Client-Side: Longest time, in seconds, to hold the loading screen while
## waiting for this level's `HandshakeSpawner`s to finish their replay.
## After this the scene is marked loaded anyway, so a stuck spawner can't
## trap the player on the loading screen.
@export var spawner_sync_timeout: float = 5.0

## The scene manager to report to. Overridable for testing.
var scene_manager: SceneManagerCode = SceneManager

## Spawners still replaying. Emptied as each one reports `synced`.
var _pending_spawners: Array[HandshakeSpawner] = []
var _spawner_sync_timer: Timer


func _enter_tree() -> void:
	LobbyManager.player_status_update.connect(_on_player_status_update)


func _ready() -> void:
	_mark_ready_when_spawners_synced()
	_server_announce_ready_players()


## Marks the scene as loaded once every `HandshakeSpawner` under this level
## is synced, so replayed entities (other players) are in the world before
## the loading screen fades. Marks right away when there is nothing to wait
## for: on the server, or in a level without spawners.
func _mark_ready_when_spawners_synced() -> void:
	_pending_spawners = _get_unsynced_spawners()
	if not _pending_spawners.is_empty():
		_start_waiting_for_spawners()
		await _spawners_settled
	_mark_ready()


## Helper function to mark the scene as loaded.
func _mark_ready() -> void:
	scene_manager.mark_scene_as_loaded(self)


## Returns the spawners under this level that have not finished their replay.
func _get_unsynced_spawners() -> Array[HandshakeSpawner]:
	var unsynced: Array[HandshakeSpawner] = []
	for node in get_tree().get_nodes_in_group(HandshakeSpawner.GROUP):
		var spawner := node as HandshakeSpawner
		if spawner and is_ancestor_of(spawner) and not spawner.is_synced():
			unsynced.append(spawner)
	return unsynced


func _start_waiting_for_spawners() -> void:
	for spawner in _pending_spawners:
		spawner.synced.connect(_on_spawner_synced.bind(spawner), CONNECT_ONE_SHOT)

	# A child Timer (not a SceneTreeTimer) dies with the level, so a level
	# freed mid-wait never marks itself loaded.
	_spawner_sync_timer = Timer.new()
	_spawner_sync_timer.one_shot = true
	_spawner_sync_timer.wait_time = spawner_sync_timeout
	_spawner_sync_timer.timeout.connect(_on_spawner_sync_timeout)
	add_child(_spawner_sync_timer)
	_spawner_sync_timer.start()


func _on_spawner_synced(spawner: HandshakeSpawner) -> void:
	_pending_spawners.erase(spawner)
	if _pending_spawners.is_empty():
		_settle_spawner_wait()


func _on_spawner_sync_timeout() -> void:
	var names: Array[String] = []
	for spawner in _pending_spawners:
		if is_instance_valid(spawner):
			names.append(str(get_path_to(spawner)))
	push_warning(
		(
			"NetworkLevelRoot: spawners did not sync within %.1fs, marking loaded anyway: %s"
			% [spawner_sync_timeout, ", ".join(names)]
		)
	)
	_pending_spawners.clear()
	_settle_spawner_wait()


func _settle_spawner_wait() -> void:
	if not _spawner_sync_timer:
		# Already settled.
		return
	_spawner_sync_timer.queue_free()
	_spawner_sync_timer = null
	_spawners_settled.emit()


## Server-Side: Announce all ready players.
func _server_announce_ready_players() -> void:
	if not multiplayer.is_server():
		return

	# Allow 1 frame for all players to be ready.
	await get_tree().process_frame

	for player in LobbyManager.get_all_players():
		if player.status != SYNCED:
			continue
		player_ready_for_gameplay.emit(player.peer_id, player.local_player_id)


## Server-Side: Handle player status updates.
func _on_player_status_update(
	peer_id: int, local_player_id: int, status: LobbyPlayer.Status
) -> void:
	if not multiplayer.is_server():
		return

	if status != SYNCED:
		return

	player_ready_for_gameplay.emit(peer_id, local_player_id)
