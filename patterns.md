# patterns.md — PROJECT MAYHEM research (Bot 6), 2026-10-17
Source IDs refer to sources.md (#1-8 run 1, #9-50 run 2). Bar: 3 independent creators on the SAME platform for the same theme. "In-window" = since 2026-09-17. Counts are independent accounts I actually read; same-thread commenters counted but flagged. Everything is observation of public posts, no video watched, impressions are tiny (mostly <500), so this is directional, not representative. Biggest bias: nearly all Roblox hero-shooter evidence is Phighting and Rivals players.

## Counts by theme and platform
| Theme | X (in-window) | Reddit | DevForum | YouTube | TikTok | Bar met? |
|---|---|---|---|---|---|---|
| Spawn camping / protection | 6 complain (#9-14), 1 dismisses (#15) | 3 (#1 in-window; #8/#44 older) | 3 voices, all older (#6, #29) | 0 | 0 | X: MET (in-window). Reddit: met only with 2 older. DevForum: older only. Cross-platform: supported, but no video evidence |
| Mobile controls / aim assist / autoshoot | 3 on assist (#16-18) + 3 general mobile-controls complaints (#2,#20, plus unlisted nandodraws1964 on a tank game) | 6 posters (#7, #37-41), only #37 possibly recent, date unknown | 0 hits (search empty) | 0 | 0 | X: MET but low volume (0-28 impr). Reddit: met, mostly OLDER. Else TENTATIVE |
| Onboarding / tutorials | 1 (#21) | 1 (#43, 2024) | 3+ (#32, #33, docs #34; all older, one 2019) | 0 | 0 | NOT MET in-window. DevForum met on older data only. TENTATIVE |
| Readable abilities / telegraphs / counterplay | 3 on ult commitment/dodge (#25-27); none on visual readability itself | 1 thread (#42, plus 5 same-thread commenters, split) | 2 (#5 akpkyy, ryanatelate; one thread) | 0 | 0 | NOT MET for readability; X met only for "ult counterplay is a valued/punishing moment" (indirect). TENTATIVE |
| Low-end / mobile performance | 3 anecdotes (#3, #20, #21, #22 = 4, device never named) | 2 (#45, #46; self-reported) | 2 (#35, #36; dev tooling) | 0 | 0 | X: met but anecdotal, no device data. Others not met. TENTATIVE |
| Third-person aim fairness | 1 (#28) | 0 searched hits | 2 in one thread (#5) + official note (#30) | 0 | 0 | NOT MET. TENTATIVE (single thread) |
| Enjoyment: team moments, ability combos | 5+ (#22-24, #HADALOSS, #sanitycl, #Aste_ria_Ast); all Phighting | 2 titles only (#50, unread) | 0 | 2 titles only (#47-48) | 0 | X: MET (single-game bias). Others NOT MET |

TikTok: only generic "discover" topic pages from search (settings/aim guides); no identifiable creators, so 0. Instagram blocked. YouTube: 2 creators, titles only.

## Proposal 1 — obstructed-shot muzzle-raycast feedback: TENTATIVE (unchanged)
Supports: #5 (shooter can't see being aimed at; suggests muzzle raycast / tilt / indicator; ryanatelate says a physical reference solves "zero opportunity to shoot back"). #42 (new player shot "without realizing", no cue). #44 (players already value a "see shot location" feature to find campers: shot-origin visibility is useful). 
Weakens: only one DevForum thread asks for this; OP says camera-center must remain priority. No player post (X/Reddit/YT) asks about obstructed shots specifically. #42 replies say HP bar and hit feedback exist and clutter is "part of the game".
Contradicts: nothing direct. #30 (~40-50 ms remote desync, mispredicts normal) is a reason to prototype carefully: client-side obstruction indicators may disagree with server.
Verdict: build a cheap prototype behind a flag with a success criterion (e.g. fewer "shot through cover" complaints in internal playtests) and a rollback; the evidence justifies a test, not a commitment.

## Proposal 2 — safer spawn exits: best supported, still caveated
Supports: 6 X creators in-window (#9-14), 1 Reddit in-window (#1: even balanced comps get camped), older Reddit #8 (map-forced camping), #44 (spawn-protection border baiting; protection exists but exit still dangerous), DevForum #6 (cramped linear map -> basecamp; multiple flanks, spread spawns, cover that obscures). #9 blames mode + maps, not just players.
Weakens: #1 poster says spawn immunity favors the camped team and losers should adapt comp; #29 says infinite/unarmed forcefield doesn't stop weapon-equipped players being farmed and long protection invites abuse (hiding in protection).
Contradicts: #15 (camping is normal in PvP). Treat as minority view; a design that makes camping unrewarding rather than forbidden fits both.
Verdict: bar met on X in-window; Reddit/DevForum only with older items. Mostly Phighting/Rivals, which have different spawn designs than a 6v6 map. Reasonable for design work (spread exits, cover that obscures the exit, brief protection that ends on firing, optional alternate spawns). Do not claim magnitude.

## Proposal 3 — mobile fire/aim clarity: supported on clarity, divided on assist strength
Supports: Reddit #7, #38 (can't aim while firing / find fire button), #40 (didn't know autoshoot was on), #39 (hold-fire vs release-fire proposal), X #2 (dev still tuning mobile HUD clarity).
Weakens/contradicts: assists are polarising: #16-18, #37, #41 want less/none or segregation; #37, #40 say one-handed/thumb-limited players depend on it; #38 says neither should get it. #19 (Rivals "removing" assists) is from a parody-labelled account and conflicts with a wiki-based search summary: do not cite. So the data supports clear, visible, configurable options (indicator when auto-fire is active, settings outside match, tuned per hero) rather than a stance on assist strength. Reddit evidence skews older and Arsenal/Jailbreak/Rivals; no hero-shooter ability-button data. Cosmetic-only fairness matters here: assist must be a rule, not a purchase.

## Other notes
- Onboarding: #32 (self-reported) suggests in-match contextual teaching over a solo teleport; #43 shows players learn from forums. Tentative; matches Roblox docs (#34). 
- Perf: no device-tagged evidence beyond #45 (self-reported). Mass-effect lag (#22) and Terrain shadows (#35) are the only concrete hooks; Bot 5 should measure rather than rely on this.
- Enjoyment: ult dodges, penta/quad kills, whole-server ults, clutch duos and medkit moments recur. Ult miss punishment (#25) and "unfun on both ends" (#26) suggest counterplay clarity matters.
