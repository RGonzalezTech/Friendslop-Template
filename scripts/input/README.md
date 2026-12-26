# Input System 🎮

Handling input directly inside your Player script often leads to spaghetti code. This template uses an **Action Router** pattern to keep things clean and multiplayer-ready.

## The Concept

Instead of checking `Input.is_action_pressed("jump")` inside your Player implementation, we separate the "Input" from the "Action".

- **The Router (`ActionRouter`)**: Detects raw inputs (Keyboard, Gamepad, etc.) and maps them to device-agnostic actions.
- **Device Isolation**: The router can automatically clone and prefix actions (e.g., `move_left_device_0`) to allow multiple controllers to work without conflict.
- **The Actor**: Your Player script queries the Router or connects to its signals to react to gameplay intents.

### Routing by local seat

`Player2D` sets its local router's `seat_id` to the `local_player_id` from the spawn parameters. A missing ID means seat 0. Remote players do not process local input.

- `ActionRouter` reads `LocalCoopManager.get_devices_for_player(seat_id)` on setup and again when a device joins or leaves the seat. Moving a held control in the mapping window transfers its strength immediately. An empty seat emits no actions and polls zero.
- For each action, the strongest assigned device wins. Opposite directions cancel across devices. Keyboard and mouse stay with seat 0.
- Leave `seat_id` at `LocalCoopManager.NO_SLOT` to use `device_id` directly. The mapping window uses this mode with `ActionRouter.ALL` so every pad can change seats.

### Signal Flow (single device)

```mermaid
sequenceDiagram
    participant Godot as Godot Engine
    participant Router as ActionRouter
    participant Player as Player / Actor

    Note over Godot, Router: Input occurs (e.g. Keyboard, Gamepad)

    Godot->>Router: _unhandled_input(event)
    
    Note right of Router: Filters for monitored actions<br/>and matching device_id
    
    alt Action matches device
        Router->>Godot: set_input_as_handled()
        Router-->>Player: signal action_detected(base_name, event)
        Player->>Player: perform_game_logic(base_name)
    end
    
    Note over Player, Router: Polling Example (GameActionRouter2D)
    Player->>Router: get_look_direction()
    Router-->>Player: Vector2(x, y)
```

## Why do this?

- **Multiplayer Ready**: Each local player follows their assigned devices without restarting.
- **`ActionRouter.ALL` hears every device.** It matches against the base action's events and ignores the device stored on them, so stock `ui_*` actions (whose joypad events are stored as device 0) fire for every gamepad.
- **`PriorityActionRouter` beats GUI focus.** A plain `ActionRouter` listens in `_unhandled_input`, so a focused `Control` eats `ui_left`/`ui_right` for focus navigation first. `PriorityActionRouter` routes in `_input` instead; use it in menus where monitored actions must win over focus (e.g. `DeviceMappingModal`).
- **Input Neutrality**: Swap between Human, AI, or any other inputs by swapping the `ActionRouter` node.
- **Testing**: Mock inputs easily by calling `action_detected.emit()` from your test scripts.
- **Hybrid Look Logic**: Each `GameActionRouter2D` tracks its own mouse or action aim. Only a router that accepts mouse input reads the viewport cursor.

## Files

- `action_router.gd`: The base class. Handles the heavy lifting of `InputMap` cloning and device filtering.
- `game_action_router_2d.gd`: Adds high-level features like normalized look-direction sensing (Mouse absolute vs. Stick relative).
- `local_coop_manager.gd`: Autoload that owns the device→seat mapping. Emits signals for UI binding. No network effects.
- `input_provider.gd`: Thin wrapper around `Input.get_connected_joypads()` — enables DI mocking in tests via GUT `double()`.

## Local Co-op Device Mapping (`LocalCoopManager`)

`LocalCoopManager` owns the real-time mapping from physical input devices to local player slots (seats). It tracks which gamepad belongs to which seat and emits signals so the UI can react. It does NOT trigger network effects — the lobby handshake for spawning or removing `LobbyPlayer` nodes is consumed via these signals in a separate layer.

