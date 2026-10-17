# Access Audit — PROJECT MAYHEM research (Bot 6)
Date: 2026-10-17. No sign-in used. Read-only.

| Platform | Status | Evidence (exact) |
|---|---|---|
| X (x connector, public reads) | ACCESSIBLE | search_posts_all "Roblox shooter mobile controls" returned 1 post (x.com/iFrankayy/status/2109978426518196463, 2026-10-13). Tool footer: "X reads left for this user: 29 of 30 this minute (resets 2026-10-17T14:52:00Z), 639 of 1000 today (resets 2026-10-18T00:00:00Z)". After a 2nd search: 28 of 30 this minute, 638 of 1000 today. Recent-search results were mostly a promo account (@DropzoneZombies) = low signal. |
| Reddit | PARTIAL | WebSearch returns full Reddit post text, scores, comment counts, dates, top comments (r/roblox_arsenal, r/PhightingRoblox, r/deadline_roblox, etc.). Direct WebFetch of reddit.com post and r/RobloxDevs/new.json timed out; r/RobloxDevs and r/roblox not directly reached; no live subreddit listing/search. Subreddit-specific coverage depends on search index. |
| Roblox DevForum | ACCESSIBLE | WebFetch of devforum.roblox.com/latest.json and /search.json?q=... and a topic .json returned full data (titles, dates, views, likes, post bodies). Search returned only 1 hit for "shooter mobile after:2026-09-17". |
| YouTube | PARTIAL | Direct results-page fetch returned only page JS/no results (BLOCKED for search pages). WebSearch surfaced one video with metadata (title, channel, views, likes, publish date, description) — no transcript or comments retrieved. |
| TikTok | PARTIAL (weak) | WebSearch surfaced one public video page (2023, tiktok.com/@mostepicboyeverever/video/7254904185127275781): caption, date, counts shown but login wall, comments not readable. Nothing in last 30 days found. |
| Instagram | BLOCKED | WebFetch instagram.com/explore/tags/roblox/ -> 403 Forbidden. No search hits tried beyond that. |
| vidIQ / TikTok MCP tools | NOT AVAILABLE | My dynamic tool catalog regex search for vidiq|tiktok|instagram|plugin returned zero matches. Namespaces present: user-Gmail, user-X, user-Read-ai, cursor-github, cursor-origin, x. |
| GetMcpServerStatus / SearchPlugins | NOT TESTED | These tools are not exposed to this subagent; parent must run them for "vidIQ"/"TikTok". Not claimed either way. |

Credit balances: only the X read quota above was returned by a tool. No other balances seen.
