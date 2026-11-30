extends GutTest


class TestPlayerColumnSmoke:
	extends GutTest

	var _col: PlayerColumn

	func before_each() -> void:
		var scene := load("res://scenes/ui/device_mapping/PlayerColumn.tscn")
		_col = scene.instantiate()
		add_child_autofree(_col)

	func test_is_control_node() -> void:
		assert_true(_col is Control, "PlayerColumn should extend Control")

	func test_set_slot_updates_label() -> void:
		_col.set_slot(2)
		var label: Label = _col.get_node("MarginContainer/VBoxContainer/Label")
		assert_eq(label.text, "Player 3", "set_slot(2) should set label to Player 3")

	func test_set_active_true_updates_status() -> void:
		_col.set_active(true)
		var status: Label = _col.get_node("MarginContainer/VBoxContainer/StatusLabel")
		assert_eq(status.text, "Active", "set_active(true) should set status to Active")

	func test_set_active_false_updates_status() -> void:
		_col.set_active(false)
		var status: Label = _col.get_node("MarginContainer/VBoxContainer/StatusLabel")
		assert_eq(status.text, "Inactive", "set_active(false) should set status to Inactive")

	func test_set_active_true_changes_bg_color() -> void:
		_col.set_active(true)
		var bg: ColorRect = _col.get_node("MarginContainer/VBoxContainer/BG")
		assert_eq(bg.color, Color.WHITE, "set_active(true) should set BG to WHITE")

	func test_set_active_false_changes_bg_color() -> void:
		_col.set_active(false)
		var bg: ColorRect = _col.get_node("MarginContainer/VBoxContainer/BG")
		assert_eq(bg.color, Color(0.3, 0.3, 0.3), "set_active(false) should set BG to grey")
