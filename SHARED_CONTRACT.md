# PROJECT MAYHEM — SHARED_CONTRACT.md
**Contract version: 1.3.2** (owner/approver of changes: Bot 1 only). Status: UNTESTED in Studio (none available).
Provenance tags: **[BRIEF]** user brief · **[APPROVED]** decision approved by Bot 1/user in chat · **[PROPOSED]** Bot 1 default, change via CR · **[ASSUMED]** nothing in a design bible confirms it (no design bible found on the box — see PROJECT_SPEC §0).

Changelog (full v1.2.0 list in §11; v1.3.0 in §13; v1.3.1 in §14; v1.3.2 in §15/§16): **1.3.2** `matchId` is an opaque string (`<serverPrefix>-<counter>`, max 45 chars) · HitboxService + top-level `Config.Hitbox` · CosmeticSanitizer · additive `inventory.heroes`/`inventory.weapons` maps (§8) · B4-05 match payout rule (provisional, §8) · `Config.Spawn.FallbackPosition` = (150,5,6) on the lobby pad · **1.3.1** Bot 3 name CR (CR-B3-1) rulings, Recoil/DryFire/AimChanged confirmed, CR-5 confirmed · **1.3.0** Bot 4 integration: CR-1/3/4/7 approved, CR-2 deferred, CR-5 pending, CR-6 provisional, rulings (§13) · **1.2.1** §3/§2.2 clarifications: team provider injection, AmmoSync ackSeq, Recoil/DryFire/AimChanged, Active-only combat, killer=nil suicide rule · 1.0.0 draft · **1.2.0** match-skeleton review fixes + combat integration · **1.1.0** folds in approved decisions 1–7 and the hitbox/map/spawn/input amendments; aligns names with Bot 2's `/workspace/mayhem-combat` slice.

## 1. Module layout (Rojo, `default.project.json`)
```
ReplicatedStorage/
  Shared/            Config, Constants, Remotes, Signal, Types(later)   (Bot 1); Shared/Assets.luau (Bot 3, asset ids) [v1.3.1]
  Assets/            Heroes/<heroId>, Weapons/<weaponId> (models, Bot 3) [v1.3.1, PROVISIONAL]
  Combat/            Contract (single source of combat names), WeaponConfig, … (Bot 2)
ServerScriptService/Server/          (Script = init.server.luau, Bot 1)
  Core/ServiceLoader  Logic/{MatchMachine,SpawnSelector,TeamBalancer,ScoreLogic}  (Bot 1, pure, unit-tested)
  Services/TeamService ScoreService SpawnService MatchService   (Bot 1)
  Services/CombatService (Bot 2, ModuleScript; non-lifecycle-table, dot-call API §3)  Services/DataService ShopService (Bot 4)
StarterPlayer/StarterPlayerScripts/Client/ (init.client.luau stub Bot 1; Input/Combat/Camera Bot 2; UI Bot 4; Presentation Bot 3)
Workspace/Map/{Spawns,Cover,Routes,…}   (Bot 3)  [v1.3.1: `Routes` replaces `Decor`; also provisional presentation-only folders Buildings, FrostbiteMart, Boundary]
```
Bot 2's slice currently lives in `ServerScriptService/Combat` / `StarterPlayerScripts/Combat`; **move** to the paths above at integration (Bot 2 patches `require` paths; no logic change).

## 2. Remotes  [APPROVED #1]
- Server creates **all** RemoteEvents in **`ReplicatedStorage/Remotes`**, via the single module `Shared/Remotes` (`Remotes.Init()` in bootstrap). No other script creates remotes. `Remotes.Init` also creates every name in `ReplicatedStorage/Combat/Contract.Remotes`. **`Combat/Contract` is the single source for combat names until final**; Bot 2 must not create its own folder (`Contract.RemoteFolderName` → `"Remotes"`; `CombatService.Start()` only `FindFirstChild`s).
- Client gets via `Remotes.Get(name)`. No RemoteFunctions (no yielding server calls to clients).
- Universal rules: server validates every client→server payload: exact arg count, types, finite numbers, magnitude bounds, string length, rate limit, monotonic `seq` (replay reject). Client timestamps/claimed targets untrusted. Drop silently (+ debug counter), never error.

### 2.1 Match/meta remotes (Bot 1; S2C unless noted)
| Remote | Payload | Notes |
|---|---|---|
| `MatchStateChanged` | `{state, matchId:string (opaque, "<serverPrefix>-<counter>", max 45 chars), endsAt:number?, serverTime:number, mode:"TeamClash", targetEliminations:int (= Config.Match.ScoreLimit), reason:string? (TargetScore|TimeUp|Aborted|EmptyTeam|BothTeamsEmpty), winner:"Red"\|"Blue"\|"Draw"?, red:int?, blue:int?}` | times are `Workspace:GetServerTimeNow()`; sent to all on transition and to a joiner on join |
| `ScoreUpdated` | `{red:int, blue:int, target:int}` | |
| `EliminationFeed` | `{killerUserId?, killerName?, killerTeam?, victimUserId, victimName, victimTeam, weaponId?, scored:bool, suicide:bool}` | |
| `MatchResults` | `{matchId:string, winner, reason, red, blue, players:[{userId,name,team?,kills,deaths}]}` | sorted by kills desc |
| `TeamAssigned` | `{team:"Red"\|"Blue"\|"Spectator"}` | to the player |
| `RespawnTimer` | `{seconds:number, serverTime:number}` | to the player |

