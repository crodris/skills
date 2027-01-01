# skills

[![SkillSpector](https://github.com/crodris/skills/actions/workflows/skillspector.yml/badge.svg)](https://github.com/crodris/skills/actions/workflows/skillspector.yml)

Agent skills I use every day, for taking work from a tracker issue to a merged pull request.
They run on any agent that skills.sh supports, and each one also installs as a Claude Code plugin.

## Install

```bash
npx skills@latest add crodris/skills
```

The installer lists every skill, so take only the ones you want.
`scaffold` reads its contract files from `execute`, and `execute` opens its pull requests through `file-pr` from the full-send plugin, so take all three.
Upgrading from Fathom 2, delete the old `fathom-shared` directory from your skills folder, since its files now live in `execute`.
Upgrading from the `ship` plugin, remove `ship` (`/plugin uninstall ship` or `npx skills@latest remove ship`), install `full-send`, and rename each repository's `.ship/` folder to `.full-send/` and any repository-owned `.claude/skills/ship/`, `.agents/skills/ship/`, or `.kiro/skills/ship/` folder to `full-send/`.
The full-send skills need each other, so take all eight: `full-send`, `full-stop`, `quick-send`, `prove`, `file-pr`, `babysit`, `review-loop`, and `land`.

On Claude Code, every skill also installs as a plugin, and so does the fathom-progress mod.
Each single-skill plugin below installs as `<name>@crodris`.
In the terminal, run:

```text
/plugin marketplace add crodris/skills
/plugin install fathom@crodris
/plugin install full-send@crodris
/plugin install fathom-progress@crodris
/plugin install rewrite@crodris
```

Claude Code cloud sessions skip the skills.sh install folder, `~/.claude/skills`, and the `/plugin` commands above are for the terminal.
To use the skills in cloud sessions, open Plugins on claude.ai, choose Add, then Add marketplace, and enter `crodris/skills`.
Then select each plugin you want from that marketplace and add it.

## Plugins

### fathom (v3.2.0)

`execute` takes a tracker issue through breakdown, implementation, tests, commits, and an open review, and resumes where the last run stopped.
`scaffold` turns requirements into a main issue with linked sub-issues, then offers to hand off to `execute`.
They need an Asana or Linear MCP, and the GitHub CLI for reviews on GitHub.
The [Fathom guide](./skills/execute/README.md) covers setup, task memory, stacked reviews, and troubleshooting.

### full-send (v5.8.4)

Eight skills that carry the current branch to a merged release, with `full-stop` to a green pull request, or with `quick-send` straight to the base.
Each one ends with a result line that the next one reads.

| Skill | Does | Runs on its own when you ask to |
| --- | --- | --- |
| `full-send` | Settles the mode and the branch, calls the others in order, and reports | full send |
| `full-stop` | Runs `full-send` in hold mode, disabling auto-merge before any push and stopping at a green pull request for you to merge | full stop |
| `quick-send` | Runs `full-send` in quick mode: verify, simplify, and review a Small / light change, then push it straight to the base with no pull request, so no review bot runs | quick send |
| `prove` | Runs the project's own verify gates until clean, checks regression test coverage, and commits when the caller asks it to | prove or verify a change |
| `file-pr` | Opens or updates the pull request, with its title, body, secrets check, and REST fallback | file a pull request |
| `babysit` | Watches CI, review bots, and human comments, runs delta review on post-push fixes, and keeps the branch current with its base | babysit, watch, or monitor a pull request |
| `review-loop` | Reviews with a risk-tiered unified brief (intent, callers, conventions, tests, formal and verify-skill drift, and security), triages findings into a ledger, and fixes blocking issues in one batch | run one review-and-fix pass |
| `land` | Checks the merge gate, merges with the repository's merge method, watches the release, and cleans up | land a ready pull request |

Before independent review, `full-send` runs the [simplify pass](skills/full-send/simplify.md) in a separate T3 Code worktree.
It runs for changes over 40 code lines outside `light-paths` unless `simplify: none` is set.
It tries Gemini Neon on the Antigravity provider, then Opus on the Claude provider, then Opus on Antigravity, all on high effort, and never Sonnet.
The simplifier checks the implementation against the request and fixes defects with regression checks that fail before the fix and pass afterward.
Cleanup preserves behavior, and the review loop or babysit triages remaining findings, even when no commit is kept.
A scheduled CodeRabbit retry names the simplifier's T3 thread while its findings wait for triage, so the resumed pass triages them once.
The branch keeps the simplifier's commit only when `verify` passes with no fixes and no gate, CI, or dependency files changed.
Every `SIMPLIFY` line except `skipped` names the model that ran.
Outside T3 Code, or when all three models are unavailable, the pass is skipped.

Each review round needs a finished report from every assigned reviewer on the same commit before triage.
When a shipping delegate that shares the parent's checkout finishes without a result, the T3 parent can [resume the first unfinished step](skills/full-send/recovery.md) up to twice.
It resumes in the checkout the delegate last recorded, reuses completed reports, and stops on pending approvals or uncertain writes.

Before pushing, `review-loop` routes the diff by risk tier: Small / light and Standard changes run `astra` (medium), and High-risk changes (`security-paths`, `formal-paths` or `*.tla`, one-way doors, sensitive paths, or over 300 code lines) run `fable` (medium) and `astra` (medium) in parallel.
Round 1 batches worthwhile contained minors without triggering a second round; confirm rounds run only when a confirmed critical or major blocks (stepping down to `opus` medium for contained fixes, or re-escalating on expanded fixes), capped at 3 rounds (5 for security, auth, data loss, formal invariants, or concurrency).
Before any Codex dispatch, `review-loop/codex-usage.sh --current` checks for a `90%` 5h or weekly soft cap, and quota or cap hits fall back without duplicating a model (Small / light `astra` to `opus`, Standard `astra` to `fable`, High-risk `astra` to `neon` on Antigravity).
The `reviewers` line in `.full-send/config.md`, such as `reviewers: standard=astra@high, high=fable@high+astra@medium`, overrides any tier or effort (legacy `spec`, `security`, and `final` keys still parse, the removed model name `sol` reads as `astra`, and `sonnet` reads as `opus`).
When `drive` is set and the diff changes runtime behavior, the drive runs once after `simplify` and review settle right before pushing, and re-runs after a push only if a post-push fix changes runtime behavior.
With `merge-method: rebase`, `fixup!` commits created before the push are folded before pushing so CI and bots run once.
Each run section lists every reviewer call's usage: Claude tokens, and for Codex (`astra`) the tokens and Codex plan percentages that `review-loop/codex-usage.sh` reads from Codex's session logs.
`full-send`, `full-stop`, `quick-send`, and `babysit` run on Opus, and from a Sonnet, Haiku, or Fable session they delegate to an Opus child thread in T3 Code (passing a short intent and proof packet), or an Opus subagent outside it, unless the user names that model or the call has `keep-model`.

`full-send` merges once the pull request is green, and `full-stop`, or a request not to merge, stops at the green pull request (disabling auto-merge and dequeuing before any push).
`quick-send` stops before the push when the branch has an open pull request, when review-loop rates the change above Small / light or leaves a critical or major finding open, or when nothing exercised a changed behavior.
A passing verify counts as that proof for skill prose.
Otherwise it squashes the change (with `merge-method: squash`), pushes it to the base without force, and watches the base pipeline.
Chris's `review-gate.sh` hook in `crodris/claude-config` blocks a push that moves the base to a commit no review-loop reviewer read, unless the push changes only Markdown files.
`full-send` merges with the `merge-method` in `.full-send/config.md` (`squash`, `rebase`, or `merge`), and asks once, with an example for each, when that line is missing and the repository allows more than one method or its settings are unreadable.
`babysit` never resolves human review threads.
CodeRabbit reviews each pull request once.
`babysit` asks it again only after it labels a finding Critical or Major, and a clean CodeRabbit review of a later commit ends that requirement.
`watch.sh` reads CodeRabbit's reviews, inline comments, overflow comments, summary, and checks on each commit since the pull request opened through `coderabbit.ts` to decide whether a review is owed, so a skipped or rate-limited review that is not owed never blocks or spends a request.
If CodeRabbit rate-limits its first review on a pull request of at most 100 commits, [the fallback](skills/babysit/coderabbit.md) requires independent low-risk merge recommendations from Fable and Astra at high effort on the same commit.
It reuses qualifying reviews and runs missing ones in parallel.
The review requirement stays on the pull request across fixes and restarts until CodeRabbit reviews any commit.
Reversible CI and test changes can qualify under [the CI exception](skills/babysit/coderabbit.md#assess-the-head) and keep their High-risk review.
In this repository the base branch's copy of that rule decides, and a change to the babysit or review-loop skills never qualifies.
Other sensitive changes, migrations, irreversible changes and required re-reviews still need CodeRabbit.
When a required review is rate-limited, `babysit` schedules one T3 Code retry for the time CodeRabbit names, or retries at once when that time has passed, and `watch.sh` never posts a second request for the same notice.
All other merge checks still apply.
For other unavailable bots, see [the risk rules](skills/babysit/bots.md#unavailable-bot).
The skills need a git remote, an authenticated GitHub CLI, `jq`, and Node 22.18 or later for the review, recovery and CodeRabbit checks.
`watch.sh` skips Node on a pull request CodeRabbit never touched, such as one in a repository without CodeRabbit.

### fathom-progress (v0.2.6)

Ryan Uesato built `fathom-progress`, a Claude Code mod that draws a progress band above the prompt while `execute` or `scaffold` runs.
It reads the run's tasks from beads or the committed checklist, and never changes them.
Its [README](./mods/fathom-progress/README.md) covers setup, what the band shows, and working on the mod.

### review (v1.2.3)

`review` checks a pull request against the issue it claims to close, on running builds of the branch and its base, and posts one review with inline findings.
It reads its build, serving, and measuring steps from `ui.md` only when the pull request changes what the app renders.
It needs the GitHub CLI, plus Playwright for visual changes, and answers whether a pull request is safe to merge with `land`'s merge gate.

### rewrite (v3.1.3)

`rewrite` drafts and rewrites prose you post under your name, in your voice, and removes the patterns that mark text as machine-written.
It reads the voice file that `$XDG_CONFIG_HOME/voice/config.md` points at, or `~/.config/voice/config.md` when that variable is unset, empty, or not an absolute path, and builds one with you on first run from `setup.md`.
It runs [unslop](https://github.com/cursor/plugins/tree/main/pstack/skills/unslop) first when it can be invoked, and keeps a short fallback floor otherwise.
To move from an old name, run `npx skills@latest remove my-voice -g` (or `npx skills@latest remove voice -g` for an install older than v2.0.0), then `npx skills@latest add crodris/skills -s rewrite -g`.

### council (v1.9.0)

`council` sends the same review or feedback request to four members (Claude Opus, Claude Fable, GPT Astra, and Gemini Neon) on high reasoning effort, resolving each member's latest release at runtime, and reports their findings and scores.
It runs only when you ask for a council, in a message or in a standing rule.
A quick round (`quick.md`) asks each member on medium effort for a score per option and a pick before you choose between mocks or approaches, and a member that likes no option proposes an alternative for the caller to build.
The session that runs a quick round also gives its own answer in a separate row that does not count toward the majority, unless its model family already has a member, such as Opus or Fable.
It runs best in T3 Code, which starts members across Claude, Codex, and Antigravity.

### extract-taste (v1.0.0)

`extract-taste` turns a public HTTPS page or saved HTML into desktop and phone style measurements.
It can also estimate a palette from a PNG or JPEG.
For a page, `--theme dark` or `--theme light` sets the browser preference.
The skill samples the first screen and flags pages that ignore the requested theme.
Add `--screenshot path/to/reference.png` to compare the screenshot's color scheme with the page.
Use a single viewport capture.
Landscape images select desktop and portrait or square images select phone, regardless of pixel density.
Treat hidden type sizes as tentative when the page is incomplete.
The agent builds a static HTML canvas from the measurements without reading source text, screenshots, or scripts itself.
Pages that require JavaScript or external assets may yield incomplete results.

This replaces the same-named skill from `ibelick/skills`.
Install from `crodris/skills` and check for [measure.ts](skills/extract-taste/measure.ts) before using it.
See [the prerequisites and limits](skills/extract-taste/SKILL.md#measure).

### frontend-design-pipeline (v1.5.0)

`frontend-design-pipeline` compares two layouts, plus the current page when available, using your real content.
It checks phone and desktop mocks before you choose, then builds and verifies your pick with [Impeccable](https://github.com/pbakaus/impeccable).
A layout choice preserves your design system.
Routine edits and supplied final designs skip the comparison.
The [companion skills](skills/frontend-design-pipeline/SKILL.md#companion-skills) include optional tools for inspiration, reference matching, private presentation, review, and motion.
`bin/check-pipeline-skills.sh` checks required skills and installed optional skills against the companion table and their recorded versions.
It checks both the repository name and the GitHub clone URL before downloading anything.

### html-comms (v1.1.0)

`html-comms` turns a plan, report, comparison, or set of UI mocks into one HTML page and publishes it to a private link, or with the `local` publisher writes it as an unpublished file.
It asks once which publisher to use, the harness's private one such as the Artifact tool in Claude Code or a local file, and saves the answer in `$XDG_CONFIG_HOME/html-comms/config.md`.
A run with no user to answer, such as a delegate or headless run, uses the harness's publisher and saves nothing.
When `XDG_CONFIG_HOME` is unset, empty, or not an absolute path, that file is `~/.config/html-comms/config.md`.

### worktree-setup (v1.1.0)

`worktree-setup` makes a new git worktree runnable: it copies the main checkout's untracked env files and installs dependencies.
A project lists other gitignored files a worktree needs, such as images, in a `.worktreeinclude` file at the main checkout's root, in gitignore pattern syntax, and that file may itself stay untracked.
It needs Git 2.31 or newer, and the package manager the worktree's lockfile names on `PATH`.
Install it globally with skills.sh, then add this SessionStart hook to `~/.claude/settings.json` so worktrees created by other tools are covered too.
A `worktree-setup@crodris` plugin install does not set up this hook, and the hook does nothing without the skills.sh install.
The hook expects the global install; a project-scoped install puts the script at `.claude/skills/worktree-setup/setup.sh`, so change the path to match, or the hook does nothing.

```bash
npx skills@latest add crodris/skills -s worktree-setup -g
```

```json
{
  "hooks": {
    "SessionStart": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "f=\"$HOME/.claude/skills/worktree-setup/setup.sh\"; [ -f \"$f\" ] && bash \"$f\" 2>&1 || true",
            "timeout": 600
          }
        ]
      }
    ]
  }
}
```

### verification-audit (v1.1.4)

`verification-audit` checks how well a repository proves agent work is correct, layer by layer, then closes each gap.
It uses the verification skills from [pstack](https://github.com/crodris/pstack-claude) to fix gaps, and only reports them without it.

### catch-up (v1.0.0)

`catch-up` checks whether an old thread's work is still needed against live GitHub and the default branch.
When the work is obsolete or superseded by a teammate's pull request, it closes the thread's own pull requests and issues, posts a handoff comment when needed, cleans up task-started resources by handle, and settles the thread in T3 Code.
When the work still holds, it checks for conceptual conflicts, rebases and updates the branch, and returns a 15-second plain-English summary with one concrete next step.

## Security scanning

CI scans every skill with [NVIDIA SkillSpector](https://github.com/NVIDIA/SkillSpector) and fails on any finding not suppressed in `.skillspector-baseline.yaml`.
To run the same scan locally:

```bash
uv tool install git+https://github.com/NVIDIA/skillspector.git@c7958a3268d9498644b22edb75d0f051bbc8cbfc # v2.12.0
bin/scan-skills.sh
```

## License

MIT

Ryan Uesato built the `fathom-progress` mod in `mods/fathom-progress/`.

Julien Thibeaut's [Extract Taste](https://github.com/ibelick/skills/tree/9cbc21ecaadc099e4ba6478b051b615cbe9d066a/skills/extract-taste) (MIT) inspired the reference measurements and canvas workflow.
This implementation contains no upstream scripts.

Some rules are adapted from Matt Pocock's mattpocock/skills and obra/superpowers (MIT), including the merge-danger line, the summary visuals, and the before-and-after evidence in `file-pr`'s pull request body (from the `pr` skill, which credits Dex Horthy's `show-me`), execute's frontier fan-out (from `implement-spec`), and the "Call the Skill tool" wording for loading another skill.
The hold mode, CI, and pull request title and body rules, now in `babysit` and `file-pr`, come from Theo Browne's (t3dotgg) babysit-pr and file-pr skills.
The full-send family's split into small skills, `review-loop`'s finding ledger, round budget, nit relabel rule, and diff-size check, `babysit`'s auto-merge and merge-queue release, `file-pr`'s secrets check, `land`'s proof-coverage gate item, and `full-send`'s list of decisions made on the user's behalf are adapted from Theo Browne's tstack (MIT), and so are the `full-send` and `full-stop` names, the `council` skill, and the `catch-up` skill.
The High-risk security brief in `review-loop/lanes.md` is adapted from Anthropic's [claude-code-security-review](https://github.com/anthropics/claude-code-security-review) (MIT).
`html-comms` is adapted from Theo Browne's html-communication, with its chart heuristic from [ruesato/agent-skill-floreo](https://github.com/ruesato/agent-skill-floreo) (MIT).
The `rewrite` skill's floor rows for arguing with no one, re-explained context, dramatic closers, and the document-describing half of meta commentary, and rewrite mode's no-new-facts rule, are adapted from Siqi Chen's (blader) humanizer (MIT).
