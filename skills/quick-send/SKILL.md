---
name: quick-send
description: Use when the user says "quick send" or "/quick-send". Runs `full-send` in quick mode, which verifies, simplifies, and reviews a small change, then pushes it straight to the base branch with no pull request, so it spends no review-bot check. Stops before the push when review-loop does not rate the change Small / light.
version: 5.5.0
---

# Quick Send

Read `../full-send/SKILL.md` and follow it in quick mode, starting with its Precedence and Model sections.
When `../full-send/SKILL.md` is missing, stop and tell the user to install every full-send skill from `crodris/skills`.
