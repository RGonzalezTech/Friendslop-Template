extends Node
class_name ActionRouter

## Routes actions for a local seat, a single device, or all devices.

## The int that represents mouse and keyboard (all others are gamepads)
const MKB: int = -1

## The int that represents an "all" type of input
const ALL: int = -2

## A seat follows its live bindings, even when empty. NO_SLOT uses device_id instead.
@export var seat_id: int = LocalCoopManager.NO_SLOT:
    set(value):
        seat_id = value
        if is_node_ready():
            setup_device_specific_actions()

## Device filter for routers without a seat (e.g. the mapping modal).
@export var device_id: int = ALL

## The list of action names to clone for this specific device
@export var actions_to_monitor: Array[String] = []

var _devices: Array[int] = [ALL]
var _device_specific_action_names: Array[String] = []

## When an action is pressed _FOR THIS DEVICE_, emit the signal
signal action_detected(action_name: String, event: InputEvent)

## Checks if an input is a "Mouse+Keyboard" type
static func is_mkb(event: InputEvent) -> bool:
    var is_key := event is InputEventKey
    var is_mouse_btn := event is InputEventMouseButton
    var is_mouse_move := event is InputEventMouseMotion

    return is_key or is_mouse_btn or is_mouse_move

## Checks if an input is a "Joypad" type
static func is_joypad(event: InputEvent) -> bool:
    var is_joypad_btn := event is InputEventJoypadButton
    var is_joypad_move := event is InputEventJoypadMotion

    return is_joypad_btn or is_joypad_move

## Appends _device_ID to an action name
static func device_action_name(action: String, device: int) -> String:
    return "%s_device_%d" % [action, device]

## Reverse of device_action_name
static func base_action_from_device_action(device_action: String) -> String:
    var parts = device_action.rsplit("_device_", false, 1)
    if parts.size() == 2 and parts[1].is_valid_int():
        return parts[0]
    return device_action

## Keep physical actions stable so a held input moves with its device.
func setup_device_specific_actions() -> void:
    if seat_id == LocalCoopManager.NO_SLOT:
        _devices.assign([device_id])
    else:
        _devices = LocalCoopManager.get_devices_for_player(seat_id)
        if not LocalCoopManager.device_bound.is_connected(_on_binding_changed):
            LocalCoopManager.device_bound.connect(_on_binding_changed)
            LocalCoopManager.device_unbound.connect(_on_binding_changed)

    _device_specific_action_names.clear()
    for device in _devices:
        for base_action_name in actions_to_monitor:
            _clone_and_configure_device_action(base_action_name, device)

# A rebind only emits device_bound with the new slot. Refresh the old seat too.
func _on_binding_changed(device: int, slot: int) -> void:
    if seat_id != LocalCoopManager.NO_SLOT and (slot == seat_id or device in _devices):
        setup_device_specific_actions()

func _accepts_device(device: int) -> bool:
    return ALL in _devices or device in _devices

func _unhandled_input(event: InputEvent) -> void:
    _route(event)

## Emits `action_detected` and marks `event` handled if it matches a monitored action.
## Subclasses call this from a different input stage (see `PriorityActionRouter`).
func _route(event: InputEvent) -> void:
    for action_name in _device_specific_action_names:
        if not _matches(event, action_name):
            continue

        var base_action_name = base_action_from_device_action(action_name)
        action_detected.emit(base_action_name, event)
        if is_inside_tree():
            get_viewport().set_input_as_handled()
        return

## True if `event` triggers `action_name` for this router.
## ALL ignores the device stored on the action's events (stock `ui_*` joypad events are
## stored with device 0), so every gamepad is heard. Other modes keep the device filter.
func _matches(event: InputEvent, action_name: String) -> bool:
    if ALL not in _devices:
        return event.is_action(action_name, true)
    for action_event: InputEvent in InputMap.action_get_events(action_name):
        if action_event.is_match(event, true):
            return true
    return false

## Several devices holding the same action count once, at the strongest value.
func get_strength(action: String) -> float:
    var strength := 0.0
    for device in _devices:
        var target := action if device == ALL else device_action_name(action, device)
        strength = maxf(strength, Input.get_action_strength(target))
    return strength

## Opposite inputs cancel, including when they come from different devices.
func get_axis(left_action: String, right_action: String) -> float:
    return get_strength(right_action) - get_strength(left_action)

func _ready() -> void:
    setup_device_specific_actions()

func _setup_mkb_actions(new_action_name: String, events_from_base_action: Array) -> void:
    for ev in events_from_base_action:
        if not is_mkb(ev):
            continue
        InputMap.action_add_event(new_action_name, ev)

func _setup_gamepad_actions(new_action_name: String, events_from_base_action: Array, device: int) -> void:
    for ev in events_from_base_action:
        if not is_joypad(ev):
            continue
        var new_ev = ev.duplicate()
        new_ev.device = device
        InputMap.action_add_event(new_action_name, new_ev)

func _clone_and_configure_device_action(base_action_name: String, device: int) -> void:
    # Safety Check: Ensure the base action actually exists before trying to clone it
    if not InputMap.has_action(base_action_name):
        push_warning("ActionRouter: Action '%s' not found in InputMap." % base_action_name)
        return

    if device == ALL:
        _device_specific_action_names.append(base_action_name)
        return

    var new_action_name := device_action_name(base_action_name, device)
    _device_specific_action_names.append(new_action_name)
    if InputMap.has_action(new_action_name):
        # Clones are shared. Erasing events would release a held input for every router.
        if Input.is_action_pressed(new_action_name):
            return
        InputMap.action_erase_events(new_action_name)
    else:
        InputMap.add_action(new_action_name, InputMap.action_get_deadzone(base_action_name))

    var events_from_base_action = InputMap.action_get_events(base_action_name)
    if device == MKB:
        _setup_mkb_actions(new_action_name, events_from_base_action)
    else:
        _setup_gamepad_actions(new_action_name, events_from_base_action, device)
