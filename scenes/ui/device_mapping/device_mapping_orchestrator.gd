class_name DeviceMappingOrchestrator
extends RefCounted

var modal: DeviceMappingModal
var _snapshot: Dictionary = {}
var _committed: bool = false


func _init() -> void:
	if LobbyManager:
		LobbyManager.reject_add_player.connect(_on_reject_add_player)


func cleanup() -> void:
	if LobbyManager.reject_add_player.is_connected(_on_reject_add_player):
		LobbyManager.reject_add_player.disconnect(_on_reject_add_player)


func take_snapshot() -> void:
	_snapshot = LocalCoopManager._device_to_slot.duplicate()


func revert_to_snapshot() -> void:
	cleanup()
	for device_id: int in _snapshot:
		LocalCoopManager.bind_device(device_id, _snapshot[device_id])

	# Unbind any guest-slot devices that are NOT in the snapshot.
	# Devices added after the snapshot was taken must be moved back to slot 0.
	for slot in LocalCoopManager.get_active_slots():
		if slot == LocalCoopManager.PRIMARY_SLOT:
			continue
		var devices: Array[int] = LocalCoopManager.get_devices_for_player(slot)
		for device_id: int in devices:
			if not _snapshot.has(device_id):
				LocalCoopManager.bind_device(device_id, LocalCoopManager.PRIMARY_SLOT)


func commit_mapping() -> void:
	if _committed:
		return
	_committed = true
	cleanup()

	var mp := LobbyManager.multiplayer
	var peer_id: int = 1
	if mp and mp.multiplayer_peer:
		peer_id = mp.get_unique_id()
	var active_slots: Array = LocalCoopManager.get_active_slots()

	# Add new seats: for each non-zero slot with devices, ensure a LobbyPlayer exists
	for slot in active_slots:
		if slot == LocalCoopManager.PRIMARY_SLOT:
			continue
		if not LobbyManager.get_player(peer_id, slot):
			LobbyManager.add_local_player(slot)

	# Remove empty seats: for each guest LobbyPlayer whose slot has no devices
	var existing_players: Dictionary = LobbyManager.get_players(peer_id)
	for local_player_id: int in existing_players:
		if local_player_id == LocalCoopManager.PRIMARY_SLOT:
			continue
		if not local_player_id in active_slots:
			LobbyManager.remove_local_player(local_player_id)


func _on_reject_add_player(local_player_id: int, reason: String) -> void:
	# Revert all devices on this seat back to slot 0
	var devices: Array[int] = LocalCoopManager.get_devices_for_player(local_player_id)
	for device_id: int in devices:
		LocalCoopManager.bind_device(device_id, LocalCoopManager.PRIMARY_SLOT)

	if modal:
		modal.show_toast(reason)
