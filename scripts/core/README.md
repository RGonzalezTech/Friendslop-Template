# Core Systems

This folder holds the scene management lifecycle for the template. These scripts handle the loading overlay and report whether the client is loading or not.

## SceneManager ([`scene_manager.gd`](./scene_manager.gd))

This autoload is responsible for transitioning between scenes via background loading while showing a loading screen and updating the loading screen's progress.

- The [`LobbyManager`](../multiplayer/lobby/README.md) will request a scene change when the `active_scene_path` property is updated.
- It creates a LoadingOverlay so users know something is happening.
- It unloads the old world and loads the new one.
- It waits for the new scene to be fully ready before removing the loading screen.
- If a threaded load fails or becomes invalid, it stops polling and emits
  `load_failed` with the scene path; `LobbyManager` returns to the main menu
  with the failure reason.

**Flow Diagram**

```mermaid
sequenceDiagram
    participant NetworkLevelRoot
    participant LobbyManager
    participant SM as SceneManager
    participant Overlay as LoadingOverlay
    participant Loader as ResourceLoader

    LobbyManager->>SM: start_transition_to(path)
    activate SM
    SM->>Overlay: await fade_in()
    activate Overlay
    deactivate Overlay
    SM->>Loader: load_threaded_request(path)
    activate Loader
    SM-->>LobbyManager: is_loading_update(true)
    Note left of LobbyManager: This updates the player status<br/>to SCENE_LOADING
    
    loop Every Few Frames
        SM->>Loader: load_threaded_get_status()
    end
    
    Loader-->>SM: Resource Loaded
    deactivate Loader
    SM->>NetworkLevelRoot: change_scene_to_packed()
    NetworkLevelRoot->>SM: mark_scene_as_loaded(self)
    Note right of NetworkLevelRoot: Clients first wait for their<br/>spawners to sync (see below)
    SM->>Overlay: await fade_out()
    activate Overlay
    deactivate Overlay
    SM-->>LobbyManager: is_loading_update(false)
    LobbyManager->>NetworkLevelRoot: signal player_status_update(id, SYNCED)
    note right of NetworkLevelRoot: NetworkLevelRoot only emits the signal if it is the server.
    NetworkLevelRoot->>NetworkLevelRoot: signal player_ready_for_gameplay(id)
    Note right of NetworkLevelRoot: The scene should pick up the signal<br/>and spawn the player or whatever
    deactivate SM
```

**How to use:** Call `SceneManager.start_transition_to("res://path/to/scene.tscn")` instead of the standard Godot change scene function.

## NetworkLevelRoot ([`network_level_root.gd`](./network_level_root.gd))

This node is responsible for informing the scene manager that the scene is loaded, and announcing players ready for gameplay.

To be used with the [PlayerSpawnManager](../multiplayer/player_spawning/README.md) to handle the lifecycle of clients.

### Waiting for spawners before hiding the loading screen

On a client, the world's existing entities (other players, enemies...) arrive through each `HandshakeSpawner`'s replay, a moment after the scene is ready. If the loading screen faded right away, they'd pop in a few frames later. So in `_ready()` the root collects every unsynced `HandshakeSpawner` beneath it (they join the `HandshakeSpawner.GROUP` group) and waits for each one's `synced` signal before calling `mark_scene_as_loaded`. Read it top to bottom; the `alt` is the only branch.

```mermaid
sequenceDiagram
    participant Spawner as HandshakeSpawner (client)
    participant Server as HandshakeSpawner (server)
    participant Root as NetworkLevelRoot
    participant SM as SceneManager

    Root->>Root: _get_unsynced_spawners()
    alt none (server, or no spawners)
        Root->>SM: mark_scene_as_loaded(self)
    else client with spawners
        Spawner->>Server: _rpc_request_spawn_replay()
        Server->>Spawner: _rpc_spawn(packet) [N times]
        Server->>Spawner: _rpc_ack_spawn_replay()
        Spawner-->>Root: signal synced()
        Note right of Root: Waits for all of them, or<br/>gives up after spawner_sync_timeout
        Root->>SM: mark_scene_as_loaded(self)
    end
```

**Invariants**

- The server never waits: its spawners own the world, so `is_synced()` is always true there.
- Only spawners under this root count. A spawner elsewhere in the tree doesn't gate the level.
- `spawner_sync_timeout` (default 5s) caps the wait. On timeout it logs a warning naming the stuck spawners and marks loaded anyway.
- A root freed mid-wait never calls `mark_scene_as_loaded` (its timer dies with it).
- The client's own player still spawns after this: the server only spawns it once the client reports `SYNCED`, which `mark_scene_as_loaded` triggers. It lands during the overlay's fade-out.
- `scene_manager` defaults to the `SceneManager` autoload; tests swap in a fake.