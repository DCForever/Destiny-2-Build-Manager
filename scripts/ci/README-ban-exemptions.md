# Credential-ban exemptions

Control file: [`credential-ban-exemptions.json`](./credential-ban-exemptions.json)
(exact-path skip from `/credential/i` — do not rename docs to include `credential`).

Loaded by `check-new-ui-guards-lib.mjs` (see that file’s header).

This doc lives at `scripts/ci/README-ban-exemptions.md` so its path does **not**
match `CREDENTIAL_BAN_RES` (`/credential/i`). Do not move it to a
`*credential*` filename.

## When an exemption applies

| Event (`GITHUB_EVENT_NAME`) | Path | Blob (`git rev-parse HEAD:<path>`) | `pr` fields |
| --- | --- | --- | --- |
| `pull_request` / `pull_request_target` | exact match required | exact match required | every entry `pr` and top-level `pr` (when `files` non-empty) must equal the current PR |
| `push` / `workflow_dispatch` | exact match required | exact match required | **not** required (there is no PR on main) |
| unset / unknown | — | — | full ban (fail closed) |

Always fail closed (never exempt):

- empty / whitespace `reason`
- duplicate paths in `files`
- deleted banned paths
- rename-from (old) banned paths
- AUTH_SYMBOL hits in added **or** removed diff lines
- stale blob (content changed since the pin)
- missing / malformed control file

## Why push skips `pr`

After an exempted change merges, the push-to-main CI run has no PR number.
Requiring `pr` there would turn size · risk red on main for every listed path.
Blob pin is enough: content cannot change without changing the blob, so a
stale entry still fails.
