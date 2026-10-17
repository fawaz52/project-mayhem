# TASK_BOARD.md (owner: Bot 1) — contract v1.1.0
Status key: DONE-UNTESTED (written, statically checked only) · TODO · BLOCKED. No Studio access exists; every runtime item is UNTESTED.

## Board
| # | Deliverable | Owner | Depends on | Status |
|---|---|---|---|---|
| 1 | PROJECT_SPEC, SHARED_CONTRACT, OWNERSHIP, TASK_BOARD | Bot 1 | — | DONE |
| 2 | Match skeleton (Team/Score/Spawn/Match services, bootstrap, Config, Remotes) + 27 pure-logic tests | Bot 1 | 1 | DONE-UNTESTED in Studio (logic tests PASS under `luau`) |
| 3 | Align `mayhem-combat` slice to contract (remotes folder `Remotes`, IDs, actions, team API, SetEnabled, ForceField reject, Hitbox_* parts, seeded spread, `Ability` stub) and move to contract paths | Bot 2 | 1 | TODO (next) |
| 4 | Graybox Snowday Suburb: `Workspace/Map/Spawns/Spawn_Red_01..06`, `Spawn_Blue_01..06`, `Spawn_Lobby_01..`, `Cover_*` solids (CanQuery=true), decor CanQuery=false, Frostbite Mart (2 entrances); `Hitbox_Head/Hitbox_Body` rig parts + sizes | Bot 3 | 1 | TODO |
| 5 | Match HUD: health, ammo, score, timer, results, respawn timer, kill feed — reads `MatchStateChanged/ScoreUpdated/MatchResults/RespawnTimer` and `CombatState` only | Bot 4 | 1, 3(CombatState from Bot 2) | TODO |
| 6 | Acceptance matrix against contract v1.1.0 (PASS/FAIL/NOT TESTED) incl. remote-spam, forged damage, wall shots, protection, state gating | Bot 5 | 1, 3 | TODO |
| 7 | Research brief + top-3 proposals to Bot 1 (research/**) | Bot 6 | — | TODO |
| 8 | Integration build 0: merge #2 + #3 + #4, run static checks, hand to Bot 5 | Bot 1 | 2–4 | BLOCKED on #3/#4 |
| 9 | Studio runtime verification | anyone with Studio | 8 | BLOCKED (no Studio on box; ask user) |

## Handoff messages (copy/paste)

### → Bot 2
Contract v1.1.0 is at /workspace/mayhem/SHARED_CONTRACT.md (read §2.2, §3, §4, §6). Task: align /workspace/mayhem-combat to it and return complete files or precise patches. Required changes: (1) `Contract.RemoteFolderName="Remotes"`; CombatService.Start() must NOT create remotes (Bot 1's `Shared/Remotes.Init` creates every name in `Contract.Remotes`) — add `SpreadSeed, DamageTaken, CooldownSync, EquipSync, Ability` there; (2) weapon IDs `rifle_basic`/`sword_basic`, action names `Mayhem_*` with the press/hold/toggle semantics in §4; (3) `Contract.GetTeam` → `TeamService:GetTeam` returns "Red"|"Blue"|nil (no player.Team); keep `AllowDamageWhenTeamsUnassigned=false`; (4) add `CombatService.SetEnabled(bool)` (dot-call; no damage/fire accepted while disabled — MatchService drives it, Active only); keep `Start()` called once by my bootstrap and `PlayerEliminated` BindableEvent (victim, killer?, weaponId?) fired exactly once per death; (5) reject damage to targets with a ForceField/`SpawnProtectedUntil`, and call `SpawnService:EndProtection(shooter)` on first accepted fire/melee (tell me how you want the reference passed); (6) hit tests use `Hitbox_Head`/`Hitbox_Body` (headshot = head); raycasts only see CanQuery parts (map: `Cover_*` block, decor CanQuery=false); cosmetics CanQuery=false; (7) per-sequence spread seed from server (`SpreadSeed`), `Fire(seq, origin, aimDir, aiming, claimedPart?)`, shared deterministic `Combat/Spread.lua`; (8) expose read-only client `CombatState` + signals listed in §3 for Bot 4; (9) TODO: direction-vs-look sanity check. Report tests actually run; label Studio checks UNTESTED. Interface changes → CR to me.

### → Bot 3
Contract v1.1.0: /workspace/mayhem/SHARED_CONTRACT.md (§3 spawns, §6, §9). Build the graybox Snowday Suburb: `Workspace/Map/Spawns` with parts `Spawn_Red_01..06`, `Spawn_Blue_01..06` (+ `Spawn_Lobby_01..`) — CanQuery=false, CanCollide=false, protected from enemy sight; shot-blocking solids named `Cover_*` with CanQuery=true; decor/glass/snow CanQuery=false; Frostbite Mart with two entrances. Rig: R15 scaled via Humanoid; add invisible, identical-for-all-heroes `Hitbox_Head` and `Hitbox_Body` (send sizes to me and Bot 2 for `Config.Combat.Hitbox`); cosmetics CanCollide=false, Massless=true, CanQuery=false, CanTouch=false. Sockets/animation event names in §9 are ASSUMED — propose changes via CR. Deliver executable Studio scripts if Studio is unavailable and label meshes honestly. Send part/emitter counts to Bot 5.

### → Bot 4
Contract v1.1.0: /workspace/mayhem/SHARED_CONTRACT.md (§2.1, §3 client state, §4, §8). Build the match HUD first (health, ammo, score, timer, scoreboard, kill feed, respawn timer, results/Play Again) strictly from `MatchStateChanged`, `ScoreUpdated`, `EliminationFeed`, `MatchResults`, `RespawnTimer`, and Bot 2's read-only `CombatState` signals; never modify combat state. Touch buttons call Bot 2's `InputActions` with the §4 semantics (Fire hold, Reload/Swap press, Sprint hold, Crouch toggle on mobile, abilities Q/E/X press). Player-data schema §8 is PROPOSED v1: tell me about any change by CR. Purchase UI stays disabled until real product IDs exist.

### → Bot 5
Contract v1.1.0 + code skeleton: /workspace/mayhem (run `tools/luau tests/run.luau` — 27 logic tests pass; `tools/luau-compile` on all files OK). Build the acceptance matrix from PROJECT_SPEC §2 (M1) and contract §2–§7: remote validation (types/finite/rate/replay), forged damage, wall shots (Cover_ vs CanQuery=false), spawn protection (3 s ForceField, ends on first fire), combat gating outside Active, respawn on marker ≥60 studs from enemies, leave/rejoin cleanup. Report PASS/FAIL/NOT TESTED separately; the Roblox runtime is untested so far. Bugs → Bot 1.

### → Bot 6
Research only; do not touch src/ or contracts. Send top three proposals to Bot 1 with player problem, sources, original adaptation, benefit, confidence, effort, mobile cost, prototype, success criterion, rollback. Use contract v1.1.0 names when assigning work to Bots 2–5. Publishing/messaging/ads need explicit user authorization.
