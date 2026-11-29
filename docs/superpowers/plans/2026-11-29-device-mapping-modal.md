# Device Mapping Modal — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a lobby UI modal for host-side gamepad-to-seat assignment, with animated device movement, snapshot/revert safety, and LobbyManager delta coordination.

**Architecture:** Five components built bottom-up. `PlayerColumn` and `DeviceRow` are autonomous UI leaves that read `LocalCoopManager` state and react visually. `DeviceMappingModal` owns the PopupPanel tree and routes `ActionRouter(ALL)` gamepad input. `DeviceMappingOrchestrator` handles snapshot/revert and LobbyManager delta commits. `LobbyManager` gets `add_local_player`/`remove_local_player` public wrappers.

**Tech Stack:** Godot 4.4, GDScript (tab-indented), GUT 9.4.0, ActionRouter (existing ALL mode), LocalCoopManager (existing autoload), LobbyManager (existing autoload)

**Spec:** `docs/superpowers/specs/2026-11-29-device-mapping-modal-design.md`

## Global Constraints

- GDScript tab-indented; `patch` tool mangles tabs — use `execute_code` with Python for .gd edits
- New `class_name` scripts must run `godot --headless --import` before GUT recognizes them
- UI scenes get load+instantiate smoke tests under `test/ui/`; logic gets unit tests under `test/input/` or `test/ui/`
- All behavior changes follow TDD: RED (watch fail) → GREEN (minimal) → REFACTOR → commit
- `test_scene_load_failed_returns_to_menu_with_reason` is flaky — rerun once before treating as real failure
- Godot headless command: `godot --headless --rendering-driver opengl3 -s addons/gut/gut_cmdln.gd -gconfig=res://gutconfig.json -gdir=res://test`
- Use `res://icon.svg` (Godot icon) as placeholder for any image assets
- UI must be responsive: use `anchors_preset`, containers, `size_flags`; no hardcoded pixel positions

## Review Focus

- **Device unplugged during modal:** if a gamepad disconnects while the modal is open, LocalCoopManager fires `device_unbound`; DeviceRow should remove itself. Confirm with a test that toggling `joy_connection_changed(false)` removes the row.
- **MKB navigation blocked:** gamepad left/right events from MKB (keyboard arrow keys) must not move the MKB row. Confirm `_on_input` filters out non-joypad events.
- **Orchestrator double-submit:** if `mapping_confirmed` fires twice (race), the second `commit_mapping()` should be a no-op (no duplicate LobbyPlayers). The orchestrator should guard with a `_committed: bool` flag.
- **Snapshot restore after partial unbind:** if a device was unbound BEFORE the modal opened but the snapshot captured it (impossible — snapshot takes current state), verify the snapshot is taken AFTER the modal instantiates but BEFORE any bind_device calls.
- **Wrap-around animation:** when a device wraps from seat 3 to seat 0 (or 0 to 3), the DeviceRow lerps across the full width. Confirm the lerp looks smooth, not teleporting. Smoke-test by forcing a wrap and visually checking.

---

### Task 1: LobbyManager `add_local_player` / `remove_local_player` wrappers

**Files:**
- Modify: `scripts/multiplayer/lobby/lobby_manager.gd`
- Test: `test/multiplayer/test_lobby_manager.gd` (add tests to existing inner class or new one)

**Interfaces:**
- Produces:
  - `LobbyManagerCode.add_local_player(local_player_id: int) -> void` — public wrapper. On server (host-self), calls `_add_player(multiplayer.get_unique_id(), local_player_id)` directly. On client, calls `_request_add_player.rpc_id(1, local_player_id)`.
  - `LobbyManagerCode.remove_local_player(local_player_id: int) -> void` — public wrapper. On server, calls `_request_remove_player(multiplayer.get_unique_id(), local_player_id)`. On client, calls `_request_remove_player.rpc_id(1, local_player_id)`.

- [ ] **Step 1: Write failing tests for `add_local_player`**

New inner class `TestAddLocalPlayer` in `test/multiplayer/test_lobby_manager.gd`:

