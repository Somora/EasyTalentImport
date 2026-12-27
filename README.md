# EasyTalentImport

![EasyTalentImport logo](assets/icon.png)

[CurseForge](https://www.curseforge.com/wow/addons/easytalentimport) · [GitHub releases](https://github.com/Somora/EasyTalentImport/releases)

Stage a talent build in the currently active World of Warcraft Retail loadout without creating a new loadout. EasyTalentImport is independently implemented using Blizzard's talent APIs and its own import window. Version 1.2.0 adds a read-only talent change preview and current build backup.

## Usage

1. Open your own Talent panel and choose the custom loadout you intend to update.
2. Apply or undo any existing staged changes first.
3. Type `/eti` in chat. Optionally select **Copy current build**, then press Ctrl+C to save Blizzard's current export elsewhere.
4. Paste a talent export string and choose **Preview changes**. Inspect the requested rank changes, choices, and expected grants. Unknown names are identified by their node/entry IDs.
5. Choose **Stage talents** only once you are satisfied with the preview. Editing the input, changing fingerprint permission or a change to the live talent loadout requires another preview. Previewing never resets or stages talents.
6. Review the staged talents and click Blizzard's **Apply Changes** yourself. If import stops partway through, do not apply; use **Undo Changes**.

Builds must match your current specialization and supported serialization version. A mismatched nonzero tree fingerprint is refused. Guide-site exports with a zero fingerprint require explicit opt-in in the import window; the addon still validates their structure, but cannot independently verify the source tree. Starter Build and ambiguous or unsupported talent metadata are refused without changing the loadout. Preview does not guarantee prerequisites, available points, or dynamic grants; actual staging is still verified against the game. Current build backup requires an editable, clean active custom loadout and uses the Blizzard UI exporter with a matching nonzero tree fingerprint. The export is selected for manual copying, never posted or applied automatically.

## Compatibility and installation

- WoW Retail 12.1.7 (interface 120107).
- Install the `EasyTalentImport` folder under `World of Warcraft/_retail_/Interface/AddOns/`.
- No automatic application, new loadouts, embedded libraries, or changes to Blizzard's own import dialog.

## Development and attribution

Run `lua tests/regression.lua` from the repository root (Lua 5.1+). These checks simulate the client; they do not prove live secure execution, taint, or frame layout. See [PROVENANCE.md](PROVENANCE.md) for primary API references and limitations.

Historical versions through 1.0.3 were credited as adapted from the `importIntoCurrentLoadout` module of TalentTreeTweaks by Numy. The 1.1.0 implementation was independently authored from Blizzard API/format contracts, without reusing that module. Historical attribution is retained; the current project license remains All Rights Reserved.
