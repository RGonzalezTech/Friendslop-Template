# Device Mapping Modal 🎮

UI layer for assigning gamepads to local co-op seats. Any peer opens this modal from the lobby to configure which physical devices control which split-screen player.

## Components

| Piece | Job | Knows about |
|---|---|---|
| `DeviceMappingModal` (`device_mapping_modal.gd`) | `PopupPanel` that builds the `PlayerColumn` grid, owns one `DeviceRow` per device, moves a row by reparenting it into its slot's column, and turns gamepad D-pad input into `bind_device` calls. Emits `mapping_confirmed` on Confirm (`%SubmitBtn`) and `mapping_cancelled` on any other close. `show_toast` displays a message (not wired to anything yet). | `LocalCoopManager` (`device_bound`/`device_unbound`, `bind_device`), `PriorityActionRouter` |
| `PlayerColumn` (`player_column.gd`) | Card for one slot: "Player N" title, active/inactive status, and a `%DeviceList` container. `add_device_row` places a row in it. | `LocalCoopManager` (`slot_activated`/`slot_deactivated`) |
| `DeviceRow` (`device_row.gd`) | Dumb chip for one device ("Keyboard" / "Gamepad N"). No logic, no placement. | `LocalCoopManager.MKB` (for the label only) |
| `DeviceMappingOrchestrator` ([`scripts/multiplayer/lobby/`](../../../scripts/multiplayer/lobby/README.md)) | `Node` that `attach`es to the modal: snapshots bindings, reverts on cancel, commits seats on confirm, and re-emits seat rejections as `seat_rejected` for the owning lobby UI. | `LocalCoopManager`, `LobbyManager` |

## Flow

```mermaid
sequenceDiagram
    participant UI as Owning UI (lobby menu)
    participant Modal as DeviceMappingModal
    participant Orch as DeviceMappingOrchestrator
    participant LCM as LocalCoopManager
    participant LM as LobbyManager

    Note over Modal,Orch: Open
    UI->>Orch: attach(modal)
    Orch->>LCM: get_bindings() (snapshot)
    UI->>Modal: show_modal()

    Note over Modal,LCM: Move a device
    loop D-pad left/right
        Modal->>LCM: bind_device(device_id, new_slot)
        LCM-->>Modal: device_bound(device_id, slot)
        Modal->>Modal: reparent DeviceRow via PlayerColumn.add_device_row
    end

    alt Confirm
        Modal-->>Orch: mapping_confirmed
        Orch->>LM: remove_local_player / add_local_player
    else Cancel, Esc, B, outside click
        Modal-->>Orch: mapping_cancelled
        Orch->>LCM: restore_bindings(snapshot)
    end

    Note over Orch,LM: Reject (async, usually after the modal closed)
    LM-->>Orch: reject_add_player(local_player_id, reason)
    Orch->>LCM: bind_device(device_id, PRIMARY_SLOT)
    Orch-->>UI: seat_rejected(local_player_id, reason)
```

## Invariants

- **MKB is permanent slot 0.** The modal ignores D-pad input from MKB, and `bind_device(MKB, ...)` is a no-op in `LocalCoopManager`.
- **Confirm is visible on every peer.** Each peer commits its own local seats through the orchestrator (`LobbyManager.add_local_player`/`remove_local_player`); the server validates and may answer with `reject_add_player`.
- **Any close other than Confirm is a cancel.** Cancel button, Esc, B, outside click, and freeing the modal while it is open all emit `mapping_cancelled` exactly once, which reverts bindings.
- **Confirm has focus on open.** A / Enter presses it. Left/right focus neighbours on both buttons point to themselves, so the D-pad only moves pads. The modal's router is a `PriorityActionRouter` (routes in `_input`), so focus navigation on the focused button can't swallow the D-pad press first.
- **Every gamepad can move.** The router runs in `ActionRouter.ALL` mode, which ignores the device stored on the stock `ui_left`/`ui_right` events (device 0).
- **Rejections outlive the modal.** The modal frees itself on Confirm, so feedback for a rejected seat belongs to the owning lobby UI via `seat_rejected`.
- **Modal is self-cleaning.** `popup_hide` triggers `queue_free()` — no external cleanup needed.
- **Rows follow hot-plug.** `device_bound` creates/places a row, `device_unbound` frees it. Devices are placed by container reparenting, never by position.
- **D-pad wraps at edges.** `ui_left` from slot 0 wraps to `max_seats - 1`; `ui_right` from the last slot wraps to 0.
- **Icon comes from scene ExtResource**, not `preload()`, for cross-platform import compatibility.

## Cross-References

- [`scripts/input/`](../../../scripts/input/README.md) — `LocalCoopManager` owns the device→seat mapping
- [`scripts/multiplayer/lobby/`](../../../scripts/multiplayer/lobby/README.md) — `LobbyManager.add_local_player`/`remove_local_player` wrappers consumed by the orchestrator