```gdscript
class TestAddLocalPlayer:
    extends GutTest

    # test_add_local_player_as_host_bypasses_rpc
    #   Setup: mock multiplayer.is_server() -> true, stub _add_player
    #   Call: manager.add_local_player(1)
    #   Assert: _add_player was called with (host_id, 1), NOT via RPC

    # test_add_local_player_as_client_uses_rpc
    #   Setup: mock multiplayer.is_server() -> false
    #   Call: manager.add_local_player(1)
    #   Assert: _request_add_player.rpc_id(1, 1) was called

    # test_remove_local_player_as_host_calls_direct
    #   Setup: mock multiplayer.is_server() -> true
    #   Call: manager.remove_local_player(1)
    #   Assert: _request_remove_player was called with (host_id, 1)

    # test_remove_local_player_as_client_uses_rpc
    #   Setup: mock multiplayer.is_server() -> false
    #   Call: manager.remove_local_player(1)
    #   Assert: _request_remove_player.rpc_id(1, 1) was called
```

- [ ] **Step 2: Run tests to verify RED**

Run: `godot --headless --rendering-driver opengl3 -s addons/gut/gut_cmdln.gd -gconfig=res://gutconfig.json -gdir=res://test -gfocus=test/multiplayer/test_lobby_manager.gd`
Expected: FAIL — methods not defined.

- [ ] **Step 3: Implement `add_local_player` and `remove_local_player` in `lobby_manager.gd`**

Add after the `update_all_local_player_status` method (before `#region Networking Signals`):

`add_local_player(local_player_id)`: if `multiplayer.is_server()`, call `_add_player(multiplayer.get_unique_id(), local_player_id)` directly (bypasses `get_remote_sender_id` ambiguity). Else, `_request_add_player.rpc_id(1, local_player_id)`.

`remove_local_player(local_player_id)`: guard `local_player_id != DEFAULT_LOCAL_PLAYER_ID`. If server, call `_request_remove_player(multiplayer.get_unique_id(), local_player_id)`. Else, `_request_remove_player.rpc_id(1, local_player_id)`.

- [ ] **Step 4: Run tests to verify GREEN**

Run: same command. Expected: PASS for the new tests, existing tests still green.

- [ ] **Step 5: Commit**

```bash
git add test/multiplayer/test_lobby_manager.gd scripts/multiplayer/lobby/lobby_manager.gd
git commit -m "LobbyManager: add add_local_player / remove_local_player wrappers (#40)"
```

---

### Task 2: DeviceRow component

**Files:**
- Create: `scenes/ui/device_mapping/device_row.gd`
- Create: `scenes/ui/device_mapping/DeviceRow.tscn`
- Create: `test/ui/test_device_row.gd` (smoke test)

**Interfaces:**
- Consumes: `LocalCoopManager.device_bound`, `LocalCoopManager.device_unbound`, `LocalCoopManager.get_player_for_device()`, `PlayerColumn.get_target_position_for_device()`
- Produces:
  - `DeviceRow` (class_name, extends Control)
  - `var device_id: int` (set on instantiation)
  - `var lerp_speed: float = 10.0` (export)
  - `func set_device_id(id: int) -> void`
  - Autonomous: connects to LCM signals, lerps `global_position` toward target in `_process`

- [ ] **Step 1: Create `DeviceRow.tscn` scene**

Root: `Control`. Child: `TextureRect` (icon, uses `res://icon.svg` placeholder) + `Label` (device name, e.g. "Gamepad 0" or "Keyboard"). Set `mouse_filter = IGNORE` on root. Size: `Vector2(120, 40)`. Theme: dark background `StyleBoxFlat`, rounded corners `corner_radius = 4`.

- [ ] **Step 2: Write `device_row.gd` script**

