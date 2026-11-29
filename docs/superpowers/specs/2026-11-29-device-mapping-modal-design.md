# Device Mapping Modal — Design Doc

**Status:** Draft — awaiting approval
**Issue:** #40

## Intent

A lobby UI modal that lets the host visually assign gamepad devices to local player seats before gameplay starts. Devices animate between seat columns in real time. On confirm, an orchestrator computes seat deltas and requests LobbyPlayers via LobbyManager. On cancel, LocalCoopManager state is reverted to a snapshot.

## Goals

- Render up to `max_seats` seat columns (inactive ones greyed out)
- Each connected gamepad device appears as an animating row that lerps to its assigned seat
- While modal is open, gamepad left/right presses move that gamepad between seat columns via `LocalCoopManager.bind_device()`
- MKB is permanently seat 0, shown but non-navigable
- Host submits → fire-and-forget `mapping_confirmed` signal
- Host cancels → `mapping_cancelled` signal, LocalCoOpManager state reverted to snapshot
- Orchestrator handles LobbyManager deltas and partial-failure rejection

## Non-Goals

- Split-screen rendering or input routing (issue #41)
- Per-seat readiness (stays peer-level)
- Remote client's view of device mapping (host-only modal)

## Anti-Goals

- Don't couple the modal to networking — it only talks to LocalCoopManager and emits signals
- Don't duplicate state — LocalCoopManager is the source of truth
- Don't allow MKB to move from seat 0

## Constraints

- `class_name` scripts must pass `godot --headless --import` before GUT recognizes them
- GDScript tab-indented, `patch` tool mangles tabs — use `execute_code` with Python for GDScript edits
- UI scenes get load+instantiate smoke tests under `test/ui/`; logic gets unit tests under `test/input/` or `test/ui/`
- `InputEventJoypadButton.device` and `InputEventJoypadMotion.device` carry the gamepad index

## Approaches

**Approach A: Columns own rows (reparenting).** Each `PlayerColumn` directly parents its `DeviceRow` children. When a device changes seat, the row is reparented from old column to new column. Simple tree structure, but reparenting resets position — animation requires a two-step tween (capture old global pos → reparent → tween to new local pos).

**Approach B (chosen): Rows as overlay children of modal, columns as position calculators.** Each `DeviceRow` is a child of the modal's overlay layer, positioned absolutely. `PlayerColumn` provides `get_target_position_for_device(device_id) -> Vector2` in global coords. `DeviceRow` lerps its `global_position` toward the target. No reparenting, smooth animation, columns don't "own" rows — they compute where rows should be.

Reason: avoids reparent-reset complexity, enables continuous lerp, keeps column and row independent (columns don't need row references, rows find their own target).

## Architecture

### Component Tree

```
DeviceMappingModal (PopupPanel)
├── Title ("Assign Controllers")
├── HBoxContainer / GridContainer of PlayerColumns
│   ├── PlayerColumn (seat 0) — "Player 1", always active (MKB)
│   ├── PlayerColumn (seat 1) — "Player 2", may be inactive
│   ├── PlayerColumn (seat 2) — "Player 3", may be inactive
│   └── PlayerColumn (seat 3) — "Player 4", may be inactive
├── Overlay layer (Control, mouse_filter = IGNORE)
│   ├── DeviceRow (MKB, device_id=-1)
│   ├── DeviceRow (gamepad 0, device_id=0)
│   └── DeviceRow (gamepad 1, device_id=1)
├── Submit button (host only)
└── Cancel button
```

### Files

| File | Type | Responsibility |
|------|------|----------------|
| `scenes/ui/device_mapping/device_mapping_modal.gd` | New script | Modal container, input routing, signal emission |
| `scenes/ui/device_mapping/DeviceMappingModal.tscn` | New scene | PopupPanel with column container, overlay, buttons |
| `scenes/ui/device_mapping/player_column.gd` | New script | Per-seat column: label, active/inactive visual, position lookup |
| `scenes/ui/device_mapping/device_row.gd` | New script | Per-device: icon/label, continuous lerp to target position |
| `scenes/ui/device_mapping/device_mapping_orchestrator.gd` | New script | Snapshot/revert, delta computation, LobbyManager bridge |
| `scripts/multiplayer/lobby/lobby_manager.gd` | Modify | Add `add_local_player` / `remove_local_player` public wrappers |
| `scenes/menu/lobby/Lobby.tscn` | Modify | Add "Add Local Player" button wired to modal+orchestrator |
| `scenes/menu/lobby/lobby_root.gd` | Modify | Button handler, modal+orchestrator lifecycle |

### Data Flow

```mermaid
sequenceDiagram
    participant H as Host
    participant LR as LobbyRoot
    participant O as Orchestrator
    participant M as DeviceMappingModal
    participant PC as PlayerColumn[]
    participant DR as DeviceRow[]
    participant LCM as LocalCoopManager
    participant LM as LobbyManager

    H->>LR: "Add Local Player" pressed
    LR->>O: new(), take_snapshot()
    LR->>M: instantiate(max_seats=4), show
    M->>LCM: get_active_slots(), get_devices_for_player()
    M->>PC: create columns 0..max_seats-1
    M->>DR: create rows per connected gamepad + MKB

    Note over M, LCM: Modal is open — gamepad navigation loop

    H->>M: gamepad 0 presses LEFT
    M->>LCM: bind_device(0, current_slot - 1)
    LCM-->>PC: slot_activated / device_bound signals
    LCM-->>DR: device_bound signal
    DR->>PC: get_target_position_for_device(0)
    DR->>DR: lerp global_position to target

    H->>M: presses Submit
    M->>M: emit mapping_confirmed
    M->>M: close

    LR->>O: on mapping_confirmed
    O->>LCM: read current device→slot state
    O->>LM: add_local_player(new_seats), remove_local_player(empty_seats)

    Note over H, LR: Cancel path

    H->>M: presses Cancel
    M->>M: emit mapping_cancelled
    LR->>O: on mapping_cancelled
    O->>LCM: restore snapshot (bind_device each device back)
    M->>M: close
```

## Component Specs

### DeviceMappingModal

**Properties:**
- `max_seats: int = 4` (export)
- `_columns: Array[PlayerColumn]`
- `_device_rows: Dictionary[int, DeviceRow]`  (device_id → row)
- `_action_router: ActionRouter`

**Public API:**
- `popup(max_seats_override: int = -1) -> void` — opens the modal, renders columns/rows from LocalCoopManager state
- `close() -> void` — hides and cleans up
- `show_toast(message: String) -> void` — displays a temporary toast message that auto-dismisses after 2 seconds (used by orchestrator for rejection feedback)

**Signals:**
- `mapping_confirmed()`
- `mapping_cancelled()`

**Behavior:**
- On `popup()`: query `LocalCoopManager.get_active_slots()`, `Input.get_connected_joypads()`. Create PlayerColumns 0..max_seats-1. Create DeviceRows for MKB + each connected gamepad. Spawn ActionRouter(ALL, ["ui_left", "ui_right"]) connected to `_on_input(action, event)`.
- `_on_input(action, event)`: if event is joypad and device is not MKB, compute `new_slot = wrap(current_slot ± 1, 0, max_seats)`. Call `LocalCoopManager.bind_device(device_id, new_slot)`. Ignore MKB events.
- On `mapping_confirmed`: emit signal, queue_free.
- On `mapping_cancelled`: emit signal, queue_free.
- Columns and rows react to LocalCoopManager signals autonomously — the modal only handles input.

### PlayerColumn

**Properties:**
- `slot_index: int = 0` (set by modal on creation)
- `_active: bool = false`

**Public API:**
- `set_active(active: bool) -> void` — toggles visual (grey when inactive, full color when active)
- `get_target_position_for_device(device_id: int) -> Vector2` — returns the global position where a device row should render, based on this column's position + vertical offset for the device's index in the slot's device list

**Signals:** none (data provider only)

**Behavior:**
- Listens to `LocalCoopManager.slot_activated` and `slot_deactivated` to update `_active`.
- `get_target_position_for_device(device_id)`: finds the device's index in `LocalCoopManager.get_devices_for_player(slot_index)`, computes `global_position + Vector2(0, index * row_height)`.

### DeviceRow

**Properties:**
- `device_id: int` (set by modal on creation)

**Public API:** none (autonomous)

**Signals:** none

**Behavior:**
- In `_ready()`: connects to `LocalCoopManager.device_bound` and `device_unbound` to recalculate target.
- In `_process(delta)`: lerps `global_position` toward `_target_position` at a fixed speed.
- `_recalculate_target()`: finds `slot = LocalCoopManager.get_player_for_device(device_id)`, finds the `PlayerColumn` for that slot (walks `get_parent()` to modal, queries `_columns[slot]`), calls `get_target_position_for_device(device_id)`.
- MKB variant: skips lerp, always pinned to column 0 position.

### DeviceMappingOrchestrator

**Properties:**
- `_snapshot: Dictionary[int, int]` — device_id → slot, captured before modal opens

**Public API:**
- `take_snapshot() -> void` — records `LocalCoopManager._device_to_slot.duplicate()`
- `revert_to_snapshot() -> void` — iterates snapshot, calls `LocalCoopManager.bind_device(dev, slot)` for each
- `commit_mapping() -> void` — reads current state, computes deltas vs existing LobbyPlayers, calls LobbyManager wrappers
- `_on_reject_add_player(local_player_id: int, reason: String) -> void` — reverts that seat's binding, calls `modal.show_toast(reason)`, keeps modal open

**Behavior:**
- `commit_mapping()`: reads current `_device_to_slot`. For each non-zero slot that has devices AND no existing LobbyPlayer for that local_player_id: calls `LobbyManager.add_local_player(local_player_id)`. For each existing guest LobbyPlayer whose slot no longer has devices: calls `LobbyManager.remove_local_player(local_player_id)`.
- Lives for the duration of the modal. `lobby_root` instantiates it and wires signals.

### LobbyManager additions

**New public methods:**
- `add_local_player(local_player_id: int) -> void` — wrapper around `_request_add_player.rpc_id(1, local_player_id)`. On the server (host-self case), passes `multiplayer.get_unique_id()` explicitly via a direct `_add_player` call instead of RPC, to avoid `get_remote_sender_id()` ambiguity.
- `remove_local_player(local_player_id: int) -> void` — wrapper around `_request_remove_player.rpc_id(1, local_player_id)`.

## Architectural Decisions

| # | Decision | Rationale |
|---|----------|-----------|
| 1 | DeviceRow renders on overlay, lerps global_position | Avoids reparent-reset complexity; continuous smooth animation |
| 2 | PlayerColumn and DeviceRow both read LocalCoopManager directly | Neither depends on the other; both react to the same signals autonomously |
| 3 | Fire-and-forget `mapping_confirmed` signal | Modal doesn't need to know about networking; orchestrator queries LocalCoopManager on its own |
| 4 | ActionRouter ALL mode for input | Already exists, tested — single node catches all device actions, event.device disambiguates |
| 5 | Orchestrator as separate Node, not autoload | Scoped to modal lifecycle; lobby_root owns instantiation and wiring |
| 6 | Snapshot stored in orchestrator, not LocalCoopManager | LocalCoopManager stays network-free; revert is a UI concern |
| 7 | `max_seats` on modal, not autoload | Per-use-case configurable; different lobbies could have different max seats |
| 8 | `add_local_player` / `remove_local_player` wrappers on LobbyManager | Hides RPC internals and host-self edge case from UI code |

## Open Questions (Resolved)

- [x] **Edge behavior:** Wrap. Seat 3 → right → seat 0. Seat 0 → left → seat max_seats-1.
- [x] **Reset button:** No. Cancel already restores snapshot.
- [x] **Rejection UX:** Revert the rejected seat's binding, show a toast message that auto-dismisses after 2 seconds.
- [x] **Full seats at edge:** Wrap (same as edge behavior above).
