# Changelog

## Version 1.2.0

- Add read-only preview of added/removed ranks, changed choices and expected grants. Require a matching live preview immediately before staging.
- Add Copy current build to obtain the active loadout export from the Blizzard UI and select it for Ctrl+C without applying or transmitting anything.
- Keep manual Stage and Blizzard Apply Changes distinct, strict tree fingerprint checks, and existing partial-staging safeguards.
- Extend Lua 5.1 regression fixtures for preview, stale data and backup; live client remains unverified.

## Version 1.1.0

- Independently reimplemented the addon using Blizzard's documented talent API and an addon-owned `/eti` import window; no third-party addon implementation is included.
- Validate specialization, serialization, complete decoded talent records, ranks, choices and tree fingerprint before resetting the active loadout. Guide-site exports with a zero fingerprint require explicit opt-in.
- Stage talents in the currently active custom loadout only, keep Apply Changes manual, and report any partial staging with Undo Changes guidance.
- Target Retail 12.1.7 (interface 120107); regression tests use mocked API behavior. Live client behavior remains unverified.
- Add independent Lua 5.1 regression coverage and document source provenance.

## 1.0.3 - 2026-10-23

- Prevented Enter in current-loadout mode from invoking Blizzard's new-loadout import.
- Removed the synthetic loadout name written into Blizzard's import dialog.
- Blocked current-loadout imports during combat, while inspecting, or when the config cannot be edited.
- Stop on reset failure and report incomplete purchases instead of silently succeeding.
- Preserve partial rank-purchase progress and skip automatically granted talents.
- Reject invalid characters and truncated talent strings before resetting talents.

## 1.0.2 - 2026-10-15

- Updated the Retail interface version to 120105 for World of Warcraft 12.1.5.

## 1.0.1 - 2026-08-12

- Updated the Retail interface version to 120100 for World of Warcraft 12.1.0.

## 1.0.0 - 2026-08-03

- Initial release.
- Adds an option to import a talent string into the currently selected loadout.
- Keeps Blizzard's Apply Changes step manual to avoid tainting the talent UI.
- Validates the specialization, serialization version, and talent tree hash before importing.
