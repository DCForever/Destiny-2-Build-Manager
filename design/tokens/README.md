Color, length, number, and string tokens for Neon Network / New UI.

**Single source of truth for the Windows New UI** (Daniel Dec 17 /
FEAT-20261224-037). Flutter `NewUiTokens` must mirror the values here;
`flutter/apps/windows_host/test/new_ui_tokens_elyx_ssot_test.dart` parses these
files at test time and fails on drift. Legacy Neutral palettes stay in
`flutter/packages/ui_tokens` and are intentionally separate.

One value type per file. Context-free color values are the New UI **dark**
board (panels `#0e141b` / `#161e28`, signal cyan `#4cc9e0`, gold 100+ tier).
Cool-technical **light** overrides live under `@context(appearance=light)` in
`colors.light.elyx` (including light cyan `#006d7e`). `elyx.json` sets
`baseAppearance: "dark"`.

`strings.elyx` holds real Destiny 2 Warlock library copy for design surfaces
(no Bungie tokens, secrets, or private share links).