```gdscript
class_name DeviceRow
extends Control

@export var device_id: int = -1
@export var lerp_speed: float = 10.0

var _target_position: Vector2

@onready var _icon: TextureRect = $Icon
@onready var _label: Label = $Label


func set_device_id(id: int) -> void:
    device_id = id
    _update_label()


func _ready() -> void:
    _update_label()
    _target_position = global_position
    LocalCoopManager.device_bound.connect(_on_device_moved)
    LocalCoopManager.device_unbound.connect(_on_device_unbound)


func _process(delta: float) -> void:
    global_position = global_position.lerp(_target_position, lerp_speed * delta)


func _on_device_moved(dev_id: int, _slot: int) -> void:
    if dev_id != device_id:
        return
    _recalculate_target()


func _on_device_unbound(dev_id: int, _slot: int) -> void:
    if dev_id != device_id:
        return
    # Device unbound — go to slot 0 visually
    _recalculate_target()


func _recalculate_target() -> void:
    var slot := LocalCoopManager.get_player_for_device(device_id)
    var modal := _find_modal()
    if not modal:
        return
    var column: PlayerColumn = modal._get_column(slot)
    if column:
        _target_position = column.get_target_position_for_device(device_id)


func _find_modal() -> Control:
    var p := get_parent()
    while p:
        if p is DeviceMappingModal:
            return p
        p = p.get_parent()
    return null


func _update_label() -> void:
    if not _label:
        return
    if device_id == LocalCoopManager.MKB:
        _label.text = "Keyboard"
    else:
        _label.text = "Gamepad %d" % device_id
```

- [ ] **Step 3: Smoke test — `test/ui/test_device_row.gd`**

Load `DeviceRow.tscn`, instantiate, check `device_id` default is -1, call `set_device_id(0)`, verify label text is "Gamepad 0", verify it's a Control node. No LocalCoopManager dependency needed for smoke test.

- [ ] **Step 4: Run smoke test**

Run: `godot --headless --import` then GUT on `test/ui/test_device_row.gd`.
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add scenes/ui/device_mapping/device_row.gd scenes/ui/device_mapping/DeviceRow.tscn test/ui/test_device_row.gd
git commit -m "DeviceMapping: add DeviceRow component with position lerp (#40)"
```

---

### Task 3: PlayerColumn component

**Files:**
- Create: `scenes/ui/device_mapping/player_column.gd`
- Create: `scenes/ui/device_mapping/PlayerColumn.tscn`
- Create: `test/ui/test_player_column.gd` (smoke test)

**Interfaces:**
- Consumes: `LocalCoopManager.slot_activated`, `LocalCoopManager.slot_deactivated`, `LocalCoopManager.get_devices_for_player()`
- Produces:
  - `PlayerColumn` (class_name, extends Control)
  - `var slot_index: int = 0` (set on creation)
  - `var row_height: float = 48.0` (export, spacing between stacked devices)
  - `func set_slot(index: int) -> void`
  - `func set_active(active: bool) -> void`
  - `func get_target_position_for_device(device_id: int) -> Vector2` — returns global position: column's top-left + vertical offset based on device's index in slot's device list

- [ ] **Step 1: Create `PlayerColumn.tscn` scene**

Root: `Panel` (or `Control` with StyleBoxFlat). Min size: `Vector2(180, 200)`. Children:
- `Label` ("Player N") at top, centered
- `Label` ("Active"/"Inactive" status) below
- `ColorRect` background that tints: full color when active, grey when inactive
- `TextureRect` for icon placeholder (`res://icon.svg`)

Use `size_flags_horizontal = 3` (expand) for responsive layout.

- [ ] **Step 2: Write `player_column.gd` script**

```gdscript
class_name PlayerColumn
extends Control

@export var slot_index: int = 0
@export var row_height: float = 48.0

var _active: bool = false

@onready var _label: Label = $Label
@onready var _status_label: Label = $StatusLabel
@onready var _bg: ColorRect = $BG


func set_slot(index: int) -> void:
    slot_index = index
    _label.text = "Player %d" % (index + 1)


func set_active(active: bool) -> void:
    _active = active
    _bg.color = Color.WHITE if active else Color(0.3, 0.3, 0.3)
    _status_label.text = "Active" if active else "Inactive"


func get_target_position_for_device(device_id: int) -> Vector2:
    var devices := LocalCoopManager.get_devices_for_player(slot_index)
    var idx := devices.find(device_id)
    if idx == -1:
        idx = devices.size()  # append at end if not found
    return global_position + Vector2(0, 80 + idx * row_height)


func _ready() -> void:
    _label.text = "Player %d" % (slot_index + 1)
    set_active(slot_index in LocalCoopManager.get_active_slots())
    LocalCoopManager.slot_activated.connect(_on_slot_activated)
    LocalCoopManager.slot_deactivated.connect(_on_slot_deactivated)


func _on_slot_activated(slot: int) -> void:
    if slot == slot_index:
        set_active(true)


func _on_slot_deactivated(slot: int) -> void:
    if slot == slot_index:
        set_active(false)
```

