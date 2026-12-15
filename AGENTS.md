# Working in this repository

These rules cover changes to the skills here, and full-send's review-loop checks pull requests against them.
The verify pipeline in `.full-send/config.md` enforces the mechanical rules: no em or en dashes, skill frontmatter that parses, versions in step, a new version for each changed plugin, a word budget for every skill file, and a clean SkillSpector scan.

## Skill prose

An agent follows a skill literally, so every step must be something an agent can carry out as written.
Before adding a rule, grep `skills/` for its key terms and resolve any rule it would contradict.

Each rule lives in one file.
Another file that needs it points to it by path and does not restate it.
The Fathom contracts, the files in `skills/execute/` that both `execute` and `scaffold` read, are defined only there, and a contract row says what the operation does, not which skill calls it.

Fathom skills stay agent-neutral.
Tool names, model names, and other per-agent details go in the agent files under `skills/execute/agents/`.

Material that only some runs need goes in a separate file behind a pointer, such as `execute/fan-out.md`.
The main `SKILL.md` keeps what every run needs.

Keep a reason only when a rule is easy to misread without it.
Write one sentence per line, in plain declarative sentences, with one term per concept.

## What ships with a skill change

Update `README.md` and `skills/execute/README.md` wherever they describe the changed behavior.

Update the version in the same pull request.
`bin/check-version-bumps.ts` fails a change that edits a plugin's files and keeps its version.
It runs in pull request CI and on the verify line, so a quick send push is checked too.
Each skill takes its version from its plugin's entry in `.claude-plugin/marketplace.json`.
`bin/sync-versions.sh` copies each plugin version into its README heading and into the `SKILL.md` frontmatter of every skill the plugin claims.
CI fails when running it would change a file.
`git config core.hooksPath bin/hooks` runs it before each commit.
README headings for plugins keep the form `### <name> (v<version>)`, since the sync finds them by it.
Every skill needs a plugin entry in `.claude-plugin/marketplace.json`.
This repository reaches Claude Code cloud sessions through the marketplace, since those sessions skip skills.sh installs.
`bin/sync-versions.sh` fails on a skill that no entry claims.
A new skill gets its own entry, named after it, unless it belongs in an existing bundle such as full-send.

Every Markdown file in `skills/` has a word budget in `bin/skill-budgets.txt`, and `bin/check-skill-size.sh` fails when a file goes over it or has none.
A trim lowers the budget in the same pull request, and raising one needs a reason in the pull request.

Credit adapted outside work in the README's License section.

## Mods

A Claude Code mod lives in `mods/<name>/`, with its own `plugin.json` and its own marketplace entry.
Its version is the marketplace entry's, and `bin/sync-versions.sh` copies it into the mod's `plugin.json`.
Add each new mod to the verify line in `.full-send/config.md` and to `.github/workflows/plugin-validate.yml`, which run `claude plugin validate --strict` and `claude plugin test` on it.

## Security scanning

Change the SkillSpector commit pin in the README and in `.github/workflows/skillspector.yml` together, so a local scan and CI run the same scanner.
Suppress a finding in `.skillspector-baseline.yaml` only after you understand it, with a written reason, and scope the rule by rule id and flagged text.
