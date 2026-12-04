# Risk tiers and lanes

Read by `review-loop` before every dispatch to select the risk tier, Round 1 models, and confirm model.

Fetch the base as the Fetching the base section of `../full-send/boundary.md` says.
Resolve the tier from every file the change ships: whatever differs from `origin/<base>`, committed or not, plus untracked files that belong to it.
A rename counts as both its old and its new path.
Count changed code lines as added plus deleted lines in `git diff --numstat "origin/$base...HEAD"` across files that are not docs, prose, non-CI config, lockfiles, generated snapshots, or binary files (excluding `*.md`, `*.txt`, `*.lock`, `*-lock.*`, `*.snap`).
`light-paths`, `security-paths`, and `formal-paths` in `.full-send/config.md` on `origin/<base>` hold comma-separated globs over repository-relative paths, with `**` crossing directories.
A change that touches `.full-send/config.md` or `.ship/config.md` is never Small / light.

## Tiers

Take the first tier that matches:

1. **High-risk**: any changed file matches `security-paths`, `formal-paths`, or the built-in sensitive globs (`**/*.tla`, `formal/**`, `.github/workflows/**`, `.full-send/**`, `.ship/**`, `**/migrations/**`, `**/*.sql`, `**/*auth*`, `**/*auth*/**`, `**/*perm*`, `**/*perm*/**`, `**/*crypto*`, `**/*crypto*/**`, `**/*.sh`), OR the change is a one-way door (destructive data change, schema or persistence migration, or breaking public contract), OR it changes more than 300 code lines.
   - Round 1 models: `fable` (medium) and `astra` (medium) in parallel.
   - Include these security brief rules word for word:
     - Report only vulnerabilities this diff adds, or a guard it adds that a caller can still go around, each with a concrete path from input an attacker controls, or data an attacker can read, to the harm.
     - Cover injection (SQL, shell, template, prompt), auth and authorization bypass, path traversal, SSRF, secret or personal data exposure, eval or unsafe deserialization, XSS, weak crypto or randomness, permissive CORS or headers, and dependency changes.
     - Before reporting a finding, look for the guard, validation, or framework default that already blocks it, and report it only when none does.
     - Report any way to exceed a usage quota or skip a charge, but not denial of service, resource exhaustion, log spoofing, theoretical races, or open redirects.
     - For server code, including TypeScript backend functions such as Convex queries and mutations, a guard counts only when every path an attacker can use to reach that code runs it.
2. **Small / light**: every changed file matches `light-paths`, OR the diff touches only docs, prose, or non-CI config, OR it changes 40 or fewer code lines.
   - Round 1 model: `sol` (medium).
   - Set `light-lane: true` in the run section only when every changed file matches `light-paths` and at least one review bot is present (never for a small code diff outside `light-paths`), so `land` adds `# review-gate: light lane` only for true `light-paths` changes.
3. **Standard**: everything else.
   - Round 1 model: `astra` (medium).

High-risk outranks all other tiers.
No tier skips `verify`, `drive` (when behavior changes), the bots, or the merge gate.

## Confirm model (Round 2+ and post-push fixes)

Confirm rounds run only after a confirmed `critical`, `major`, or `human`-triggered code fix (or after resolving base-update conflicts).

- **Contained fix** (50 or fewer added plus deleted lines, touching only files already in the pull request diff, and touching no newly added `security-paths` or `formal-paths`): run `opus` (medium) on the fix delta and open finding IDs.
- **Expanded fix** (more than 50 added plus deleted lines, or touching new files, `security-paths`, or `formal-paths`): run the tier's Round 1 primary model (`fable` medium on High-risk, `astra` medium on Standard, `sol` medium on Small / light) on the fix delta and open finding IDs.

Re-check the tier after every fix batch.
When a fix pushes a Small / light or Standard change into High-risk, run a full-diff High-risk Round 1 read before proceeding.
