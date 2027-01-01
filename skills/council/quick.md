# Quick round

A quick round asks each member for a short opinion on a choice the user is about to make, such as two to four design mocks or approaches.
It costs a small part of a review round, so it can run before every such choice.

## How it differs from a review round

- Every member runs on medium reasoning effort, or the closest lower value its provider lists.
- No member gets a worktree or a separate checkout.
- Every brief carries both the one-of-several line and the read-only line from `SKILL.md`.
- The brief names the exact files to look at, such as stills, videos, or one source file, and says not to explore any repository.
- The brief holds the options, what each one is, and the fixed constraints, so a member needs nothing else.
- There is no score out of 10 for the work as a whole, no severity, and no second round.
- A failed member is written as `failed` with the reason, and not started again.

## The reply each member gives

The brief asks for a reply under 120 words in this shape:

```markdown
- <option>: <score>/10, <one line>
- <option>: <score>/10, <one line>
- Pick: <one option name>
```

When a member would score every option below 7, it adds `Alternative:` in at most 60 more words.
The alternative is a spec complete enough for the caller to build as a mock: what it is, what changes, and for motion, what moves, how far, the duration and easing, the reduced-motion version, and the handoff.

## The session's own answer

The session that runs the round also answers the brief itself, in the same shape, without starting another agent.
Skip this when a member runs the same model family, as in an Opus or Fable session with the default members.
Write the answer before starting the members, leave it out of their briefs, and do not change it afterward.

## Reporting

This section replaces `SKILL.md`'s Reporting and Iterating.
Show the user the options and a table of the replies in the same message:

```markdown
| Member | <option A> | <option B> | <option C> | Pick |
| --- | --- | --- | --- | --- |
| Claude Opus | 7 | 6 | 8 | C |
| Claude Fable | 6 | 7 | 8 | C |
| <session model> (this session, not counted) | 7 | 8 | 6 | B |
```

The majority is counted from the members only, since the session often made the options.
Add one line per member that disagrees with the majority, with its reason, and one for the session's answer when it gave one and it disagrees.
With no majority, add that line for every member and for the session's answer when it gave one.
When any member gave an alternative, build it in the same format as the other options, such as a mock beside them, and show it before asking the user to pick.
A quick round never decides for the user.