- [ ] **Step 3: Smoke test — `test/ui/test_player_column.gd`**

Load `PlayerColumn.tscn`, instantiate, call `set_slot(2)`, verify label is "Player 3", call `set_active(true)`, verify status label is "Active". No LocalCoopManager dependency needed for smoke test (mock the signals if needed, or just test the public API).

- [ ] **Step 4: Run smoke test**

Run: `godot --headless --import` then GUT on `test/ui/test_player_column.gd`.
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add scenes/ui/device_mapping/player_column.gd scenes/ui/device_mapping/PlayerColumn.tscn test/ui/test_player_column.gd
git commit -m "DeviceMapping: add PlayerColumn component with position lookup (#40)"
```

---

### Task 4: DeviceMappingModal container + scene

**Files:**
- Create: `scenes/ui/device_mapping/device_mapping_modal.gd`
- Create: `scenes/ui/device_mapping/DeviceMappingModal.tscn`
- Create: `test/ui/test_device_mapping_modal.gd` (smoke test)

**Interfaces:**
- Consumes: `ActionRouter.ALL`, `LocalCoopManager.get_active_slots()`, `LocalCoopManager.bind_device()`, `Input.get_connected_joypads()`, `PlayerColumn`, `DeviceRow`
- Produces:
  - `DeviceMappingModal` (class_name, extends PopupPanel)
  - `var max_seats: int = 4` (export)
  - `func popup(max_seats_override: int = -1) -> void`
  - `func close() -> void`
  - `func show_toast(message: String) -> void`
  - `func _get_column(slot: int) -> PlayerColumn` (for DeviceRow lookup)
  - `signal mapping_confirmed()`
  - `signal mapping_cancelled()`

- [ ] **Step 1: Create `DeviceMappingModal.tscn` scene**

Root: `PopupPanel`, `initial_position = 1` (centered), size `Vector2i(800, 500)`.
Structure:
```
DeviceMappingModal (PopupPanel)
├── MarginContainer
│   └── VBoxContainer
│       ├── Label "Assign Controllers"
│       ├── HBoxContainer "ColumnsContainer" (holds PlayerColumns)
│       ├── HSeparator
│       ├── HBoxContainer "Buttons"
│       │   ├── Button "SubmitBtn" (host only)
│       │   └── Button "CancelBtn"
├── Control "Overlay" (mouse_filter = IGNORE, full rect) — DeviceRows parent
└── Panel "ToastPanel" (hidden initially, bottom-center, auto-dismiss)
    └── Label "ToastLabel"
```

Use `size_flags` for responsive layout: ColumnsContainer gets `size_flags_horizontal = 3, size_flags_vertical = 3`.

- [ ] **Step 2: Write `device_mapping_modal.gd` script**

```gdscript
class_name DeviceMappingModal
extends PopupPanel

@export var max_seats: int = 4

signal mapping_confirmed
signal mapping_cancelled

var _columns: Array[PlayerColumn] = []
var _device_rows: Dictionary  # int -> DeviceRow
var _action_router: ActionRouter

@onready var _columns_container: HBoxContainer = %ColumnsContainer
@onready var _overlay: Control = %Overlay
@onready var _submit_btn: Button = %SubmitBtn
@onready var _cancel_btn: Button = %CancelBtn
@onready var _toast_panel: Panel = %ToastPanel
@onready var _toast_label: Label = %ToastLabel


