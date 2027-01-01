# AGENTS.md — AI Agent Instructions

How AI coding agents (Claude Code, Codex, Hermes, etc.) work in this repo. Humans: see [CONTRIBUTING.md](CONTRIBUTING.md) — same rules, less shouting.

## Core and Games

- **`scripts/` is the core** (all of it, not just `scripts/core/`). It uses good design patterns to cover what multiplayer games share: split screen, online lobbies, syncing, spawning
- **Games plug in, they don't edit.** Extend a base class or supply a strategy. People who clone the template may change core code in their own copy when their game really needs it. That is the exception, and the result stays modular
- **Anti-cheat belongs to each game**, not the core (e.g. limits on movement input)
- **Core design changes to this repository need Raul's approval before you write code.** Put the problem, the approach and a sequence diagram in the GitHub issue. Other work (demos, menus, bug fixes that keep the design) can be reviewed in the PR
- **Code style is strict for the core**; each game picks its own. The rule: style checks are automated, repeatable and use existing tools, with no custom linter. Set up in [#67](https://github.com/RGonzalezTech/Friendslop-Template/issues/67)

## Documentation Conventions

- Every subsystem folder gets a `README.md` mirroring the code tree. Root README links to each one
- Diagrams follow [`docs/mermaid-guide.md`](docs/mermaid-guide.md). The short version:
  - Flows, signals, lifecycles, RPC protocols → `sequenceDiagram` (the default)
  - "What are the parts" → a `Piece | Job | Knows about` table, not a graph
  - `graph TD` only for strict has-a trees — one arrow meaning, no orphan nodes
  - ≤ 6 participants, ≤ ~20 messages, one concern per diagram — split rather than grow
  - `->>` calls/RPCs, `-->>` signals/returns. Labels use real method/signal names from the code
  - Show the happy path + the branches that change behavior (reject, disconnect, server vs client). Skip asserts, logging, helpers
- **Verify every name** in a diagram or doc against the code, and render it (`npx -p @mermaid-js/mermaid-cli mmdc -i x.mmd -o x.svg`) before committing
- Cross-system doc comments can lie too ("X calls this"). Read both sides before wiring anything
- Backtick code fences (`ClassName`) — never Godot doc syntax (`[ClassName]`, `[method foo]`), which renders as literal brackets on GitHub
- Document API with purpose, not just signature. List invariants explicitly

## Architecture Rules

- **Simple over Complex.** No monolithic managers. If a script does more than one thing, split it
- **Genre-agnostic.** No hardcoded 2D-only or 3D-only logic in shared systems — write components that extend
- **Strategy pattern for pluggable behavior**: `BaseNetworkProvider` (ENet/Steam), `BasePlayerSpawnManager` (Simple/CollQueue). New behavior = new strategy, not a flag on the base
- **Server-authoritative.** Clients request via RPC, the server validates and acts (see the lobby join protocol)
- **Player identity is `(peer_id, local_player_id)`.** Primary = `0`, guests = `1+`. Never key players by `peer_id` alone
- **Local co-op has three layers** — device (gamepad), seat (`local_player_id`), network (`LobbyPlayer`). `LocalCoopManager` owns device → seat and has no network effects. Don't blur them
- **Scene changes** go through `SceneManager.start_transition_to()`, never `change_scene_to_*()` directly
- **Gameplay spawning** goes through `HandshakeSpawner`, not `MultiplayerSpawner`, so late joiners get the replay
- **Input** goes through `ActionRouter`, not `Input.is_action_pressed()` in player scripts
- Gameplay scenes own their own logic and state when possible

## Testing

- **TDD for all behavior changes**: write the failing test, run GUT and confirm RED, implement the minimum, confirm GREEN, refactor. Run the suite yourself — don't hand that to the user
- GUT headless (`-gconfig` and `-gdir` are required):
  ```bash
  godot --headless --rendering-driver opengl3 -s addons/gut/gut_cmdln.gd -gconfig=res://gutconfig.json -gdir=res://test
  ```
- After adding a script with `class_name`, run `godot --headless --import` first — otherwise GUT reports `Identifier "X" not declared`
- Don't verify autoload or `class_name` code with `godot -s script.gd` — that skips autoloads and the class registry. Use a throwaway GUT test
- Group related tests into inner classes (`class TestXxx: extends GutTest`), each with its own `before_each` that builds + autofrees the object under test. Network tests extend `BaseNetworkGutTest` (`test/__setup__/`)
- UI scenes get a load + instantiate smoke test under `test/ui/`, then the user does UX validation
- Doc-only edits skip the suite
- `test_scene_load_failed_returns_to_menu_with_reason` (`test/multiplayer/test_lobby_manager.gd`) is flaky — rerun once before treating it as real

## Git

- One feature per PR. Branch: `username/feature-name` or `fix/issue-description`
- Commits: `Component: what changed (#issue)`, imperative mood
- Multi-module branches split bottom-up in history: design doc → existing-code wrappers → pure logic → coordinators → leaf UI → top-level scene
- A `.gd.uid` sidecar goes in the same commit as its script — test scripts included
- Don't commit, push, or rewrite history unless asked

## Pull Requests

Raul must be able to merge from the description alone, without reading code. Fill in the [PR template](.github/PULL_REQUEST_TEMPLATE.md):

- The problem, then what changed and why, in plain language
- Sequence diagrams if it affects the core (fundamental entities, autoloads)
- Docs updated to match
- A screenshot for any UI change

## Proposed Rules (not confirmed)

These are Claude's suggestions. Raul has not confirmed them, and they may change.

- The core still checks its own messages: the right player sent it, the seat is free, the lobby has room. This is correctness, not anti-cheat
- Failures during play are handled and reported, not asserted. Godot strips `assert` from release builds, so it only catches a developer's setup mistakes
- Add an extension point only when a real demo needs it
- A PR shows tests that failed before and pass after, plus a separate review against these rules

## GDScript

- Tab-indented. Official [GDScript Style Guide](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html)
- **Warnings are errors.** `clamp()` and `Dictionary.get()` return `Variant`, so `var x := clamp(...)` won't parse. Use `clampi()` / `clampf()` and explicit annotations (`var x: int = dict.get(...)`)
