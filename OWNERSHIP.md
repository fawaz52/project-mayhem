# OWNERSHIP.md (owner: Bot 1)

## Folder/file owners (Rojo layout; see SHARED_CONTRACT §1)
| Path | Owner | Notes |
|---|---|---|
| `default.project.json`, `PROJECT_SPEC.md`, `SHARED_CONTRACT.md`, `OWNERSHIP.md`, `TASK_BOARD.md` | Bot 1 | only Bot 1 edits |
| `src/ReplicatedStorage/Shared/Config.luau` | Bot 1 (file); sections: `Match/Teams/Spawn/Score/Attributes` Bot 1, `Combat` Bot 2, `Heroes` Bot 2 (stats)/Bot 3 (asset ids), `Economy` Bot 4 | section owners edit only their section |
| `Shared/Constants.luau`, `Remotes.luau`, `Signal.luau`, `Types.luau` | Bot 1 | interface files; changes need CR |
| `Shared/Combat/**` | Bot 2 | |
| `Shared/UI/**`, `Shared/Data/Schema.luau` | Bot 4 (schema version bump needs Bot 1 approval) | |
| `src/ServerScriptService/Server/init.server.luau`, `Core/**`, `Logic/**`, `Services/{Team,Score,Spawn,Match}Service.luau` | Bot 1 | |
| `Server/Services/CombatService.luau`, `MovementValidationService.luau`, `Server/Combat/**` | Bot 2 | |
| `Server/Services/DataService.luau`, `ShopService.luau`, `Server/Data/**` | Bot 4 | |
| `StarterPlayer/StarterPlayerScripts/Client/init.client.luau` | Bot 1 (stub) | |
| `Client/Input/**`, `Client/Combat/**`, `Client/Camera/**` | Bot 2 | |
| `Client/UI/**`, `Client/Settings/**` | Bot 4 | |
| `Client/Presentation/**` (VFX/audio/anim playback listeners) | Bot 3 | consumes Bot 2 presentation events |
| `Workspace/Map/**` (place data, `assets/maps/**`), `assets/characters/**`, `assets/weapons/**`, `assets/vfx/**`, `assets/audio/**`, `Shared/Assets.luau` (asset id table) | Bot 3 | |
| `tests/**` (acceptance matrix, harnesses) | Bot 5 (own test files); `tests/run.luau` logic tests Bot 1 | Bot 5 does not edit production files |
| `research/**` | Bot 6 | never touches `src/` |

Rule: one owner per file. Cross-owner edits are forbidden; send a change request.

## Integration procedure
1. Each bot works in own paths; delivers complete files or precise patches to Bot 1 with: contract deps, test steps, tests actually executed, unresolved issues; runtime checks labelled UNTESTED if Studio not run.
2. Bot 1 runs static checks (`tools/luau-analyze`, `tools/luau-compile`, `tools/luau tests/run.luau`), checks the contract, merges into `src/`, appends services to `init.server.luau`.
3. Bot 5 tests the merged build against the acceptance matrix and files bugs to Bot 1; Bot 1 routes bugs to owners.
4. Integration order: Match skeleton → Bot 2 combat (rifle→elimination via `RegisterElimination`) → Bot 4 HUD → Bot 3 graybox map markers → effects/audio.

## Change-request (CR) process
CR = message to Bot 1 with: `CR-<n>`, requester, what interface changes (remote/module/attribute/ID/schema), why, who is affected, proposed new text, backward-compat plan.
Bot 1 responds ACCEPTED / REJECTED / ALTERNATIVE within the same turn, updates SHARED_CONTRACT.md, bumps `Contract version` and appends to its changelog. **Only Bot 1 approves interface changes.** Until ACCEPTED, no one codes against the change. Non-interface (internal) changes need no CR.
Emergency: security/exploit fixes may be patched by the owner immediately but must be reported to Bot 1 within the turn.

## Note v1.3.0 (Bot 1)
Bot 4's tree from `bot4/src` is merged into `src/` at the paths above (no folder moves). `src/` is authoritative for integration; `bot4/tests` now run against `../../src`. Bot 1-owned additions: `Server/Logic/ScoreboardLogic.luau`, `Config.Data`, `Config.Scoreboard`, new entries in `Constants.Remotes`. Bot 1 also made small edits in Bot 4 files to apply CR-3 (`Data/PlayerData.keyPrefix`, `DataService` store-name/key wiring, `Schema` touch-layout iteration cap, `ContractAdapter.CONTRACT_VERSION`): Bot 4 must adopt these in `bot4/src`.
