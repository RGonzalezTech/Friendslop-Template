# Device Mapping Modal 🎮

UI layer for assigning gamepads to local co-op seats. Host opens this modal from the lobby to configure which physical devices control which split-screen player.

## Components

| Piece | Job | Knows about |
|---|---|---|
| `DeviceMappingModal` (`device_mapping_modal.gd`) | `PopupPanel` that builds the `PlayerColumn` grid, owns one `DeviceRow` per device, moves a row by reparenting it into its slot's column, and turns gamepad D-pad input into `bind_device` calls. Emits `mapping_confirmed` on Submit and `mapping_cancelled` on any other close. `show_toast` displays messages. | `LocalCoopManager` (`device_bound`/`device_unbound`, `bind_device`), `ActionRouter` |
| `PlayerColumn` (`player_column.gd`) | Card for one slot: "Player N" title, active/inactive status, and a `%DeviceList` container. `add_device_row` places a row in it. | `LocalCoopManager` (`slot_activated`/`slot_deactivated`) |
| `DeviceRow` (`device_row.gd`) | Dumb chip for one device ("Keyboard" / "Gamepad N"). No logic, no placement. | `LocalCoopManager.MKB` (for the label only) |
| `DeviceMappingOrchestrator` ([`scripts/multiplayer/lobby/`](../../../scripts/multiplayer/lobby/README.md)) | `Node` that `attach`es to the modal: snapshots bindings, reverts on cancel, commits seats on confirm, and re-emits seat rejections as `seat_rejected`. | `LocalCoopManager`, `LobbyManager` |

## Flow

```mermaid
sequenceDiagram
    participant Modal as DeviceMappingModal
    participant Orch as DeviceMappingOrchestrator
    participant LCM as LocalCoopManager
    participant LM as LobbyManager

    Note over Modal,Orch: Open
    Orch->>Orch: attach(modal) / take_snapshot()
    Orch->>LCM: get_bindings()
    Modal->>Modal: show_modal()

    Note over Modal,LCM: Move a device
    loop D-pad left/right
        Modal->>LCM: bind_device(device_id, new_slot)
        LCM-->>Modal: device_bound(device_id, slot)
        Modal->>Modal: reparent DeviceRow via PlayerColumn.add_device_row
    end

    alt Submit
        Modal-->>Orch: mapping_confirmed
        Orch->>LM: add_local_player / remove_local_player
    else Cancel, Esc, B, outside click
        Modal-->>Orch: mapping_cancelled
        Orch->>LCM: restore_bindings(snapshot)
    end

    Note over Orch,LM: Reject (async, may arrive after the modal closed)
    LM-->>Orch: reject_add_player(local_player_id, reason)
    Orch->>LCM: bind_device(device_id, PRIMARY_SLOT)
    Orch-->>Modal: seat_rejected, then show_toast(reason) if still open
```

## Invariants

- **MKB is permanent slot 0.** The modal ignores D-pad input from MKB, and `bind_device(MKB, ...)` is a no-op in `LocalCoopManager`.
- **Submit is visible on every peer.** Each peer commits its own local seats through the orchestrator (`LobbyManager.add_local_player`/`remove_local_player`); the server validates and may answer with `reject_add_player`.
- **Any close other than Submit is a cancel.** Cancel button, Esc, B, and outside click all emit `mapping_cancelled`, which reverts bindings.
- **Modal is self-cleaning.** `popup_hide` triggers `queue_free()` — no external cleanup needed.
- **Rows follow hot-plug.** `device_bound` creates/places a row, `device_unbound` frees it. Devices are placed by container reparenting, never by position.
- **D-pad wraps at edges.** `ui_left` from slot 0 wraps to `max_seats - 1`; `ui_right` from the last slot wraps to 0.
- **Icon comes from scene ExtResource**, not `preload()`, for cross-platform import compatibility.

## Cross-References

- [`scripts/input/`](../../scripts/input/README.md) — `LocalCoopManager` owns the device→seat mapping
- [`scripts/multiplayer/lobby/`](../../scripts/multiplayer/lobby/README.md) — `LobbyManager.add_local_player`/`remove_local_player` wrappers consumed by the orchestrator
