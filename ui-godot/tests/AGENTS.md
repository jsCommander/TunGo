# Test Rules

- Test observable application behavior through public APIs and real UI input.
  Do not call private handlers or fabricate completion events to bypass behavior.
- Keep directly runnable `.tscn` scenarios small. Recreate fixture state between
  independent cases without building a suite registry or discovery framework.
- Test shared behavior once per outcome or meaningful boundary, not once per
  profile name, catalog entry or artwork variant.
- Do not recreate removed application APIs to keep obsolete tests compiling.
- Use explicitly typed fixture references and models. Tests may inspect scene
  internals for layout and visibility assertions, not for runtime orchestration.
- Every automated Godot launch includes `-- --test-profile`; executable fixtures
  refuse to run without it. Do not read or modify real user profiles or progress.
- Persistence fixtures select new isolated paths before enabling writes, restore
  the disabled-write boundary and clean up only their own files.
- Every scenario has bounded waits, a clear PASS/FAIL result, nonzero checks and
  a nonzero exit code on failure. Zero assertions is not a passing test.
- Check complete engine logs as well as exit codes. Normal launches must have
  no warnings, errors or shutdown leaks; do not hide them with allowlists.
- Keep intentional failure fixtures in separate processes and assert the exact
  expected failure. Never mute internal assertions to keep a fixture running.
- Run the affected scene first; broad diagnostics are final verification.
  Graphical checks are required for visible UI changes.
- Keep screenshots and logs under ignored `temp/ui-review/` with `.gdignore`.
  Do not change running editor sessions, release builds or real VPN connections.
- Keep asset integrity checks separate from application stories. Change obsolete
  layout expectations only when the corresponding feature is intentionally removed,
  not to hide a regression in retained behavior.