### API

**Constants**

- `MKB: int = -1` — The device ID representing mouse and keyboard.
- `PRIMARY_SLOT: int = 0` — The slot that MKB permanently occupies.
- `NO_SLOT: int = -1` — Sentinel meaning "this device is not bound to any slot."

**Mapping**

- `bind_device(device_id, slot)` — Assign a gamepad to a slot. Auto-unbinds from any previous slot. No-op for MKB.
- `unbind_device(device_id)` — Release a gamepad. No-op for MKB or unknown devices.
- `get_bindings() → Dictionary` — Copy of the device_id → slot mapping. Mutating it doesn't affect the manager.
- `restore_bindings(snapshot)` — Re-binds a `get_bindings()` snapshot (used to cancel the device-mapping modal). Disconnected gamepads in the snapshot are skipped; devices not in the snapshot go to slot 0.

**Queries**

- `get_player_for_device(device_id) → int` — Which slot this device maps to (0 if unbound).
- `get_devices_for_player(slot) → Array[int]` — All device IDs bound to this slot.
- `get_active_players() → int` — Count of distinct slots that have ≥1 device.
- `get_is_coop() → bool` — True when more than one slot is active.
- `get_active_slots() → Array[int]` — List of active slot indices (sparse — e.g. [0, 3]).
- `has_available_gamepad() → bool` — True when slot 0 has MKB + ≥1 gamepad.

**Signals**

- `device_bound(device_id, slot)` — A device was bound to a slot.
- `device_unbound(device_id, slot)` — A device was unbound (explicit call or disconnect).
- `slot_activated(slot)` — A slot went from empty to having ≥1 device.
- `slot_deactivated(slot)` — A slot went empty. Never fires for slot 0.

### Constraints & Invariants

- **MKB is permanently slot 0.** `bind_device(MKB, ...)` and `unbind_device(MKB)` are no-ops. Slot 0 is always active — it never emits `slot_deactivated`.
- **Auto-unbind on rebind.** If gamepad 0 is on slot 2 and you `bind_device(0, 3)`, it unbinds from slot 2 first. A single device can never appear in two slots.
- **Gamepad detection.** Gamepads already connected at startup are enumerated in `_ready()` and auto-bound to slot 0. Subsequent hotplugs are handled via `Input.joy_connection_changed` (connect → bind to slot 0, disconnect → unbind). Both paths emit `device_bound` / `device_unbound`.
- **Sparse slots are valid.** Active slots can be [0, 3] — no requirement for consecutive numbering.
- **Unbound devices default to slot 0.** `get_player_for_device(unknown)` returns 0, so single-player code works without explicit binding.

### Flow

```mermaid
sequenceDiagram
    participant HW as Hardware
    participant LCM as LocalCoopManager
    participant UI as UI / Game

    Note over HW, LCM: Gamepad hotplug (auto)
    HW->>LCM: joy_connection_changed(device, true)
    LCM->>LCM: bind_device(device, 0)
    LCM-->>UI: device_bound(device, 0)

    Note over UI, LCM: User maps a seat
    UI->>LCM: bind_device(gamepad, 2)
    LCM->>LCM: unbind from slot 0, bind to slot 2
    LCM-->>UI: device_bound(gamepad, 2)
    LCM-->>UI: slot_activated(2)

    Note over UI, LCM: User removes a seat
    UI->>LCM: unbind_device(gamepad)
    LCM-->>UI: device_unbound(gamepad, 2)
    LCM-->>UI: slot_deactivated(2)

    Note over HW, LCM: Gamepad disconnect
    HW->>LCM: joy_connection_changed(device, false)
    LCM->>LCM: unbind_device(device)
    LCM-->>UI: device_unbound(device, 2)
    LCM-->>UI: slot_deactivated(2)
```