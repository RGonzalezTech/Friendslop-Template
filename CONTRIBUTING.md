# Contributing

First off, thanks for taking the time to contribute! The intention behind this repository is a genre-agnostic template for making multiplayer games in Godot.

To keep things running smoothly, please follow these guidelines when submitting issues or pull requests (PRs).

## 🚩 Reporting Issues

If you've found a bug or have a feature suggestion, please check the [existing issues](https://github.com/RGonzalezTech/Friendslop-Template/issues) first to see if it's already being discussed.

When reporting a bug, please include:
- **Godot version** (e.g., 4.8 stable).
- **Steps to reproduce** the issue.
- **Expected vs. actual behavior**.
- If possible, a **minimal reproduction project** or scene.

## 💬 Getting Help

If you have questions about how to use the template or need clarification on the codebase before starting work, please reach out via an issue.

## ⚖️ Ground Rules

* **Keep it clean:** Write clear, concise commit messages.
* **One feature per PR:** Keep your pull requests focused on a single issue or feature. It makes reviewing much easier.
* **Design first for the core:** A change to the core's design in this repository needs Raul's approval before you write code. Describe the problem and your approach in the GitHub issue, with a sequence diagram. Other work (demos, menus, bug fixes that keep the design) can be reviewed in the pull request.

## 🛠️ Development Workflow

1. **Fork & Branch:** Fork the repository and create a new branch for your feature or bugfix.
  - Use a descriptive branch name (e.g., `username/feature-name` or `fix/issue-description`).
2. **Make Changes:** Implement your changes in your new branch.
  - The code is tested via [GUT](https://gut.readthedocs.io/en/v9.5.0/). Make sure you haven't broken any existing tests.
  - If you add a new feature, add a new test for it — test first (RED → GREEN → refactor).
  - Update the relevant `README.md` if your changes modify existing behavior or project structure.
3. **Pull Request:** Submit a pull request to the `main` branch.
  - This will trigger GitHub Actions to run unit tests automatically.

## 🤖 AI Agents

Using Claude Code, Codex, or similar? Point it at [AGENTS.md](AGENTS.md). It's the same rules as this file, plus the details an agent tends to get wrong.

## 🧪 Testing

```bash
godot --headless --rendering-driver opengl3 -s addons/gut/gut_cmdln.gd -gconfig=res://gutconfig.json -gdir=res://test
```

* Added a script with `class_name`? Run `godot --headless --import` first, or GUT won't find it.
* Group related tests into inner classes (`class TestXxx: extends GutTest`), each with its own `before_each`. Network tests extend `BaseNetworkGutTest`.
* UI scenes get a load + instantiate smoke test — not full interaction tests.
* Doc-only changes don't need a test run.

## 📝 Documentation

* Every subsystem folder has a `README.md`. Keep it in sync with the code on your branch — planned stuff goes in a `docs/` design doc instead.
* Diagrams follow the [mermaid guide](docs/mermaid-guide.md): sequence diagrams by default, small and focused, real method names. Render-check before you push.
* Use backticks (`ClassName`), not Godot doc syntax (`[ClassName]`) — GitHub shows the brackets literally.
* Write down invariants, number your design decisions, and track open questions as checkboxes with a leaning.

## 📑 Pull Requests

A pull request should be mergeable from its description alone, without reading the code. The [template](.github/PULL_REQUEST_TEMPLATE.md) asks for what that takes. Please make sure that you:

1. Explain in plain language the problem, what changed and why. Add sequence diagrams if it affects the core (fundamental entities, autoloads), update the docs to match, and include a screenshot for any UI change.
2. Link to relevant issues (e.g., `closes #123`).
3. Sync your branch with `main` before submitting to minimize merge conflicts.

Some [proposed rules](AGENTS.md#proposed-rules-not-confirmed) are still unconfirmed and may change.

## 🎨 Code Style / Architecture

* **Core and games:** `scripts/` is the core. It uses good design patterns to cover what multiplayer games share: split screen, online lobbies, syncing, spawning. A game plugs in its own versions (extend a base class, supply a strategy) instead of editing it. If your game really needs a core change in your own copy of the template, make it, but treat that as the exception and keep the result modular.
* **Anti-cheat is per game:** Things like limits on movement input belong to your game, not the core.
* **Strict core, your style:** Code style is strict for the core; each game picks its own. The rule: style checks are automated and repeatable, using existing tools rather than a custom linter. Set up in [#67](https://github.com/RGonzalezTech/Friendslop-Template/issues/67).
* **Extensibility:** Write code that is genre-agnostic. Avoid hardcoding logic only meant for 2D or 3D; instead, write components that can be extended.
* **SOLID Principles:** If a script does more than one thing, it's probably doing too much. Use focused, modular components.
* **Strategies over flags:** New behavior is a new strategy (`BaseNetworkProvider`, `BasePlayerSpawnManager`), not an `if` in the base class.
* **Server-authoritative:** Clients request, the server validates. Players are always identified by `(peer_id, local_player_id)`.
* **Use the template's pipes:** Scene changes go through `SceneManager`, gameplay spawning through `HandshakeSpawner`, and input through `ActionRouter`.
* **GDScript Style:** Adhere to the official [GDScript Style Guide](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html) to keep the codebase consistent. Tabs, and warnings are treated as errors.