func popup(max_seats_override: int = -1) -> void:
    if max_seats_override >= 0:
        max_seats = max_seats_override

    _build_columns()
    _build_device_rows()
    _setup_input()
    _submit_btn.visible = multiplayer.is_server()
    popup_centered()


func close() -> void:
    hide()
    queue_free()


func show_toast(message: String) -> void:
    _toast_label.text = message
    _toast_panel.visible = true
    var tween := create_tween()
    tween.tween_interval(2.0)
    tween.tween_property(_toast_panel, "visible", false, 0)


func _get_column(slot: int) -> PlayerColumn:
    if slot >= 0 and slot < _columns.size():
        return _columns[slot]
    return null


func _build_columns() -> void:
    for c in _columns:
        c.queue_free()
    _columns.clear()

    var ColumnScene := load("res://scenes/ui/device_mapping/PlayerColumn.tscn")
    var active_slots := LocalCoopManager.get_active_slots()
    for i in range(max_seats):
        var col := ColumnScene.instantiate() as PlayerColumn
        col.set_slot(i)
        col.set_active(i in active_slots)
        _columns_container.add_child(col)
        _columns.append(col)


func _build_device_rows() -> void:
    for row in _device_rows.values():
        row.queue_free()
    _device_rows.clear()

    var RowScene := load("res://scenes/ui/device_mapping/DeviceRow.tscn")

    # MKB row
    var mkb_row := RowScene.instantiate() as DeviceRow
    mkb_row.set_device_id(LocalCoopManager.MKB)
    _overlay.add_child(mkb_row)
    _device_rows[LocalCoopManager.MKB] = mkb_row

    # Gamepad rows
    for device_id in Input.get_connected_joypads():
        var row := RowScene.instantiate() as DeviceRow
        row.set_device_id(device_id)
        _overlay.add_child(row)
        _device_rows[device_id] = row


func _setup_input() -> void:
    _action_router = ActionRouter.new()
    _action_router.device_id = ActionRouter.ALL
    _action_router.actions_to_monitor = ["ui_left", "ui_right"]
    _action_router.action_detected.connect(_on_input)
    add_child(_action_router)


func _on_input(action_name: String, event: InputEvent) -> void:
    if not (event is InputEventJoypadButton):
        return
    if not event.pressed:
        return
    var device_id := event.device
    if device_id == LocalCoopManager.MKB:
        return

    var current_slot := LocalCoopManager.get_player_for_device(device_id)
    var new_slot: int
    if action_name == "ui_left":
        new_slot = wrapi(current_slot - 1, 0, max_seats)
    else:  # ui_right
        new_slot = wrapi(current_slot + 1, 0, max_seats)

    LocalCoopManager.bind_device(device_id, new_slot)


func _on_submit_pressed() -> void:
    mapping_confirmed.emit()
    close()


func _on_cancel_pressed() -> void:
    mapping_cancelled.emit()
    close()


func _ready() -> void:
    _submit_btn.pressed.connect(_on_submit_pressed)
    _cancel_btn.pressed.connect(_on_cancel_pressed)
    popup_hide.connect(queue_free)
```

- [ ] **Step 3: Smoke test — `test/ui/test_device_mapping_modal.gd`**

Load `DeviceMappingModal.tscn`, instantiate, verify it's a PopupPanel, verify max_seats defaults to 4, call `popup()`, verify columns were created (check `_columns.size() == 4`), verify MKB row exists. Close and verify `queue_free` was called.

- [ ] **Step 4: Run smoke test**

Run: `godot --headless --import` then GUT on `test/ui/test_device_mapping_modal.gd`.
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add scenes/ui/device_mapping/device_mapping_modal.gd scenes/ui/device_mapping/DeviceMappingModal.tscn test/ui/test_device_mapping_modal.gd
git commit -m "DeviceMapping: add DeviceMappingModal PopupPanel with input routing (#40)"
```

---

### Task 5: DeviceMappingOrchestrator

**Files:**
- Create: `scenes/ui/device_mapping/device_mapping_orchestrator.gd`
- Test: `test/ui/test_device_mapping_orchestrator.gd`

