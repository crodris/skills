# Lanes

Read by review-loop when `light-paths` or `security-paths` is set in `.full-send/config.md` on `origin/<base>`.

Each slot holds comma-separated globs over repository-relative paths, with `**` crossing directories.
A change that touches `.full-send/config.md` or `.ship/config.md` is never light, so a change cannot widen its own lane.

Fetch the base as the Fetching the base section of `../full-send/boundary.md` says.
Then resolve the lane from every file the change ships: whatever differs from `origin/<base>`, committed or not, plus the untracked files that belong to it.
A rename counts as both its old and its new path.

- Security: any changed file matches `security-paths`.
  A third subagent, or one per model when `models.md` sets several for `security`, reviews the diff for security alone, beside Standards and Spec, in every pass they run.
  Brief it with these rules, word for word:
  - Report only vulnerabilities this diff adds, or a guard it adds that a caller can still go around, each with a concrete path from input an attacker controls, or data an attacker can read, to the harm.
  - Cover injection (SQL, shell, template, prompt), auth and authorization bypass, path traversal, SSRF, secret or personal data exposure, eval or unsafe deserialization, XSS, weak crypto or randomness, permissive CORS or headers, and dependency changes.
  - Before reporting a finding, look for the guard, validation, or framework default that already blocks it, and report it only when none does.
  - Report any way to exceed a usage quota or skip a charge, but not denial of service, resource exhaustion, log spoofing, theoretical races, or open redirects.
  - Code that runs on the server, including TypeScript backend functions such as Convex queries and mutations, needs a server-side auth check on every path that reaches it; a check in client code blocks nothing.
- Light: every changed file matches `light-paths`, and at least one review bot is present.
  A round of `before-push.md` is never light, since it pushes nothing for a bot to read.
  The review bots are the only full-diff reviewers.
  Add `# review-gate: light lane` to each merge command, since a merge gate that requires Standards and Spec reads that comment as this lane's exception.
- Standard: neither.

Security outranks light.
A bot that shows up later never turns a standard run light.
No lane skips verify, the bots, or the merge gate.

Re-check the lane before every push.
A light run whose fixes reach a file outside `light-paths` runs a full-diff Standards and Spec round on the next pass, and one that reaches `security-paths` adds the security subagent to that round.

## Fix passes in the light lane

A bot reads every fix.
Re-request each first-push-only bot whose confirmed critical or major the push fixed, as `../babysit/bots.md` says.
When that is none and no present bot reviews every push, pass `--rerequest` for the first first-push-only bot, in table order, that the Which pass waits on which bot section of `../babysit/bots.md` allows.
When none is allowed, Standards and Spec read the fix commits in that pass.