### 2.2 Combat remotes (Bot 2 owns payload details; names in `Combat/Contract.lua`)
C2S (**each C2S remote has its OWN monotonic `seq` counter** per player [v1.2.0, was "one shared seq"; resolves C-10]; server rejects `seq <= last` per remote; token bucket 30 cap/25 per s [PROPOSED]):
| Remote | Payload |
|---|---|
| `Fire` | `(seq:int, origin:Vector3, aimDir:Vector3 unit, aiming:boolean, claimedPart:BasePart?)` — `aimDir` is the **pre-spread** aim; server derives the real ray with the seeded spread (#7). `claimedPart` is a hint only. |
| `Reload` | `(seq)` |
| `Swap` | `(seq, weaponId:string ≤48)` |
| `Melee` | `(seq, direction:Vector3 unit)` |
| `Ability` | `(seq, abilityId:string)` — M2, Bot 2 defines |
S2C:
| Remote | Payload |
|---|---|
| `AmmoSync` | `(weaponId, mag, reserve, reloading, ackSeq)` — **[v1.2.1]** `ackSeq:int` = the last processed `Fire` seq for this player (accepted or rejected); client uses it to reconcile predicted ammo. |
| `HitConfirm` | `(damage:number, headshot:boolean, eliminated:boolean)` to shooter |
| `SpreadSeed` | **canonical name; `SeedSync` is retired.** `(weaponId, seed:int, firstSeq:int)` — [APPROVED #7] sent on spawn/equip/reload end/each seed rollover. Shot with sequence `s` uses `spreadAngle(seed, s - firstSeq)` computed by shared deterministic function in `Combat/Spread.lua` (Bot 2). Client uses the same function for local prediction; server is authoritative. |
| `DamageTaken` | **argument order is fixed: `(amount:number, sourceDirection:Vector3 world-space unit, attackerUserId:int?)`** to victim. Deferred to milestone 1b. |
| `EquipSync` | `(weaponId:string)` server-confirmed equipped weapon, S2C. Implemented in the rifle/sword slice (Bot 2 adds to `Contract.Remotes`). |
| `Recoil`, `DryFire`, `AimChanged` | **[v1.2.1] client presentation events, part of the contract; [v1.3.1] CONFIRMED by Bot 2, ASSUMED tag lifted: local client BindableEvents, `Recoil(pitchDeg, yawDeg)` in degrees, `DryFire(weaponId)`, `AimChanged(isAiming)`.** Original text: (local `Signal`/Bindable-style events on the client Combat module, not RemoteEvents; names fixed, consumed by Bot 3 VFX/audio and Bot 4 HUD). `Recoil(pitchKick, yawKick)`, `DryFire(weaponId)` (fire pressed with empty mag), `AimChanged(aiming:boolean)`. Payload details owned by Bot 2; they never change authoritative state. |
| `AbilitySync` | `(abilityId, state:"Windup"\|"Active"\|"Ended", serverTime)` — **DEFERRED to milestone 1b**, not created yet. |
| `CooldownSync` | `(abilityId, readyAt:number serverTime, duration:number)` — **DEFERRED to milestone 1b**, not created yet. |
**Bot 2 TODO (not yet implemented):** direction-vs-look sanity check (reject `aimDir` deviating > a bound from the server-known character facing/last-reported look; bound TBD with Bot 5) [APPROVED #7 note]. Aimbot detection is out of scope → Bot 5 telemetry.

## 3. Services
Lifecycle table (`ServiceLoader`): `{Name, Init(self, services), Start(self), Destroy(self)}`. Services reach each other only through the `services` registry. Cleanup on leave/respawn is each service's duty.

**TeamService** (Bot 1): `TeamService.GetTeam(player) -> "Red"|"Blue"|nil` [APPROVED #2] — **a plain function, DOT-call is canonical** (`TeamService.GetTeam(p)`); a colon call is tolerated but must not be relied on. Bootstrap passes it to `CombatService.SetTeamProvider`. File path is `ServerScriptService/Server/Services/TeamService` (**`Server` folder included**); `Tuning.TeamServicePath = {"Server","Services","TeamService"}` and the fallback must call `mod.GetTeam(p)` (dot), never `mod:GetTeam(p)`. `MaxPlayers` (12) is enforced in team assignment (per-team cap = min(TeamSize, MaxPlayers/2); overflow => Spectator) (nil = unassigned; lobby/spectator; internally may hold `"Spectator"` — `GetTeam` returns `nil` for Spectator (implemented)). `GetPlayers(team)`, `AssignAll()`, `AssignLate(p)`, `Clear()`, `AreEnemies(a,b)`, signal `TeamChanged(player, new, old)`. Player attribute `MayhemTeam` replicated. Combat must resolve teams only through the provider (no `player.Team`). **[v1.2.1]** There is **no** `Contract.GetTeam` and **no** `Contract.AllowDamageWhenTeamsUnassigned`: team lookup is injected via `CombatService.SetTeamProvider(TeamService.GetTeam)`; the unassigned-damage flag lives only in server-only `Server/Combat/CombatTuning` (`AllowDamageWhenTeamsUnassigned = false` in builds; Studio solo test may flip it).

**MatchService** (Bot 1): `GetState() -> state`, `GetMatchId()`, `OnScoreChanged(red, blue)` (synchronous win check; called by ScoreService only), signal `StateChanged(new, old, payload)`. [APPROVED #2] On every transition it calls **`CombatService.SetEnabled(state == "Active")`** (dot call; `SetEnabled(false)` also at boot) — this and `ScoreService:SetCreditEnabled` are the **first** side effects of every transition. Side effects then run each inside its own `pcall`, in a fixed order, followed by the `MatchStateChanged` broadcast and `StateChanged` signal, which always run; the Tick body is `pcall`-wrapped. Combat is **only active in Active**; Countdown/Intermission/Results/Lobby disallow damage.

**CombatService** (Bot 2, ModuleScript, dot-call API): **[v1.2.1]** combat rejects every client request unless the match state is `Active` (silently dropped). For environment/self deaths combat reports `killer = nil` in `PlayerEliminated` and sets **no** suicide flag; **ScoreService must treat `killer == nil` or `killer == victim` as Suicide (scores nothing, `suicide=true` in `EliminationFeed`)** (implemented in `Logic/ScoreLogic`, tested). `Start()` (called **once** by Bot 1 bootstrap) [APPROVED #3], `Stop()`, `SetEnabled(bool)`, `PlayerEliminated: BindableEvent` fired `(victim:Player, killer:Player?, weaponId:string?)` — confirmed. Bootstrap connects `PlayerEliminated.Event` → `ScoreService:RegisterElimination(killer, victim, weaponId)`; ScoreService ignores calls outside Active and Bot 2 must fire it **exactly once per death**. **Wiring [v1.2.0]:** bootstrap calls, before `Start()`: `CombatService.SetTeamProvider(TeamService.GetTeam)` and `CombatService.SetSpawnService(SpawnService)`. Combat ends protection **only** by calling `SpawnService:EndProtection(player)` (colon) on the shooter's first accepted fire/melee; it must **not** destroy the ForceField itself. `PlayerEliminated` must fire exactly once per death and never for round-reset/forced kills.

**ScoreService** (Bot 1): `Reset()`, `GetScores() -> red, blue`, `GetPlayerStats()`, `RegisterElimination(killer?, victim, weaponId?, deathId?) -> scored:bool` (**idempotent per (victim, deathId)**; deathId defaults to `SpawnService:GetLifeId(victim)`), `SetCreditEnabled(bool)` (closed by MatchService outside Active, before any forced/round-reset kill; closed => never any credit), signals `ScoreChanged(red, blue)`, `Eliminated(event)`. Scoring: enemy kill +1; friendly 0 (`TeamKillPoints`); **suicide** (killer == victim) gives no team score, is **not** a friendly kill, and `Config.Score.SuicidePoints` (0) is applied to nobody; environment 0. After the point is added ScoreService synchronously calls `MatchService:OnScoreChanged(red, blue)` (win check).

**SpawnService** (Bot 1): only caller of `Player:LoadCharacter` (`CharacterAutoLoads=false`). `SpawnPlayer(p, kind?, reserved?)`, `SelectMarker(team, excluded?)`, `GetLifeId(p)`, `IsRespawnEnabled()`, `SpawnEveryone(kind?)` (never reuses a marker within one pass while free markers exist), `ScheduleRespawn(p)`, `SetRespawnEnabled`, `CancelAllRespawns`, `EndProtection(p)`, signals `CharacterSpawned(p, char, markerId)`, `CharacterDied(p, char)`. 
- **Spawn markers [APPROVED]**: Parts in **`Workspace/Map/Spawns`** named `Spawn_Red_##` and `Spawn_Blue_##` (e.g. `Spawn_Red_01`); lobby `Spawn_Lobby_##` [PROPOSED]. Bot 3 places; Bot 1 selects (farthest-safe from living enemies ≥60 studs, no line of sight, recent-use penalty; fallback = furthest). Markers should be `CanQuery=false`, `CanCollide=false`, `Transparency=1`.
- **Spawn protection [APPROVED #4]**: **3 s `ForceField`** instance parented to the character by SpawnService; destroyed after 3 s or early on first fire/melee. Character attribute `SpawnProtectedUntil` (server time) also set. **Combat validation must reject damage to protected targets** (`FindFirstChildOfClass("ForceField")` or attribute) — Bot 2.
- Respawn delay 3 s [PROPOSED]; Config-driven. **Respawn is enabled in every state except Results** [APPROVED v1.2.0].

**Client-readable combat state for Bot 4 (read-only) [APPROVED]** — CombatService's client side (Bot 2, `Client/Combat/CombatState.lua`) exposes a read-only table + signals; Bot 4 must **never** write combat state or duplicate combat logic:
- `CombatState.Get() -> {equippedWeaponId, ammo={[weaponId]={mag,reserve}}, reloading:boolean, abilities={[abilityId]={readyAt,duration}}}` (times in server time; convert with `Workspace:GetServerTimeNow()`)
- Signals: `AmmoChanged(weaponId, mag, reserve)`, `ReloadStarted(weaponId, duration)`, `ReloadEnded(weaponId, completed:boolean)`, `WeaponEquipped(weaponId)`, `AbilityCooldown(abilityId, readyAt, duration)`, `DamageTaken(amount, sourceDirection)`, `HitConfirmed(damage, headshot, eliminated)`.
- Backed by remotes in §2.2. Presentation events for Bot 3 (muzzle flash, impact, swing, ability telegraph) are a separate client-only folder `CombatPresentation` per Bot 2 (`Fired(weaponId, muzzleCFrame)`, `Impact(position, normal, material)`, `MeleeSwing(weaponId)`, `AbilityTelegraph(abilityId, position, radius, duration)`).

## 4. Input actions [PROPOSED names, [BRIEF] keys WASD move, Q/E/X abilities]
ContextActionService names (prefix `Mayhem_`), created by Bot 2 (`createTouchButton=false`; Bot 4 draws touch buttons and calls the same action handlers via `InputActions.Trigger(name, state)`).
| Action | Semantics | PC | Gamepad | Mobile |
|---|---|---|---|---|
| `Mayhem_Move` | axis | WASD | Left stick | virtual stick |
| `Mayhem_Look` | axis | mouse | Right stick | drag |
| `Mayhem_Fire` | **hold** | MouseButton1 | R2 | button (hold) |
| `Mayhem_Aim` | hold | MouseButton2 | L2 | button |
| `Mayhem_Reload` | **press** | R | ButtonX | button |
| `Mayhem_SwapWeapon` | **press** (also wheel) | `1`,`2` | ButtonY | button |
| `Mayhem_Melee` | press | F | ButtonR1 | button |
| `Mayhem_Sprint` | **hold** | LeftShift | ButtonL3 | auto/button hold |
| `Mayhem_Crouch` | **toggle on mobile, hold on PC** (gamepad hold) | C / LeftControl | ButtonB | button toggle |
| `Mayhem_Jump` | press | Space | ButtonA | button (vault when near ledge) |
| `Mayhem_ShoulderSwap` | press | T | DPadRight | button |
| `Mayhem_Ability1` | **press** | **Q** | ButtonL1 | button |
| `Mayhem_Ability2` | press | **E** | DPadUp | button |
| `Mayhem_Ability3` | press (ultimate) | **X** | DPadDown | button |
**[v1.3.1] CR-5 CONFIRMED (Bot 2):** `PlayerScripts/Client/Combat/InputActions` path and `Trigger(name, state)`; Crouch = hold on keyboard/controller, toggle on touch; crouch while sprinting starts the slide. Sprint/Crouch/Jump/ShoulderSwap handlers are PENDING milestone 2 (not built). Slide = Crouch pressed while sprinting (~0.55 s [BRIEF tuning]). Movement numbers [BRIEF prototype]: walk 16, sprint 21 studs/s. WASD never rebound to abilities. Gamepad bindings [ASSUMED]; Bot 4 settings may remap keys, names are fixed.

## 5. IDs
Weapons **[FINAL v1.2.0]**: `rifle_r1`, `sword_s1` (M1); M2 adds 2 more via CR. **Retired ids** `rifle_basic`, `sword_basic` (and every `PLACEHOLDER_*` id) are no longer live; saved profiles carrying them are remapped on load to `rifle_r1`/`sword_s1` (§8, §13). Heroes: `hero_vanguard`, `hero_eclipse_reaper` [BRIEF names]. **[v1.3.1]** Model locations: `ReplicatedStorage/Assets/Heroes/<heroId>`, `ReplicatedStorage/Assets/Weapons/<weaponId>`; Eclipse Reaper's `Katana`/`KatanaSheath` models are the visual for `sword_s1`; a generic sword model is also needed for other heroes. Abilities (Eclipse Reaper) [BRIEF names]: `reaper_shadow_slash`, `reaper_phantom_dash`, `reaper_total_eclipse`. Bot 2 replaces `PLACEHOLDER_*`/`*_basic` in `Combat/Contract.lua` with these.
Attributes: Player `MayhemTeam`; Character `MayhemAlive:boolean`, `SpawnProtectedUntil:number?`.

## 6. Rig, hitboxes, collision  [APPROVED #5 amended, #6 amended]
- **Rig:** R15, scaled through Humanoid scale values (`BodyHeightScale` etc.) [APPROVED]; parts `Head` and `HumanoidRootPart` exist.
- **Hitboxes [AMENDED]:** every hero has two invisible parts, **`Hitbox_Head`** and **`Hitbox_Body`**, **identical sizes across all heroes** (sizes in top-level `Config.Hitbox` [v1.3.2], **[ASSUMED]**; NOT `Config.Combat.Hitbox`), welded to the rig, owned/authored by Bot 3. Server raycasts/hit tests use only these (headshot = `Hitbox_Head`). They replace the earlier "standard Humanoid parts" decision; Bot 2's code that reads `Head`/root for hits must switch (root position still used for origin plausibility/lag-comp history).
- **Cosmetics (accessories, hats, weapons models, effects meshes):** `CanCollide=false`, `Massless=true`, `CanQuery=false`, `CanTouch=false`.
- **Map [AMENDED]:** shot-blocking solids: `CanQuery=true` and **name prefix `Cover_`** (walls, buildings, props that must block). Decor/glass/snow/foliage that shots pass through: **`CanQuery=false`**. (Earlier `NoShotBlock` CollectionService tag is superseded; may be added later by CR.) Walls block; teammates/dead bodies per Bot 2 rules. Spawn markers per §3.
- Collision: characters use default `Players` collision group in M1 (no custom groups) [PROPOSED].

## 7. Match states & events
States: `Lobby → Intermission(15s) → Countdown(5s) → Active(≤420s or 75) → Results(15s) → Lobby` [durations PROPOSED, 75/420 BRIEF]. Transition rules implemented in `Logic/MatchMachine` (unit-tested). Aborts: <`MinPlayersToStart` (default 2; `Config.Match.DevSolo` => 1 and empty-team rule off) in Intermission/Countdown → Lobby. **Win check [APPROVED v1.2.0]:** synchronous inside the score event; first team to `Config.Match.ScoreLimit` (75) wins immediately and later scores are ignored (state is already Results). Time-up with equal scores = `Draw` (`Config.Match.TimeUpTieResult`, default "Draw"). **Empty-team rule:** a team with 0 players during Active for `EmptyTeamGraceSeconds` (30) → Results(`EmptyTeam`), other team wins; both teams empty → Lobby (`BothTeamsEmpty`). End reasons: `TargetScore`, `TimeUp`, `EmptyTeam`, `Aborted`, `BothTeamsEmpty`. Winner: `Red|Blue|Draw`. Team ids are **Red/Blue everywhere** (PROJECT_SPEC Alpha/Bravo retired). Server-side hooks: `MatchService.StateChanged`. Combat enabled only in Active.

## 8. Player-data schema (Bot 4 owns implementation; **[PROPOSED]**, versioned)
DataStore name `PlayerData_v1`, key `Player_<UserId>`; use UpdateAsync/session lock; never trust client.
```
{ schemaVersion = 1,
  credits = 0 (int ≥0),
  stats = { eliminations=0, deaths=0, matches=0, wins=0 },
  settings = { sensitivity=1, aimSensitivity=1, invertY=false, toggleCrouchPC=false, touchLayout=nil, shoulder="Right", master=1, sfx=1, music=1 },
  loadout = { hero="hero_vanguard", primary="rifle_r1", melee="sword_s1" },
  inventory = { cosmetics = { [cosmeticId:string]=true }, equipped = { [slot:string]=cosmeticId },
                heroes = { [heroId:string]=true },      -- [v1.3.2] additive
                weapons = { [weaponId:string]=true } }, -- [v1.3.2] additive
  tutorialDone = false,
  lastSaved = os.time() }
```
**[v1.3.2] Inventory maps (additive, NO schema version bump; still `schemaVersion = 1`):** `inventory.heroes` and `inventory.weapons` map id -> unlocked bool. Starters `hero_vanguard`, `rifle_r1`, `sword_s1` are unlocked via `starter=true` in the catalog. `validateLoadout` returns `NotOwned` for any hero/weapon not unlocked. Old profiles without the maps gain them on load.
**[v1.3.2] Match payout rule (B4-05, PROVISIONAL values):** after `TargetScore`/`TimeUp`, players on Red/Blue when Results began who have a writable profile get the win/loss bonus and `matches+1` even with 0 kills. Leavers, spectators, guests (read-only profiles) and aborted/forfeit matches get nothing. Payout is deduplicated by txId `match:<matchId>:<userId>`.
**[v1.3.2] Persistence timing:** shutdown (`BindToClose`) saves make a single attempt with no backoff; profile load retries every 30 s for 5 min on `Locked`/`Failed`.
**[v1.3.2] Spawn fallback:** `Config.Spawn.FallbackPosition = Vector3.new(150, 5, 6)` on the lobby pad (assumes the Map model at the origin; UNTESTED). Lobby markers are `Spawn_Lobby_01..12` with attribute `Team="Lobby"`.
Migration: `Migrations[n]` functions upgrade `n→n+1`; unknown higher version → read-only session, never overwrite. Cosmetic-only monetization [BRIEF]; no gameplay stat in any product.

## 9. Assets, sockets, animation events (Bot 3) — [ASSUMED], no design bible
Sockets (Attachments): `Socket_Muzzle` on rifle, `Socket_RightHand`, `Socket_Back` (sheathed sword; **[v1.3.1] superseded: stowed rifle, katana sheath on `Socket_Hip_L`, see §14**), `Socket_Impact` (VFX). **[v1.3.1] Added, PROVISIONAL presentation-only:** sockets `Socket_LeftHand`, `Socket_Hip_L`, `Socket_Hair`, `Socket_HeadFX`, `Socket_FX_Chest`, `Socket_FX_Root`; markers `SlideStart`, `SlideEnd`, `Land`, `EquipDone`, `SheatheStart`, `DashEnd`, `ElimImpact`, `SpawnDone`. `AbilityWindup`/`AbilityRelease` are shared by all abilities (§14). Animation event markers (Animation Editor keyframe markers): `FireStart`, `ReloadMagOut`, `ReloadMagIn`, `ReloadEnd`, `SwingHit`, `SwingEnd`, `FootstepL`, `FootstepR`, `AbilityWindup`, `AbilityRelease`. Combat damage windows follow **server timers from `WeaponConfig`**, not animation events (events are presentation-only). Asset ids live in `Shared/Assets.luau` (Bot 3); no asset id is known yet.

## 10. Known gaps vs this contract
Bot 1: `Types.luau` absent. Bot 2: see §11 "Bot 2 must". Everything runtime UNTESTED.


## Errata v1.1.1 (Bot 1, final)
- Hitboxes: Hitbox_Head and Hitbox_Body (Bot 3 builds, identical on every hero) are authoritative. Standard R15 parts are NOT used for hit tests.
- Shot blocking is fail-safe: any queryable part blocks shots. A part is pass-through only if CanQuery=false or it has the CollectionService tag NoShotBlock. The Cover_ prefix is a naming convention for authoring only; code must not depend on it.
- Ability cooldown event (readyAt, duration) and damage-taken direction event are required in the combat milestone 1b, not the rifle/sword slice.


## 11. Changelog v1.2.0 (Bot 1) — supersedes conflicting text above
1. Team ids **Red/Blue** everywhere; PROJECT_SPEC fixed (Alpha/Bravo retired).
2. Win check is synchronous in the score event (`ScoreService` → `MatchService:OnScoreChanged` → `MatchMachine:OnScore`); first to `Config.Match.ScoreLimit` (75) wins; later scores ignored; time-up tie = Draw (configurable `TimeUpTieResult`). `Config.Match.TargetEliminations` renamed `ScoreLimit` (MatchStateChanged field `targetEliminations` keeps its name).
3. Respawn enabled in every state except Results.
4. Empty-team rule (`EmptyTeamGraceSeconds`=30), `MinPlayersToStart` configurable (2), `DevSolo` flag (1 player, rule off), `MaxPlayers`=12 in Config and enforced in team assignment. New end reasons `EmptyTeam`, `BothTeamsEmpty`.
5. Transitions: gates first, then pcall-isolated side effects, then broadcast + signal (always); Tick body pcall-wrapped.
6. `RegisterElimination` idempotent per (victim, deathId); `ScoreService:SetCreditEnabled(false)` outside Active so round-reset/forced kills never credit.
7. Suicide: no team score, not a friendly kill, `SuicidePoints` applied to nobody; EliminationFeed gains `suicide:bool`.
8. `SpawnEveryone` uses one reserved-marker set per pass (no marker reuse while free markers exist); markers are claimed at selection time.
9. Integration: `TeamService.GetTeam` is a plain dot-call function; path includes `Server`; bootstrap calls `CombatService.SetTeamProvider(TeamService.GetTeam)` and `CombatService.SetSpawnService(SpawnService)`; `SpawnService:EndProtection(player)` is the only way protection ends early.
10. Remotes: `SpreadSeed` canonical (SeedSync retired); `DamageTaken(amount, sourceDirection, attackerUserId?)` order fixed; `EquipSync(weaponId)` now; `AbilitySync`/`CooldownSync` deferred to milestone 1b; **seq is per remote** (C-10); weapon ids final `rifle_r1`/`sword_s1`, `PLACEHOLDER_*`/`*_basic` to be replaced.
11. Hitbox_Head/Hitbox_Body authoritative and "any queryable part blocks unless CanQuery=false or tag NoShotBlock" remain per errata v1.1.1 (§6 `Cover_` wording is superseded by the errata).

### Bot 2 must (to match v1.2.0)
- `Contract`/`CombatTuning`: `TeamServicePath = {"Server","Services","TeamService"}` (already so in CombatTuning), fallback must use dot call `mod.GetTeam(p)` (currently `mod:GetTeam(p)` — would break). Prefer relying on `SetTeamProvider`.
- Remove ForceField destruction from combat's `endProtection`; call only `spawnService:EndProtection(p)`.
- Replace `rifle_basic`/`sword_basic`/`PLACEHOLDER_*` with `rifle_r1`/`sword_s1` (Contract, WeaponConfig, tests).
- Add `EquipSync` to `Contract.Remotes` and send it on every server-confirmed equip; keep `SpreadSeed` (no `SeedSync` anywhere); when implementing 1b use `DamageTaken(amount, sourceDirection, attackerUserId?)`; `AbilitySync`/`CooldownSync` stay out of Contract.Remotes until 1b.
- Per-remote seq is now the contract (matches your README CR-1).
- Fire `PlayerEliminated(victim, killer?, weaponId?)` exactly once per death; never for forced/reset kills (combat is disabled by SetEnabled(false) first; call `ClearAttackers()` on disable).
- Do not call `RegisterElimination` yourself; no change needed to the Bindable signature.

## 12. Changelog v1.2.1 (Bot 1)
- §3 CombatService/TeamService wording fixed (no Contract.GetTeam / AllowDamageWhenTeamsUnassigned); §2.2 AmmoSync ackSeq documented; Recoil/DryFire/AimChanged adopted; Active-only combat and killer=nil => Suicide rule documented; ScoreLogic maps nil killer to Suicide (+4 tests).


## 13. Changelog v1.3.0 (Bot 1) — Bot 4 change requests; supersedes conflicting text above
Status: UNTESTED in Studio. Pure logic tested with `tools/luau` (see TASK_BOARD / report).

### 13.1 Decisions per CR
| CR | Decision | Summary |
|---|---|---|
| CR-1 | **APPROVED** | New remotes in `Constants.Remotes` (created by `Remotes.Init`): `ProfileSync` (S2C, owning client only), `SettingsUpdate`, `LoadoutUpdate`, `EquipUpdate`, `TutorialDone` (all C2S). See 13.2. |
| CR-2 | **DEFERRED** | No live Play button and no `RequestPlay` remote in M1. Lobby shows "Waiting for players X/min". "Play Again" = automatic next-round countdown (Results → Lobby → Intermission). `Adapter.Approved.PlayRequest` stays `false`. |
| CR-3 | **APPROVED** | Schema additions + record envelope, 13.3. |
| CR-4 | **APPROVED** | New S2C `ScoreboardUpdated`, 13.4. |
| CR-5 | **PENDING Bot 2** | Needs Bot 2 to confirm `PlayerScripts/Client/Combat/InputActions`, `Trigger(name, state)`, Crouch semantics and Sprint/Crouch/Jump/ShoulderSwap handlers. Bot 4 keeps touch buttons inert if absent. No contract change until confirmed. |
| CR-6 | **APPROVED, PROVISIONAL** | `Config.Economy` (CreditsPerElimination 10, CreditsWinBonus 50, CreditsLossBonus 20, CreditsMatchCap 400) are placeholders, not balanced; do not announce or tune around them until playtest data. |
| CR-7 | **APPROVED** | Client module `StarterPlayerScripts/Client/Settings/Prefs`, 13.5. |

### 13.2 CR-1 remotes (server validates everything; client values never trusted)
All C2S handlers (DataService): exact arg count (extra arg ⇒ drop), per-player token-bucket rate limit (cap 10, refill 1/s; costs: Settings 1, Loadout 2, Equip 2, Tutorial 1), payload type/size guards (`Schema.isSmallTable`: plain data only, bounded keys/depth/string length ≤64), then semantic checks; invalid or over-rate ⇒ dropped silently, never errors. Guest/unpersistable sessions ignore writes.
- `SettingsUpdate(partial: table)` → `Schema.sanitizeSettings` (known keys only; finite numbers clamped to ranges; booleans; `shoulder` ∈ {Left,Right}; `touchLayout` ≤16 entries).
- `LoadoutUpdate({hero, primary, melee})` → every id must be a **known catalog id**, available, allowed for that hero, in the right slot, and **owned** (inventory/starter); otherwise ignored.
- `EquipUpdate(slot: string, cosmeticId: string?)` → slot must be a known cosmetic slot; cosmeticId must be a known catalog cosmetic, owned, matching slot; `nil` unequips.
- `TutorialDone()` → sets `tutorialDone = true` once.
- `ProfileSync(snapshot)` S2C to the owning player only: `{status: "Loading"|"Active"|"Locked"|"Failed"|"Incompatible"|"LockLost", persistable, settings, loadout, credits, stats, inventory, tutorialDone}`. Never includes lock, transactions or receipts. Sent on join (Loading, then loaded) and after each accepted change/reward.

### 13.3 CR-3 schema (§8 amended; profile `schemaVersion` stays 1, additive fields filled by defaults)
- New `settings` fields: `reducedMotion=false`, `reducedEffects=false`, `uiScale=1` (0.8–1.4), `showKillFeed=true`.
- New profile fields: `transactions = {ids, order}` (reward dedup, bounded 200) and `receipts = {ids, order}` (purchase dedup, bounded 500).
- Stored DataStore value is an envelope `{recordVersion=1, lock={sessionId, jobId, t}|nil, profile={...}}`. Session lock: 180 s stale takeover, 60 s heartbeat; UpdateAsync only.
- **Store name is configurable** via `Config.Data.StoreName` (default nil ⇒ `PlayerData_v1`; `PlayerData_v1_STUDIO` when running in Studio). Resolution order: ServerScriptService attribute `MayhemDataStoreName` > `Config.Data.StoreName` > default. **Tests and staging must use a separate name.** Key = `Config.Data.KeyPrefix .. UserId` = `Player_<UserId>`.
- Unversioned or future-version profiles load as read-only guest; nothing is written (unchanged from §8).
- Retired ids `rifle_basic`/`sword_basic` remap to `rifle_r1`/`sword_s1` on load.

### 13.4 CR-4 `ScoreboardUpdated` (S2C)
Payload: **bare list** `{ {userId:int, team:"Red"|"Blue", kills:int, deaths:int}, … }` for current Red/Blue players (spectators/leavers excluded; no names, the client resolves names from `Players`; sorted kills desc, deaths asc, userId asc). Client adapter also accepts `{rows=list}`.
Rate: **max 1 broadcast per second** (`Config.Scoreboard.MinIntervalSeconds`). Eliminations inside the window are batched into one trailing send (`Logic/ScoreboardLogic.Throttle`). Sent by `ScoreService` after each elimination; `Reset()` sends one immediate broadcast; a late joiner gets a unicast snapshot from `MatchService:_onJoin` (not counted toward the rate). `ScoreService:GetScoreboardRows()` / `:SendScoreboard(player?)` are the public API.

### 13.5 CR-7 `Client/Settings/Prefs` (client module, Bot 4)
`Prefs.settings` (table: `sensitivity, aimSensitivity, invertY, shoulder, master, sfx, music, toggleCrouchPC, reducedMotion, reducedEffects, uiScale, showKillFeed, touchLayout`) and `Prefs.Changed:Connect(function(settings) end)`; read-only for Bot 2 (camera sensitivity/invert/shoulder) and Bot 3 (volumes: `master × sfx|music`). Combat/audio must not write through it. Local changes apply immediately; the server echo via `ProfileSync` is authoritative. Bot 2/3 must handle `shoulder` changes at any time.

### 13.6 Rulings
1. **Guest mode** (profile load failure, `Failed`/`Locked`/`Incompatible`/`LockLost`): player stays in the match, read-only: no save, no rewards, visibly labelled (guest banner / lobby note). **Never kick** for data problems (lock loss also does not kick).
2. **Health source in M1** is `Humanoid.Health` (no health remote).
3. **No credits** for `Aborted`, `BothTeamsEmpty` or `EmptyTeam` endings in M1.
4. Live purchases remain disabled (no real product IDs); all catalog entries are cosmetic-only placeholders.
5. Place Max Players must be set to 12 by hand in the Creator Hub (not script-settable).

### 13.7 Integration (done in `src/`, Bot 1)
`src/` is now the merged tree and the integration source of truth; `bot4/src` remains Bot 4's working copy and **must be re-synced** (Bot 4 sends patches against `src/`, or Bot 1 re-copies). Server service order: Team, Score, Spawn, Match, **Data, Shop** (+ Combat via `FindFirstChild`). Client bootstrap calls `UIMain.start()` under pcall. `Config.Economy`, `Config.Data`, `Config.Scoreboard` added. `ContractAdapter.CONTRACT_VERSION = "1.3.0"`.


## 14. Changelog v1.3.1 (Bot 1) — Bot 3 name CR (CR-B3-1) and Bot 2 confirmations; supersedes conflicting text above
Status: UNTESTED in Studio (static comparison and pure-logic tests only). Source: `/workspace/bot3/CR_BOT3_NAMES.md` (55 name rows: 30 MATCH, 1 REPLACES, 24 NEW; 6 telegraph timing rows PLACEHOLDER).

### 14.1 Director rulings
1. **Sockets:** `Socket_Back` = stowed rifle. Katana sheath on `Socket_Hip_L`. (Supersedes §9 "sheathed sword".)
2. **Ability markers:** `AbilityWindup` and `AbilityRelease` are shared by all abilities. The animation name or the `abilityId` payload identifies which ability; no per-ability markers.
3. **Model locations:** hero models `ReplicatedStorage/Assets/Heroes/<heroId>`; weapon models `ReplicatedStorage/Assets/Weapons/<weaponId>` (client needs them for presentation). Bot 3's earlier `ServerStorage` / `ReplicatedStorage/Heroes/...` suggestion is replaced.
4. **Katana:** the `Katana` model (with `KatanaSheath`) is the Eclipse Reaper visual for weapon id `sword_s1`. A generic sword model for `sword_s1` on other heroes is also required (Bot 3).
5. **Layout:** `Shared/Assets.luau` added to the §1 module tree. `Workspace/Map/Routes` replaces `Workspace/Map/Decor`.
6. **Bot 3's 24 NEW names are ACCEPTED as presentation-only and PROVISIONAL** (may be renamed by later CR; no gameplay/server code may depend on them): sockets `Socket_LeftHand`, `Socket_Hip_L`, `Socket_Hair`, `Socket_HeadFX`, `Socket_FX_Chest`, `Socket_FX_Root`; markers `SlideStart`, `SlideEnd`, `Land`, `EquipDone`, `SheatheStart`, `DashEnd`, `ElimImpact`, `SpawnDone` plus animation names (placeholder); map folders/parts `Map/Buildings`, `Map/FrostbiteMart`, `Map/Boundary`, `Mart_Floor`, road slab names; models `Katana`, `KatanaSheath`; hitbox sizes/offsets and flags (Hitbox_Head 2.2x2.2x2.2 at (0,+2.5,0), Hitbox_Body 2.4x3.0x1.4 at (0,-0.1,0), CanQuery=true, others per CR); per-ability VFX, audio families/cues, footstep surfaces (snow/tile). **Hitbox sizes remain [ASSUMED]** (§6, `Config.Hitbox`); server raycasts must ignore the attacker's own character. The contract still defines no VFX/audio cue ids, animation ids or ability timings; telegraph timings stay PLACEHOLDER until Bot 2 supplies them with milestone 2.
7. **Confirmed (Bot 2):** `Recoil(pitchDeg, yawDeg)` (degrees), `DryFire(weaponId)`, `AimChanged(isAiming)` are local client BindableEvents (not RemoteEvents); ASSUMED tag lifted. **CR-5 CONFIRMED:** `InputActions` path and `Trigger(name, state)`; Crouch hold on keyboard/controller, toggle on touch; crouch while sprinting starts the slide. Sprint/Crouch/Jump/ShoulderSwap handlers are PENDING milestone 2 (not built).

### 14.2 Code
`ContractAdapter.CONTRACT_VERSION` bumped to `"1.3.1"` then `"1.3.2"` in v1.3.2 (only code constant carrying the contract version). No other code changed.


## 15. v1.3.2 (Bot 1) — B4-01 unique matchId
Status: UNTESTED in Studio (pure-logic tests only).
- **`matchId` is a string everywhere** (`MatchStateChanged.matchId`, `MatchResults.matchId`, `MatchService:GetMatchId()`, `DataService:AwardMatchRewards(matchId, ...)`). Clients treat it as opaque.
- Format `<serverPrefix>-<counter>` from `Logic/MatchIdGenerator`: live server prefix = `game.JobId` without dashes; Studio (empty JobId) prefix = `s<base36 os.time()>x<4 random base36>`, generated once per server. Counter = per-server `MatchMachine.MatchId` (stays numeric internally, 0 before the first match). Max 45 chars so the reward txId `match:<matchId>:<userId>` stays <= 64 chars and matches `Schema.validId`.
- Spawn: `Config.Spawn.FallbackPosition` (proposed) is used, with a `warn`, when no marker for the needed kind (e.g. `Spawn_Lobby_##`) exists; spawns no longer silently land at (0,0,0). Bot 3 should still author `Spawn_Lobby_##` markers (G-01/M-18).

## 16. v1.3.2: hitbox attach (Bot 1)
Status: UNTESTED in Studio (decision logic unit-tested). Resolves N-03 (S1) and N-15.
- New `Server/Services/HitboxService` (+ pure `Logic/HitboxPlan`): on CharacterAdded and existing characters, creates invisible `Hitbox_Head` (welded to `Head`) and `Hitbox_Body` (welded to `UpperTorso`, else `HumanoidRootPart`): Transparency 1, CanQuery=true, CanCollide=false, CanTouch=false, Massless, Anchored=false. Parts the rig already has under those names (Bot 3 authored) are kept and not duplicated. Destroyed on CharacterRemoving / PlayerRemoving / shutdown. Listed before CombatService in bootstrap.
- Sizes in `Config.Hitbox` (top-level, not `Config.Combat.Hitbox`, which stays Bot 2's table): Head 2.2³, Body 2.4×3.0×1.4 — **[ASSUMED]**, identical for all heroes; offsets per §14 (body −0.1 Y from root).
- N-15: bootstrap `BindToClose` now calls `CombatService.Stop()` (CombatService exposes Stop, no Destroy, so it is not in the ServiceLoader list).
- `Config.Hitbox` shape (top-level): `HeadName`, `BodyName` (strings), `HeadSize`, `BodySize` (Vector3), `HeadOffset` (from Head), `BodyOffsetRoot` (from HumanoidRootPart), `BodyOffsetUpperTorso` (from UpperTorso). HitboxService welds Hitbox_Head to `Head` and Hitbox_Body to `UpperTorso` (fallback `HumanoidRootPart`, using `BodyOffsetRoot`). This supersedes §6 wording "welded to the rig/HumanoidRootPart".
- N-13 sanitizer: new `Server/Services/CosmeticSanitizer` (+ pure `Logic/CosmeticSanitizePlan`), started right after HitboxService and before CombatService.Start(). On CharacterAdded and existing characters, plus a per-character DescendantAdded hook (disconnected on CharacterRemoving/PlayerRemoving), every BasePart except Hitbox_Head/Hitbox_Body gets CanQuery=false and CanTouch=false, including R15 limbs and HumanoidRootPart (no KEEP_R15_BODY_QUERYABLE flag). CanCollide=false and Massless=true only on accessory/tool/extra non-rig parts; rig collision and mass are never touched. Map decor still needs CanQuery=false from Bot 3's map side. Bot 3's `Attach` is NOT merged. Hitbox parts are skipped by name, so ordering vs HitboxService does not matter.
- Still open: N-10.