**Interfaces:**
- Consumes: `LocalCoopManager._device_to_slot`, `LocalCoopManager.bind_device()`, `LobbyManager.add_local_player()`, `LobbyManager.remove_local_player()`, `LobbyManager.reject_add_player`, `LobbyManager.get_player()`, `DeviceMappingModal.show_toast()`
- Produces:
  - `DeviceMappingOrchestrator` (class_name, extends RefCounted, or extends Node if signal connection needed)
  - `var modal: DeviceMappingModal`
  - `var _snapshot: Dictionary` (device_id → slot)
  - `var _committed: bool = false`
  - `func take_snapshot() -> void`
  - `func revert_to_snapshot() -> void`
  - `func commit_mapping() -> void`
  - `func _on_reject_add_player(local_player_id: int, reason: String) -> void`

- [ ] **Step 1: Write failing tests for orchestrator**

New file `test/ui/test_device_mapping_orchestrator.gd`. Test inner classes:

```gdscript
class TestSnapshot:
    extends GutTest
    # test_snapshot_captures_current_state
    #   Setup: LocalCoopManager with device 0 on slot 1
    #   Call: orchestrator.take_snapshot()
    #   Assert: _snapshot == {0: 1, -1: 0}

    # test_revert_restores_snapshot
    #   Setup: snapshot {0: 1}, then bind_device(0, 2)
    #   Call: orchestrator.revert_to_snapshot()
    #   Assert: get_player_for_device(0) == 1

class TestCommit:
    extends GutTest
    # test_commit_does_nothing_if_already_committed
    #   Setup: _committed = true
    #   Call: commit_mapping()
    #   Assert: stub_assert_not_called(LobbyManager, "add_local_player")

    # test_commit_adds_new_seats
    #   Setup: device 0 on slot 1, no existing LobbyPlayer(peer, 1)
    #   Call: commit_mapping()
    #   Assert: LobbyManager.add_local_player(1) called

    # test_commit_removes_empty_seats
    #   Setup: existing LobbyPlayer(peer, 2), slot 2 has no devices
    #   Call: commit_mapping()
    #   Assert: LobbyManager.remove_local_player(2) called

class TestRejection:
    extends GutTest
    # test_rejection_reverts_binding_and_toasts
    #   Setup: modal mock, device 0 on slot 1
    #   Call: _on_reject_add_player(1, "lobby full")
    #   Assert: get_player_for_device(0) == 0 (reverted), modal.show_toast called with "lobby full"
```

- [ ] **Step 2: Run tests to verify RED**

Run: `godot --headless --rendering-driver opengl3 -s addons/gut/gut_cmdln.gd -gconfig=res://gutconfig.json -gdir=res://test -gfocus=test/ui/test_device_mapping_orchestrator.gd`
Expected: FAIL — class not defined.

- [ ] **Step 3: Implement `device_mapping_orchestrator.gd`**

Extends `RefCounted` (no scene needed — lobby_root instantiates with `.new()`).

Store reference to `modal` for toast calls. Wire `LobbyManager.reject_add_player` to `_on_reject_add_player`.

`commit_mapping()`: guard with `_committed`. Read current `LocalCoopManager._device_to_slot`. For each non-zero slot with devices: if no `LobbyManager.get_player(peer_id, slot)`, call `add_local_player(slot)`. For each existing guest LobbyPlayer whose slot has no devices: call `remove_local_player(slot)`. (Need `peer_id` — use `multiplayer.get_unique_id()` for local peer.)

`_on_reject_add_player(local_player_id, reason)`: revert by binding that `local_player_id`'s devices back to slot 0, then `modal.show_toast(reason)`.

- [ ] **Step 4: Run tests to verify GREEN**

