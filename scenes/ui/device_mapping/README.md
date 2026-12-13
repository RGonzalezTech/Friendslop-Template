# Device Mapping Modal 🎮

UI layer for assigning gamepads to local co-op seats. Host opens this modal from the lobby to configure which physical devices control which split-screen player.

## Components

| Component | Class | Role |
|---|---|---|
| `device_mapping_modal.gd` | `DeviceMappingModal` | `PopupPanel` that orchestrates the UI: builds the `PlayerColumn` grid, owns one `DeviceRow` per device (moved by reparenting into the slot's column, created/freed on `device_bound`/`device_unbound`), and routes gamepad D-pad input to move devices between columns. Submit is visible on every peer; any close other than Submit emits `mapping_cancelled`. |
| `device_row.gd` | `DeviceRow` | Per-device chip showing icon + label (e.g. "Gamepad 0", "Keyboard"). Lerps its position to the target column when the device is rebound. Listens to `LocalCoopManager.device_bound`/`device_unbound`. |
| `player_column.gd` | `PlayerColumn` | Column card showing slot label ("Player 1"–"Player 4") and active/inactive status. Provides position lookup for `DeviceRow` lerp targets. |
| `scripts/multiplayer/lobby/device_mapping_orchestrator.gd` | `DeviceMappingOrchestrator` | `Node` logic class: takes a snapshot before the modal opens, reverts on cancel, commits on confirm (maps `LocalCoopManager` bindings → `LobbyManager.add_local_player`/`remove_local_player` calls). Stays connected to `reject_add_player` while in the tree, reverts a rejected seat's devices, and emits `seat_rejected`. |

## Architecture

```mermaid
sequenceDiagram
    participant Host as Host (Lobby)
    participant Modal as DeviceMappingModal
    participant Orch as DeviceMappingOrchestrator
    participant LCM as LocalCoopManager
    participant LM as LobbyManager

    Host->>Orch: take_snapshot()
    Orch->>LCM: copy current bindings
    Host->>Modal: show_modal()
    Modal->>Modal: _build_columns() — 4 PlayerColumns
    Modal->>Modal: _build_device_rows() — MKB + gamepads
    Modal->>Modal: _setup_input() — ActionRouter(ALL)

    loop User presses D-pad left/right
        Modal->>LCM: bind_device(device_id, new_slot)
        LCM-->>Modal: device_bound signal
        Modal->>Modal: DeviceRow lerps to target column
    end

    alt Submit
        Host->>Orch: commit_mapping()
        Orch->>LM: add_local_player(id) / remove_local_player(id)
    else Cancel
        Host->>Orch: revert_to_snapshot()
        Orch->>LCM: restore original bindings
    end

    Modal->>Modal: close() → queue_free
```

## Invariants

- **MKB is permanent slot 0.** The MKB `DeviceRow` cannot be moved. `bind_device(MKB, ...)` is a no-op in `LocalCoopManager`.
- **Submit button is server-only.** `_submit_btn.visible = multiplayer.is_server()`. Clients see the modal but cannot commit changes.
- **Modal is self-cleaning.** `popup_hide` triggers `queue_free()` — no external cleanup needed.
- **D-pad wraps at edges.** `ui_left` from slot 0 wraps to `max_seats - 1`; `ui_right` from the last slot wraps to 0.
- **Icon comes from scene ExtResource**, not `preload()`, for cross-platform import compatibility.

## Cross-References

- [`scripts/input/`](../../scripts/input/README.md) — `LocalCoopManager` owns the device→seat mapping
- [`scripts/multiplayer/lobby/`](../../scripts/multiplayer/lobby/README.md) — `LobbyManager.add_local_player`/`remove_local_player` wrappers consumed by the orchestrator
