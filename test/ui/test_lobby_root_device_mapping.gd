extends GutTest

## Smoke test: LobbyRoot AddLocalPlayerBtn integration
## Verifies the button exists in the scene with correct type and text.

func test_add_local_player_btn_exists() -> void:
	var scene: PackedScene = load("res://scenes/menu/lobby/Lobby.tscn")
	var instance: Node = scene.instantiate()
	add_child_autofree(instance)
	
	var lobby: Node = instance.get_node("Lobby")
	assert_not_null(lobby, "Lobby node should exist")
	
	var btn: Node = lobby.get_node_or_null("MarginContainer/VBoxContainer/HBoxContainer/AddLocalPlayerBtn")
	assert_not_null(btn, "AddLocalPlayerBtn should exist in HBoxContainer")
	assert_true(btn is Button, "AddLocalPlayerBtn should be a Button")
	assert_eq(btn.text, "Add Local Player", "Button text should be 'Add Local Player'")
