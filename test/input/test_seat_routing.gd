extends GutTest


class TestLocalPlayers:
	extends GutTest

	var primary: GameActionRouter2D
	var guest: GameActionRouter2D
	var _bindings: Dictionary
	var _player: SpawnablePlayer2D
	var _actions: Array[StringName]

	func before_each() -> void:
		_actions = InputMap.get_actions()
		_bindings = LocalCoopManager.get_bindings()
		LocalCoopManager.bind_device(0, 0)
		LocalCoopManager.bind_device(1, 3)
		_player = SpawnablePlayer2D.new()
		_player.player_scene = preload("res://scenes/level/2d/Player2D.tscn")
		primary = _spawn(0).action_router
		guest = _spawn(3).action_router

	func after_each() -> void:
		for pad in [0, 1]:
			if _bindings.has(pad):
				LocalCoopManager.bind_device(pad, _bindings[pad])
			else:
				LocalCoopManager.unbind_device(pad)
		for action in InputMap.get_actions():
			if action not in _actions:
				InputMap.erase_action(action)

	func _spawn(seat: int) -> Player2D:
		var player := _player.spawn({
			"peer_id": multiplayer.get_unique_id(),
			"local_player_id": seat,
			"position": Vector2(200 * seat, 0),
		})
		add_child_autofree(player)
		return player

	func _send(event: InputEvent) -> void:
		Input.parse_input_event(event)
		Input.flush_buffered_events()

	func _stick(pad: int, axis: JoyAxis, value: float) -> void:
		var motion := InputEventJoypadMotion.new()
		motion.device = pad
		motion.axis = axis
		motion.axis_value = value
		_send(motion)

	func test_spawn_replay_keeps_the_local_seat() -> void:
		var player := guest.get_parent() as Player2D
		var replay := _player.spawn(player.get_spawn_params())
		add_child_autofree(replay)
		assert_eq(replay.action_router.seat_id, 3)

	func test_held_stick_follows_reassignment_and_stops_on_unbind() -> void:
		_stick(1, JOY_AXIS_LEFT_X, 1.0)
		assert_eq(primary.get_axis("move_left", "move_right"), 0.0)
		assert_eq(guest.get_axis("move_left", "move_right"), 1.0)

		LocalCoopManager.bind_device(1, 0)
		assert_eq(primary.get_strength("move_right"), 1.0)
		assert_eq(guest.get_strength("move_right"), 0.0)

		LocalCoopManager.unbind_device(1)
		assert_eq(primary.get_strength("move_right"), 0.0)
		assert_eq(guest.get_strength("move_right"), 0.0)
		_stick(1, JOY_AXIS_LEFT_X, 0.0)

	func test_keyboard_stays_with_primary_even_when_pad_zero_moves() -> void:
		LocalCoopManager.bind_device(0, 3)
		var key := InputEventKey.new()
		key.physical_keycode = KEY_W
		key.pressed = true
		_send(key)
		assert_eq(primary.get_strength("move_up"), 1.0)
		assert_eq(guest.get_strength("move_up"), 0.0)
		key = key.duplicate()
		key.pressed = false
		_send(key)

	func test_mouse_and_stick_aim_are_independent() -> void:
		assert_eq(guest.get_look_direction(), Vector2.ZERO)
		_stick(1, JOY_AXIS_RIGHT_X, 1.0)
		assert_eq(primary.current_look_source, GameActionRouter2D.LookSource.MOUSE)
		assert_eq(guest.get_look_direction(), Vector2.RIGHT)
		_stick(0, JOY_AXIS_RIGHT_X, -1.0)
		assert_eq(primary.get_look_direction(), Vector2.LEFT)
		assert_eq(guest.get_look_direction(), Vector2.RIGHT)
		_send(InputEventMouseMotion.new())
		assert_eq(primary.current_look_source, GameActionRouter2D.LookSource.MOUSE)
		assert_eq(guest.current_look_source, GameActionRouter2D.LookSource.ACTION)
		_stick(0, JOY_AXIS_RIGHT_X, 0.0)
		_stick(1, JOY_AXIS_RIGHT_X, 0.0)

	func test_two_pads_share_a_seat_and_opposite_directions_cancel() -> void:
		LocalCoopManager.bind_device(0, 3)
		_stick(0, JOY_AXIS_LEFT_X, -1.0)
		_stick(1, JOY_AXIS_LEFT_X, 1.0)
		assert_eq(guest.get_strength("move_left"), 1.0)
		assert_eq(guest.get_strength("move_right"), 1.0)
		assert_eq(guest.get_axis("move_left", "move_right"), 0.0)
		_stick(1, JOY_AXIS_LEFT_X, 0.0)
		assert_eq(guest.get_axis("move_left", "move_right"), -1.0)
		assert_eq(primary.get_strength("move_left"), 0.0)
		_stick(0, JOY_AXIS_LEFT_X, 0.0)

	func test_button_press_and_release_reach_the_owner_at_event_time() -> void:
		var button := InputEventJoypadButton.new()
		button.button_index = JOY_BUTTON_X
		InputMap.add_action("seat_test")
		InputMap.action_add_event("seat_test", button)
		for router: ActionRouter in [primary, guest]:
			router.actions_to_monitor.append("seat_test")
			router.setup_device_specific_actions()
			watch_signals(router)

		var press := button.duplicate() as InputEventJoypadButton
		press.device = 1
		press.pressed = true
		_send(press)
		assert_signal_emitted_with_parameters(guest.action_detected, ["seat_test", press])
		assert_signal_not_emitted(primary.action_detected)
		LocalCoopManager.bind_device(1, 0)
		assert_eq(primary.get_strength("seat_test"), 1.0)
		assert_eq(guest.get_strength("seat_test"), 0.0)
		var release := press.duplicate() as InputEventJoypadButton
		release.pressed = false
		_send(release)
		assert_signal_emitted_with_parameters(primary.action_detected, ["seat_test", release])
		assert_signal_emit_count(guest.action_detected, 1)
		assert_eq(primary.get_strength("seat_test"), 0.0)

	func test_held_aim_transfers_to_a_mouse_user() -> void:
		_stick(1, JOY_AXIS_RIGHT_X, 1.0)
		LocalCoopManager.bind_device(1, 0)
		assert_eq(guest.get_look_direction(), Vector2.ZERO)
		assert_eq(primary.get_look_direction(), Vector2.RIGHT)
		_send(InputEventMouseMotion.new())
		assert_eq(primary.current_look_source, GameActionRouter2D.LookSource.MOUSE)
		_stick(1, JOY_AXIS_RIGHT_X, 0.0)

	func test_only_an_unseated_router_falls_back_to_device_id() -> void:
		guest.device_id = 0
		LocalCoopManager.unbind_device(1)
		_stick(0, JOY_AXIS_LEFT_X, 1.0)
		assert_eq(guest.get_strength("move_right"), 0.0)
		guest.seat_id = LocalCoopManager.NO_SLOT
		assert_eq(guest.get_strength("move_right"), 1.0)
		assert_eq(primary.get_strength("move_right"), 1.0)
		_stick(0, JOY_AXIS_LEFT_X, 0.0)
