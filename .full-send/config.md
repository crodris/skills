# full-send pipeline profile

This repository's resolved delivery pipeline, read by the `full-send` skill before it
touches the working tree. Edit it directly; full-send rewrites it only when one of
these commands stops resolving.

CI on Windows splits the `verify` line at each ` && ` and runs command i on shard
i mod 8, so no command may depend on an earlier one, such as a `cd` or an `export`.
The first eight commands are the slowest, one per shard: the six watch.sh test groups
in bin/test-watch/, then bin/scan-skills.sh and bin/test-land.sh. The rest are ordered
so every shard takes about the same time. bin/test-verify-shard.sh checks that each
group runs once and that no shard gets two of the slow commands.

```markdown
verify: bin/test-watch/basics.sh && bin/test-watch/retry.sh && bin/test-watch/rerequest.sh && bin/test-watch/ci.sh && bin/test-watch/clean-bots.sh && bin/test-watch/history.sh && bin/scan-skills.sh && bin/test-land.sh && mods/fathom-progress/scripts/sync-contract.sh && bin/test-extract-taste.sh && bin/test-check-frontmatter.sh && bin/test-resolve-verify.sh && bin/test-scan-skills.sh && bin/test-check-pipeline-skills.sh && bin/test-verify-each.sh && bin/test-worktree-setup.sh && bin/check-skill-size.sh && bin/test-check-skill-size.sh && claude plugin test mods/fathom-progress && claude plugin validate --strict . && bin/test-verify-shard.sh && bin/test-check-version-bumps.sh && bin/test-sync-versions.sh && bin/test-codex-usage.sh && bin/check-dashes.sh && claude plugin validate --strict mods/fathom-progress && node bin/test-checkpoint.ts && bin/sync-versions.sh && bin/test-pair.sh && bin/test-check-dashes.sh && bin/check-frontmatter.sh && bin/test-guard.sh && bin/test-settle-branch.sh && node bin/check-version-bumps.ts origin/main   # asked
base: main
release: none
post-merge: none
merge-method: squash   # asked
```
