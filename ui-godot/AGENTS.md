# Project Rules

## Scope and Ownership

- Keep the Godot project in the single root directory `ui-godot/`; `res://`
  resolves inside it. Keep Go code in `src/` and Android Kotlin/Gradle code in
  `platform/android/`.
- Keep VPN protocol, encryption, packet processing and native profile storage
  in the Go/native backend, not GDScript or UI scenes.
- Treat backend snapshots as authoritative. UI sends requests and displays
  confirmed results; a button press must not invent a connected state.
- Do not store private keys or full user configurations in Resources, settings,
  logs, signal traces, screenshots or version control.

## Reuse and Composition

- Check `game_kit/` before building infrastructure. Application code depends on
  the kit, never the reverse. Keep the kit application-agnostic.
- Reuse the signal bus, dialog, audio and data-registry infrastructure when
  needed. Do not build parallel managers or autoload scene-local behavior.
- Assemble scenes from small child components. Preserve the shallow `BaseLevel`,
  `BaseDialog` and kit extension contracts instead of duplicating orchestration.
- Children emit signals; parents connect and react. Siblings do not reach into
  each other's internals. Cross-system requests and events go through `SB`.
- Keep modal focus, duplicate-open protection and cleanup in `DialogManager`.
  Opening a dialog must not pause VPN processing or backend event delivery.
- Find independent entities through groups. Autoloads hold cross-cutting
  services and persistent values, not references to windows, panels or dialogs.

## Typed Scene Boundaries

- Mark referenced nodes `unique_name_in_owner = true` and cache them in explicitly
  typed `@onready` fields. Use `%Name` only inside the scene that owns it.
- Use cached references in methods, not repeated `%Name`, `$Deep/Path`,
  `get_node()` or `find_child()` lookups.
- Give repeated UI elements a typed `configure()`/update API. Parents must not
  fetch their internal labels or images with string paths.
- Guard editor-time cached references with `is_instance_valid()` when `@tool`
  callbacks may run before `@onready`.
- Tests may inspect fixture internals to assert layout and visibility; this
  exception is for assertions, not runtime code.
- Explicitly type variables, constants, arguments, return values and collections.
  Use typed models in UI; `Dictionary`/`Variant` are for heterogeneous boundary data.
- Put shared enums and constants in `Constants`. Keep calculations and formatting
  in stateless `globals/` helpers that receive inputs rather than read autoloads.

## Data and Validation

- Keep authored Resource schemas and instances together in `game_data/`, grouped
  by domain. Shared external Resources are immutable; duplicate before mutation.
- Keep runtime state in separate objects. Imported profiles are backend data,
  not authored `.tres` content and not entries in `DR`.
- Check each contract at its owning boundary. Do not repeat backend validation
  in every panel or dialog, or add speculative checks and fallback factories.
- Assert broken internal contracts and invalid authored content with an
  actionable ID/path. Keep required initialization and mutations outside asserts.
- Handle rejected actions, invalid imports, corrupt settings and filesystem
  failures explicitly as recoverable boundary conditions, not assertions.
- Use `Log.log_info`, `log_debug`, `log_warn` and `log_error` for important events;
  do not add per-frame logging or log sensitive payloads.

## GDScript Section Order

Omit empty sections and use these exact headers in order:

```gdscript
# --- Enums ---
# --- Constants ---
# --- Signals ---
# --- Exports ---
# --- @onready ---
# --- State ---
# --- Lifecycle ---
# --- Handlers ---
# --- Public ---
# --- Private ---
```

- Keep engine callbacks in Lifecycle, `_on_*` signal handlers in Handlers,
  public methods without a leading underscore in Public and other methods in Private.
- Keep resource property setters with their declarations.

## Files and Assets

- Keep application UI under `components/ui/` and reusable kit UI under
  `game_kit/components/ui/`. Prefix scene/script filenames with `ui_` and preserve
  script `.uid` sidecars when moving files.
- Keep `levels/` for thin scene assembly, `components/vpn/` for runtime models
  and adapters, `resources/` for themes/styles and `assets/` for artwork/audio.
- Preserve existing images, audio, fonts, styles and original application artwork,
  including assets under `unused/`. Do not delete them without explicit approval.
- Generate missing artwork with `scripts/art/openai_image.py` and approved style
  references. Do not hand-author SVG substitutes or rasterize them as generation.
- Do not overwrite unfamiliar user changes or copy another project's game logic.
- Keep reusable tools in `scripts/`. Put one-off tools, output and evidence under
  ignored `temp/` with a `.gdignore` marker; reserve `releases/` for builds.

## Documentation

- Keep exactly three specifications in `docs/`: `ARCHITECTURE.ru.md`,
  `BUSINESS_ENTITIES.ru.md` and `RESOURCES.ru.md`. Keep each rule in one section.
- Write canonical architecture, terminology and data contracts, not work diaries,
  change histories, progress entries, test results or verification evidence.
- Do not include task context, machine-specific paths or local environment state.
- Keep root Markdown to a short `README.md` with documentation links and actionable
  rules in `AGENTS.md`; do not add nested READMEs or duplicate instruction files.
- Report work and verification in the task response, not in specifications.

## Verification and Profile Safety

- Every automated Godot launch uses `-- --test-profile`. Do not read or modify
  real `user://` profiles or the original source game's progress during verification.
- Persistence tests select a new isolated fixture path before enabling writes,
  restore the disabled-write boundary and delete only their own fixture files.
- Run affected scenarios, headless import, `python3 tests/godot_diagnostics_test.py`
  and graphical checks for UI changes. Inspect logs, not only exit codes.
- Normal runs must have zero warnings, errors or shutdown leaks. Fix causes;
  do not mute diagnostics, add blanket allowlists or weaken failing checks.
- Keep expected failure-path fixtures in separate processes. Keep logs and
  screenshots under ignored `temp/ui-review/` and do not disturb existing sessions.
- Report exactly what was and was not verified, including any pre-existing failures.
