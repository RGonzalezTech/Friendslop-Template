# Lobby System 👥

This folder contains the nodes for tracking connected players and their name/status in a multiplayer session. The lobby is also responsible for announcing the current scene to all players.

## 📂 Components

-   [`LobbyManager`](./lobby_manager.gd): This autoload orchestrates the lobby & lobby player lifecycles, handling player joins/leaves, status updates, and it leverages [SceneManager](../../core/README.md) for scene transitions.
    - The [Lobby](./lobby.gd) node is a data container that represents the current lobby status and the active map.
-   [`DeviceMappingOrchestrator`](./device_mapping_orchestrator.gd): `Node` that bridges the device-mapping modal to the lobby. `take_snapshot()`/`revert_to_snapshot()` bracket the modal session; `commit_mapping()` removes empty guest seats first, then adds new ones (so a moved seat frees capacity), via `LobbyManager.add_local_player`/`remove_local_player`. It stays connected to `LobbyManager.reject_add_player` while in the tree, moves a rejected seat's devices back to the primary slot, and emits `seat_rejected` (the owning lobby UI listens to it to notify the player; the modal itself is usually gone by then). A `"seat already exists"` rejection is ignored, since the server already has that seat. See the [modal README](../../../scenes/ui/device_mapping/README.md).
-   [LobbyPlayer](./lobby_player.gd): Represents a single player (a "node" under a network peer).
    - **Identity**: Each player is uniquely identified by the combination of `peer_id` and `local_player_id`.
    - **Naming**: Primary players (`local_player_id == 0`) have a configurable name. The server picks their starting name when it spawns them: "Player N", with the lowest N no current primary player is using. Guest players (`local_player_id > 0`) automatically derive their name from their parent (Primary) player.
    - **Synchronization**: Managed by [MultiplayerSynchronizer](https://docs.godotengine.org/en/stable/classes/class_multiplayersynchronizer.html).

## 🏗️ Architecture Overview

```mermaid
sequenceDiagram
    participant PM as PeerManager
    participant LM as LobbyManager
    participant LN as Lobby
    participant MS as MultiplayerSpawner
    participant LP as LobbyPlayer
    participant SM as SceneManager

    PM->>LM: signal connection_established
    activate LM
    alt as server
        LM->>LN: configure lobby state for hosting
        activate LN
        Note right of LN: Lobby state is broadcast<br/> via MultiplayerSynchronizer
        deactivate LN
    end
    loop on player joined
        LM->>MS: MultiplayerSpawner.spawn([peer_id, local_id, starting_name])
        activate MS
        note right of MS: MultiplayerSpawner handles spawning<br/> LobbyPlayer on all peers.<br/>Guests are spawned without starting_name.
        MS->>LP: Instances LobbyPlayer<br/>under /LobbyPlayers
        activate LP
        LP-->>LM: signal player_joined(peer_id, local_id)
        deactivate LP
        deactivate MS
    end
    deactivate LM

    alt scene changes
        LN-->>LM: signal scene_changed
        activate LM
        note right of LN: When the server updates active_scene_path,<br/>LobbyManager will request a scene change.
        LM->>SM: SceneManager.start_transition_to(active_scene_path)
        activate SM
        SM-->>LM: signal is_loading_update(true)
        LM->>LP: update_all_local_player_status(SCENE_LOADING)
        note right of LM: All peers are now loading the scene.
        SM-->>LM: signal is_loading_update(false)
        deactivate SM
        LM->>LP: update_all_local_player_status(SYNCED)
        deactivate LM
    end 

    alt peer disconnects
        PM-->>LM: signal peer_disconnected(peer_id)
        Note right of LM: LobbyManager gets all LobbyPlayer nodes for<br/> this peer and frees them
        loop per LobbyPlayer where LobbyPlayer.peer_id == peer_id
            LM->>LP: queue_free()
            Note left of LP: Node leaves tree on all peers via<br/> MultiplayerSpawner.
            LP-->>LM: child_exiting_tree
            note right of LM: LobbyManager then emits that the player left.
            LM->>LM: emit player_left
        end
    end
```

### 🎮 Split-Screen & Guest Players

While a `peer_id` represents a network connection, a `local_player_id` represents a distinct player on that device.

- **Primary Player (`0`)**: The main player associated with the peer.
- **Guest Player (`1+`)**: Additional local players (split-screen). Guests are linked to the Primary player on the same peer via the `_parent_lobby_player` property.

#### Join Request/Response Protocol

`DeviceMappingOrchestrator` communicates with `LobbyManager` (`LocalCoopManager` itself has no network effects) via RPCs to add and remove split-screen seats. The flow is server-authoritative — clients request, the server validates and acts.

**Public wrappers**: `LobbyManager` exposes two convenience methods that `DeviceMappingOrchestrator` uses instead of raw RPCs:

- `add_local_player(local_player_id: int)` — Server: runs the same validation as the RPC path (`_try_add_local_player`), emitting `reject_add_player` on failure. Client: sends `_request_add_player` RPC to server.
- `remove_local_player(local_player_id: int)` — Server: frees the `LobbyPlayer` directly. Client: sends `_request_remove_player` RPC. Guards against removing `DEFAULT_LOCAL_PLAYER_ID` (host), which is a no-op with a warning.

Rejections come back as `_reject_add_player` → the `reject_add_player(local_player_id, reason)` signal. Reasons: `"seat already exists"`, `"lobby full"`, `"no host player for peer"`.

**Capacity check**: `LobbyManager.has_room()` counts `_lobby_players_container` children that are not `is_queued_for_deletion()` and compares that against `current_lobby.max_players`. It reads the container directly (a seat released this frame no longer counts) rather than tracking a separate counter, so it can never drift.

```mermaid
sequenceDiagram
    participant Orch as DeviceMappingOrchestrator
    participant LM as LobbyManager (Server)
    participant LP as LobbyPlayer

    Note over Orch, LM: Adding a guest seat
    Orch->>LM: add_local_player(local_id)
    activate LM
    Note right of LM: server: _try_add_local_player<br/>client: _request_add_player RPC
    alt seat already exists
        LM-->>Orch: _reject_add_player(local_id, "seat already exists")
    else lobby full
        LM-->>Orch: _reject_add_player(local_id, "lobby full")
    else no host player for peer
        LM-->>Orch: _reject_add_player(local_id, "no host player for peer")
    else success
        LM->>LM: _add_player(peer_id, local_id)
        LM->>LP: spawn LobbyPlayer
        activate LP
        LP-->>LM: player_joined signal
        deactivate LP
    end
    deactivate LM

    Note over Orch, LM: Removing a guest seat
    Orch->>LM: remove_local_player(local_id)
    activate LM
    Note right of LM: server: _try_remove_local_player<br/>client: _request_remove_player RPC
    alt local_id == 0 (host)
        Note right of LM: Refused — host removed<br/>on peer disconnect
    else player found
        LM->>LP: queue_free()
    end
    deactivate LM
```

#### LobbyPlayer Name Inheritance

Guest players stay in sync with their Primary player through signal cascading and property resolution inside `LobbyPlayer`.

1. **Signal Connection**: When a guest player is assigned a `_parent_lobby_player`, it automatically connects to the parent's `info_changed` signal.
2. **Cascading**: Any change to the primary player triggers `info_changed`, which the guest catches and re-emits to update their own UI representations.
3. **Getter Resolution**: When the UI reads `player_name`, the getter behaves differently depending on `local_player_id`:
   - If `local_player_id == 0` (Primary), it directly returns the underlying `player_name` String.
   - If `local_player_id > 0` (Guest), it dynamically fetches the parent's name and appends its own ID.

```mermaid
sequenceDiagram
    participant P as Primary (id: 0)
    participant G as Guest (id: 1+)
    participant UI as UI Element

    Note over P, G: 1. Setup: Establishing the Connection<br/>Only occurs when local_player_id > 0
    G->>G: set _parent_lobby_player
    activate G
    G->>P: connect info_changed signal
    G->>G: info_changed.emit()
    deactivate G

    Note over P, G: 2. Updates: Signal Cascading<br/>The guest lobby player only relays<br/>the info_changed signal.
    P->>P: Primary.player_name = "HostName"
    P->>G: Primary.info_changed.emit()
    activate G
    G->>UI: G.info_changed.emit()
    deactivate G

    Note over P, UI: 3. Reading Player Name

    note right of P: When you query player_name<br/> for the primary LobbyPlayer<br/>it's a simple getter/setter
    alt Primary Read
        UI->>P: Read player_name
        P-->>UI: return "HostName"
    end

    Note right of G: When you query player_name<br/> for a guest LobbyPlayer<br/>It pulls the parent's name<br/> and appends its own ID.

    alt Guest Read
        UI->>G: Read player_name
        activate G
        G->>P: Read Primary's player_name
        P-->>G: return "HostName"
        G-->>UI: return "HostName (1)"
    end
    deactivate G
```