Run: same command. Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add scenes/ui/device_mapping/device_mapping_orchestrator.gd test/ui/test_device_mapping_orchestrator.gd
git commit -m "DeviceMapping: add DeviceMappingOrchestrator with snapshot/revert (#40)"
```

---

### Task 6: LobbyRoot integration (button + wiring)

**Files:**
- Modify: `scenes/menu/lobby/lobby_root.gd`
- Modify: `scenes/menu/lobby/Lobby.tscn`
- Test: `test/ui/test_lobby_root_device_mapping.gd` (smoke test)

**Interfaces:**
- Consumes: `DeviceMappingModal`, `DeviceMappingOrchestrator`, `LocalCoopManager.has_available_gamepad()`, `LobbyManager.has_room()`
- Produces: "Add Local Player" button in lobby, wired to modal+orchestrator lifecycle

- [ ] **Step 1: Add "Add Local Player" button to `Lobby.tscn`**

In the `HBoxContainer` alongside ChangeName/Ready/Start/Leave buttons, add a new `Button`:
```
[node name="AddLocalPlayerBtn" type="Button"]
unique_name_in_owner = true
custom_minimum_size = Vector2(180, 50)
layout_mode = 2
text = "Add Local Player"
```

Wire `pressed` signal to `LobbyRoot._on_add_local_player_pressed`.

- [ ] **Step 2: Add handler to `lobby_root.gd`**

Add `@onready var add_local_player_btn: Button = %AddLocalPlayerBtn`. Add to `_update_buttons_ui()`: the button is visible when `LocalCoopManager.has_available_gamepad() and LobbyManager.has_room()`. Wire `add_local_player_btn.pressed.connect(_on_add_local_player_pressed)`.

`_on_add_local_player_pressed()`:
```gdscript
func _on_add_local_player_pressed() -> void:
    var orchestrator := DeviceMappingOrchestrator.new()
    orchestrator.take_snapshot()
    
    var modal := preload("res://scenes/ui/device_mapping/DeviceMappingModal.tscn").instantiate()
    orchestrator.modal = modal
    modal.mapping_confirmed.connect(orchestrator.commit_mapping)
    modal.mapping_cancelled.connect(orchestrator.revert_to_snapshot)
    
    add_child(modal)
    modal.popup()
```

- [ ] **Step 3: Smoke test — `test/ui/test_lobby_root_device_mapping.gd`**

Load `Lobby.tscn`, verify `AddLocalPlayerBtn` exists, verify it's a Button, verify text is "Add Local Player". No multiplayer context needed for smoke test.

- [ ] **Step 4: Run smoke test**

Run: `godot --headless --import` then GUT on the smoke test.
Expected: PASS.

- [ ] **Step 5: Full suite run**

Run: `godot --headless --rendering-driver opengl3 -s addons/gut/gut_cmdln.gd -gconfig=res://gutconfig.json -gdir=res://test`
Expected: all tests pass (rerun flaky `test_scene_load_failed_returns_to_menu_with_reason` once if needed).

- [ ] **Step 6: Commit**

```bash
git add scenes/menu/lobby/lobby_root.gd scenes/menu/lobby/Lobby.tscn test/ui/test_lobby_root_device_mapping.gd
git commit -m "LobbyRoot: wire Add Local Player button to DeviceMappingModal (#40)"
```

---

### Task 7: Visual polish + screenshot review

**Files:**
- Modify: `scenes/ui/device_mapping/DeviceMappingModal.tscn`
- Modify: `scenes/ui/device_mapping/PlayerColumn.tscn`
- Modify: `scenes/ui/device_mapping/DeviceRow.tscn`

**Goal:** Review the rendered UI via screenshot, adjust responsiveness and visual hierarchy.

- [ ] **Step 1: Launch Godot editor with the modal scene**

Open `DeviceMappingModal.tscn` in the Godot editor and take a screenshot via `computer_use`. Verify:
- Columns are evenly spaced and responsive
- Toast panel is positioned at bottom-center
- Buttons are aligned
- Overall layout matches the design

- [ ] **Step 2: Adjust styling**

Fix any visual issues found in review: colors, spacing, font sizes, button sizing. Use `theme_override` properties rather than hardcoded styles.

- [ ] **Step 3: Verify responsive resize**

Resize the window and confirm columns stretch/shrink correctly. DeviceRows should relerp to updated positions.

- [ ] **Step 4: Commit**

```bash
git add scenes/ui/device_mapping/
git commit -m "DeviceMapping: visual polish and responsive layout (#40)"
```
