class_name LobbyRoot
extends Control

## UI Controller for the multiplayer lobby.
## Responsible for managing the negotiation phase (Ready status and Map Selection).
## This UI owns the "readiness" state as it is specific to the lobby menu context.

#region Properties & Exports

#endregion

#region Node References

@onready var start_button = %StartBtn
@onready var lobby_state_label = %LobbyStateLabel
@onready var add_local_player_btn: Button = %AddLocalPlayerBtn
#endregion

#region Lifecycle

func _enter_tree() -> void:
	LobbyManager.current_lobby.state_changed.connect(_update_lobby_state_ui)

func _ready() -> void:
	# Ensure the lobby state is set correctly by the host
	if multiplayer.is_server():
		LobbyManager.current_lobby.state = Lobby.State.LOBBY
	
	_update_buttons_ui()
	_update_lobby_state_ui()
	add_local_player_btn.pressed.connect(_on_add_local_player_pressed)

#endregion

#region UI Interaction

func _on_start_btn_pressed() -> void:
	if not multiplayer.is_server(): return
	
	# Transition to loading state
	LobbyManager.current_lobby.state = Lobby.State.SERVER_LOADING
	LobbyManager.current_lobby.active_scene_path = "res://scenes/level/2d/Demo2DMap.tscn"

func _on_add_local_player_pressed() -> void:
	var orchestrator := DeviceMappingOrchestrator.new()
	orchestrator.take_snapshot()
	
	var modal := preload("res://scenes/ui/device_mapping/DeviceMappingModal.tscn").instantiate()
	orchestrator.modal = modal
	modal.mapping_confirmed.connect(orchestrator.commit_mapping)
	modal.mapping_cancelled.connect(orchestrator.revert_to_snapshot)
	
	add_child(modal)
	modal.show_modal()

#endregion

#region UI Drawing

func _update_buttons_ui() -> void:
	if not is_inside_tree(): return
	var is_host = multiplayer.is_server()
	start_button.visible = is_host
	add_local_player_btn.visible = LocalCoopManager.has_available_gamepad() and LobbyManager.has_room()

func _update_lobby_state_ui() -> void:
	if not is_inside_tree() or not lobby_state_label: return
	var state = LobbyManager.current_lobby.state
	var state_name = Lobby.State.keys()[state]
	lobby_state_label.text = "State: %s" % state_name.capitalize()

#endregion