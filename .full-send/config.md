# full-send pipeline profile

This repository's resolved delivery pipeline, read by the `full-send` skill before it
touches the working tree. Edit it directly; full-send rewrites it only when one of
these commands stops resolving.

CI on Windows splits the `verify` line at each ` && ` and runs each command on its own,
so no command may depend on an earlier one, such as a `cd` or an `export`.

```markdown
verify: bin/test-watch.sh && bin/test-guard.sh && bin/test-settle-branch.sh && bin/test-resolve-verify.sh && bin/test-land.sh && bin/test-verify-each.sh && bin/test-verify-shard.sh && bin/test-codex-usage.sh && bin/test-pair.sh && bin/test-extract-taste.sh && bin/test-check-pipeline-skills.sh && bin/test-worktree-setup.sh && bin/test-scan-skills.sh && bin/scan-skills.sh && bin/test-sync-versions.sh && bin/sync-versions.sh && bin/test-check-version-bumps.sh && node bin/check-version-bumps.ts origin/main && bin/test-check-dashes.sh && bin/check-dashes.sh && bin/test-check-frontmatter.sh && bin/check-frontmatter.sh && bin/test-check-skill-size.sh && bin/check-skill-size.sh && claude plugin validate --strict . && claude plugin validate --strict mods/fathom-progress && mods/fathom-progress/scripts/sync-contract.sh && claude plugin test mods/fathom-progress && node bin/test-checkpoint.ts   # asked
base: main
release: none
post-merge: none
merge-method: squash   # asked
```
