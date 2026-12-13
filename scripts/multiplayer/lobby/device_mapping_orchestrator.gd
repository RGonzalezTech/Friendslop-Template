class_name DeviceMappingOrchestrator
extends Node
## Bridges local device bindings (`LocalCoopManager`) and lobby seats (`LobbyManager`)
## for the device-mapping modal.
##
## Lifecycle: `take_snapshot()` when the modal opens, then either `revert_to_snapshot()`
## (cancel) or `commit_mapping()` (submit). Seat rejections arrive asynchronously, possibly
## after `commit_mapping()`, so the node stays connected to `LobbyManager.reject_add_player`
## for as long as it is in the tree.

## Emitted after a rejected seat's devices were moved back to the primary slot.
signal seat_rejected(local_player_id: int, reason: String)

var _snapshot: Dictionary = {}
var _committed: bool = false


func _enter_tree() -> void:
	LobbyManager.reject_add_player.connect(_on_reject_add_player)


func _exit_tree() -> void:
	LobbyManager.reject_add_player.disconnect(_on_reject_add_player)


## Wires a `DeviceMappingModal` to this orchestrator: takes the snapshot, commits on
## `mapping_confirmed` and reverts on `mapping_cancelled`. Calling it again for the same
## modal is a no-op. Rejected seats are reported through `seat_rejected`, which outlives
## the modal; the owning lobby UI listens to it to notify the player.
func attach(modal: DeviceMappingModal) -> void:
	if modal.mapping_confirmed.is_connected(commit_mapping):
		return
	take_snapshot()
	modal.mapping_confirmed.connect(commit_mapping)
	modal.mapping_cancelled.connect(revert_to_snapshot)


## Records the current device bindings and starts a new modal session.
func take_snapshot() -> void:
	_snapshot = LocalCoopManager.get_bindings()
	_committed = false


## Restores the bindings captured by `take_snapshot()`.
func revert_to_snapshot() -> void:
	LocalCoopManager.restore_bindings(_snapshot)


## Applies the current bindings to the lobby: removes guest players whose slot is inactive,
## then adds seats for active guest slots that have no player (removing first frees
## capacity for seats that moved). Runs once per session.
func commit_mapping() -> void:
	if _committed:
		return
	_committed = true

	var active_slots: Array = LocalCoopManager.get_active_slots()
	var local_players: Dictionary = LobbyManager.get_local_players()

	for local_player_id: int in local_players.keys():
		if local_player_id == LocalCoopManager.PRIMARY_SLOT:
			continue
		if not local_player_id in active_slots:
			LobbyManager.remove_local_player(local_player_id)

	for slot: int in active_slots:
		if slot == LocalCoopManager.PRIMARY_SLOT:
			continue
		if not local_players.has(slot):
			LobbyManager.add_local_player(slot)


func _on_reject_add_player(local_player_id: int, reason: String) -> void:
	# A live seat owns these devices; don't strip them. "seat already exists" means the
	# server has the seat even if this client hasn't replicated it yet.
	if reason == "seat already exists" or LobbyManager.get_local_players().has(local_player_id):
		return

	var devices: Array[int] = LocalCoopManager.get_devices_for_player(local_player_id)
	for device_id: int in devices:
		LocalCoopManager.bind_device(device_id, LocalCoopManager.PRIMARY_SLOT)

	seat_rejected.emit(local_player_id, reason)
