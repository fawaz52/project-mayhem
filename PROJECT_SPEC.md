# PROJECT MAYHEM — PROJECT_SPEC.md (v0.1, owner: Bot 1)

Provenance legend used in all docs: **[BRIEF]** = stated by the user/Bot 1 task brief; **[PROPOSED]** = default invented by Bot 1, free to change via change request; **[DESIGN]** = from a design bible (none found yet).

## 0. Audit of attachments (honest)
Searched `/workspace`, `/home/box`, `/cursor/stores/user`, and the whole filesystem for `*.rbxl/rbxlx/rbxm/lua/luau/md/pdf/docx/zip/json`. **No PROJECT MAYHEM project file, place file, source code or design bible exists on the box.** `/cursor/stores/user` is empty. The only unrelated project is `/workspace/xsignal` (not part of this game). Therefore: no value in these docs is [DESIGN]. When the user uploads the design bible, Bot 1 reconciles every [PROPOSED] value against it and bumps contract version.
Nothing has been run in Roblox Studio (not available). Everything runtime is UNTESTED.

## 1. Product [BRIEF]
Original Roblox 6v6 third-person arcade hero shooter. Small cartoon heroes. Hero: **Eclipse Reaper**. Map: **Snowday Suburb** with **Frostbite Mart**. Input: PC, mobile, controller. Monetization: cosmetic-only (no pay-to-win; no gameplay-affecting purchases).

## 2. Milestones
### M1 — Graybox Team Clash (current)
Scope: one graybox Snowday Suburb map (3 routes, flanks, protected spawns, Frostbite Mart with 2 entrances), **one rifle, one sword**, one generic hero body (no abilities), Team Clash, **first team to 75 eliminations or 7 minutes** [BRIEF]; match states Lobby→Intermission→Countdown→Active→Results; respawns; basic HUD (health, ammo, score, timer, results).
Acceptance (all must be PASS or explicitly NOT TESTED with reason, per Bot 5 matrix):
1. Server boots without errors; remotes created; no client can fire server-only logic.
2. 2+ players: Lobby→Intermission→Countdown→Active happens automatically; teams balanced (≤6/team).
3. Rifle: aim/fire/reload/ammo; server validates ammo, cadence, range, LOS; forged damage and spam yield no damage.
4. Sword: melee range check server-side; no repeated damage per swing.
5. Enemy elimination increments team score by 1; friendly/environment kills don't; match ends at 75 or 7:00; draw handled.
6. Respawn after 3 s [PROPOSED] on a marker ≥60 studs from living enemies and not in sight [PROPOSED]; 2 s spawn protection [PROPOSED].
7. Results screen shows winner, scores, per-player K/D; returns to lobby.
8. Leave/rejoin mid-match leaves no stale state (no errors, respawn timers cancelled).
9. Perf: 60 FPS supported PC/phones, 30 FPS weak devices [numbers from Bot 5 brief; to be measured, no measurement yet].
### M2 — Heroes, weapons, 12-player match
2 heroes (Vanguard + Eclipse Reaper: Shadow Slash, Phantom Dash, telegraphed counterable Total Eclipse), 4 weapons, full 6v6 (12 players), hero/loadout select, ability HUD, movement kit (sprint 21 / walk 16 studs/s, slide ~0.55 s, crouch, vault) — movement numbers are [BRIEF] "prototype tuning".
### M3 — Persistence & cosmetic commerce
DataStore profile (schema §7 of contract), Credits earned from play, cosmetic inventory, cosmetic shop. Purchase UI disabled until real product IDs exist. No gameplay-affecting items.
### Backlog (not scheduled)
Additional modes, ranked, extra maps, more heroes, party/friends queue, spectator.

## 3. Gameplay rules (Team Clash)
- Teams `Red`/`Blue` [APPROVED ids, everywhere]; max 6 each; `MaxPlayers` 12 enforced in team assignment (Config.Match.MaxPlayers); overflow spectates in lobby.
- Score: +1 team point per enemy elimination. Friendly fire / suicide / environment: 0 (suicide is not a friendly kill; `Config.Score.SuicidePoints`=0 is applied to nobody). Eliminations are idempotent per (victim, deathId); round-reset/forced kills never award credit.
- Win [APPROVED]: first team to reach `Config.Match.ScoreLimit` (75) wins immediately (checked synchronously in the score event; later scores ignored); else higher score at 7:00; equal at time-up => Draw (`Config.Match.TimeUpTieResult`). Empty-team rule: a team with 0 players during Active for `EmptyTeamGraceSeconds` (30) forfeits, other team wins; both teams empty => back to Lobby.
- Only server decides damage/eliminations (Bot 2's CombatService → `ScoreService:RegisterElimination`).
- Respawns are enabled in every state except Results (players dying in Lobby/Intermission/Countdown respawn). Countdown (5 s) and Intermission (15 s) are [PROPOSED].
- Late join during Countdown/Active: placed on smaller team, spawns immediately.
- Fewer than `MinPlayersToStart` (default 2; `Config.Match.DevSolo` allows 1 and disables the empty-team rule, dev only) aborts pre-match states back to Lobby.

## 4. Quality gates
Server-authoritative combat; all remotes validated (types, finite numbers, sizes, rate, replay); cleanup on death/respawn/leave; Config-driven balance; no copyrighted assets; cosmetic ≠ hitbox.
Bot 5 reports PASS/FAIL/NOT TESTED separately; nothing is "release ready" with untested material checks.

## 5. Open questions for the user
1. Upload the design bible and any existing project (.rbxl/.rbxlx/Rojo repo).
2. Confirm team names/colours, minimum players for live, respawn delay.
3. Is Rojo + Studio available to anyone for runtime testing? (None on the box.)
