extends ActionRouter
class_name PriorityActionRouter

## `ActionRouter` that routes in `_input`, before GUI focus navigation.
##
## A plain `ActionRouter` listens in `_unhandled_input`, so when a `Control` has focus,
## Godot's focus navigation consumes `ui_left`/`ui_right`/`ui_up`/`ui_down` first and the
## router never sees the press. Use this one when monitored actions must win over focus
## navigation (e.g. the device-mapping modal, where left/right move pads while Confirm
## keeps focus for A / Enter).
##
## Invariant: a matched event is marked handled, so focused controls never see it.
## Unmonitored actions (like `ui_accept`) still reach the GUI.

func _input(event: InputEvent) -> void:
    _route(event)

func _unhandled_input(_event: InputEvent) -> void:
    pass
