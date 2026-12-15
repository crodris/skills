// watch.sh uses the same CodeRabbit history to decide when to ask for a
// review, retry after a rate limit, or pass the final check.
//
// Usage: node coderabbit.ts < input.json
// Input: {head, login, pattern, reviews, comments, issueComments, commits, checks, limitChecks}
//   reviews, comments, issueComments and commits are the pull request's REST
//   reviews, review comments, issue comments and commits, every page; pattern
//   is the own_severity regular expression from watch.sh's BOTS; checks lists
//   {commit, at}, each time CodeRabbit's check run or status reported a
//   completed review of a commit; limitChecks lists {at}, each time its check
//   run or status on <head> reported a rate limit.
// Output, one JSON line:
//   owed: "first" while CodeRabbit has never reviewed the pull request, "fix"
//     while a finding it labeled Critical or Major has no clean CodeRabbit review
//     of a later commit after it, else "none".
//   obligation: that finding's {commit, at}, or null.
//   limit: the rate-limit notice for <head> that no review of <head> has answered,
//     as {at, text, retryAt}, where retryAt is the notice's time plus its wait plus
//     RETRY_MARGIN_MS, or null when the notice names no wait.
//   requestedAt: the latest `@coderabbitai review` comment after <head>'s commit
//     time that no review of <head> or rate limit for it, in a summary or a check,
//     has answered, or null.
//   head: Critical or Major findings on <head>: review bodies and overflow
//     comments, inline comments posted on it, and ids of inline comments that sit
//     on it now, whose threads the caller reads.
// Only a completed review, a clean summary, or a check counts as a review: an
// inline comment counts through its review, and a review with no body and no
// comment of its own wraps a reply. Missing times or an unknown commit order
// never order a review after a finding, so uncertain evidence keeps a review
// owed. Input that is not the expected shape exits 1.

const RETRY_MARGIN_MS = 2 * 60 * 1000
const COMPLETED = ['COMMENTED', 'APPROVED', 'CHANGES_REQUESTED']
// Only a line that is exactly the marker opens the bot's own notice: a
// blockquoted copy starts with "> ".
const LIMIT_START = /^[ \t]*<!-- This is an auto-generated comment: rate limited by coderabbit\.ai -->[ \t]*$/m
const LIMIT_END = '<!-- end of auto-generated comment: rate limited by coderabbit.ai -->'

type Item = Record<string, unknown>
type Event = { commit: string; at: number | null }

function fail(message: string): never {
  process.stderr.write(`coderabbit.ts: ${message}\n`)
  process.exit(1)
}

const text = (value: unknown) => (typeof value === 'string' ? value : '')
const time = (value: unknown) => {
  const ms = typeof value === 'string' ? Date.parse(value) : NaN
  return Number.isNaN(ms) ? null : ms
}
const iso = (ms: number | null) => (ms === null ? null : new Date(ms).toISOString().replace(/\.\d+Z$/, 'Z'))
const isItem = (value: unknown): value is Item => typeof value === 'object' && value !== null && !Array.isArray(value)
const author = (item: Item) => (isItem(item.user) ? text(item.user.login).replace(/\[bot\]$/, '') : '')
// A short SHA from an overflow comment names the same commit as its full SHA.
const same = (a: string, b: string) => a.length >= 7 && b.length >= 7 && (a.startsWith(b) || b.startsWith(a))
const latest = (times: (number | null)[]) =>
  times.reduce<number | null>((max, at) => (at !== null && (max === null || at > max) ? at : max), null)

function items(input: Item, key: string): Item[] {
  const value: unknown = input[key]
  if (!Array.isArray(value)) fail(`${key} is not a list`)
  const list: unknown[] = value
  if (!list.every(isItem)) fail(`${key} is not a list of objects`)
  return list
}

// An overflow comment names its commit in an overflow marker with the full SHA,
// or in a "for `<sha>`" heading.
function overflowCommit(body: string): string | null {
  return body.match(/coderabbit-collapsed-overflow:v1:([0-9a-f]{40})/)?.[1] ?? body.match(/for `([0-9a-f]{7,40})`/)?.[1] ?? null
}

// The summary's coverage marker names the commit its latest review covered, and
// its review status says that review found nothing actionable. A quoted copy has
// "> " between those words, so it never matches.
function cleanSummary(body: string): string | null {
  if (!/<!-- recent_review_status_start -->\s*No actionable comments were generated in the recent review\.\s*<!-- recent_review_status_end -->/.test(body)) return null
  const marker = body.match(/<!-- final_review_risk_coverage:(\{.*?\}) -->/)?.[1]
  if (marker === undefined) return null
  try {
    const coverage: unknown = JSON.parse(marker)
    if (!isItem(coverage)) return null
    const { kind, coveredCommitId } = coverage
    return kind === 'reviewed' && typeof coveredCommitId === 'string' && /^[0-9a-f]{40}$/.test(coveredCommitId) ? coveredCommitId : null
  } catch {
    return null
  }
}

// A rate-limit block names the head it stopped in its checkbox metadata, and the
// wait in "Or wait 36 minutes" (or hours and minutes).
function rateLimit(body: string): { heads: string[]; waitMs: number | null } | null {
  const start = body.search(LIMIT_START)
  if (start === -1) return null
  const end = body.indexOf(LIMIT_END, start)
  const block = body.slice(start, end === -1 ? undefined : end)
  const heads = [...block.matchAll(/"headCommitId":"([0-9a-f]{40})"/g)].map((match) => match[1])
  const wait = block.match(/Or wait (?:(\d+) hours?)?(?: and )?(?:(\d+) minutes?)? for your next/)
  const waitMs = wait && (wait[1] || wait[2]) ? (Number(wait[1] ?? 0) * 60 + Number(wait[2] ?? 0)) * 60 * 1000 : null
  return { heads, waitMs }
}

function decide(input: Item) {
  const head = text(input.head)
  const login = text(input.login)
  if (!/^[0-9a-f]{40}$/.test(head) || login === '') fail('head and login are required')
  let severity: RegExp
  try {
    severity = new RegExp(text(input.pattern))
  } catch {
    fail('pattern is not a regular expression')
  }
  const major = (body: string) => severity.test(body)
  const mine = (item: Item) => author(item) === login

  const reviews = items(input, 'reviews').filter(mine)
  const inline = items(input, 'comments').filter((item) => mine(item) && item.in_reply_to_id == null)
  const parents = new Set<unknown>(inline.map((comment) => comment.pull_request_review_id).filter((id) => id != null))
  const all = items(input, 'issueComments')
  const issueComments = all.filter(mine)
  const commits = items(input, 'commits').map((item) => ({
    sha: text(item.sha),
    at: isItem(item.commit) && isItem(item.commit.committer) ? time(item.commit.committer.date) : null,
  }))

  const findings: Event[] = []
  const events: Event[] = []
  for (const review of reviews) {
    const body = text(review.body)
    const at = time(review.submitted_at)
    if (major(body)) findings.push({ commit: text(review.commit_id), at })
    if (COMPLETED.includes(text(review.state)) && (body.trim() !== '' || parents.has(review.id))) events.push({ commit: text(review.commit_id), at })
  }
  for (const comment of inline) {
    if (major(text(comment.body))) findings.push({ commit: text(comment.original_commit_id) || text(comment.commit_id), at: time(comment.created_at) })
  }
  let headOverflow = false
  const limits: { at: number | null; heads: string[]; waitMs: number | null }[] = []
  for (const comment of issueComments) {
    const body = text(comment.body)
    const overflow = major(body) ? overflowCommit(body) : null
    if (overflow !== null) {
      findings.push({ commit: overflow, at: time(comment.created_at) })
      events.push({ commit: overflow, at: time(comment.created_at) })
      if (same(overflow, head)) headOverflow = true
    }
    const covered = cleanSummary(body)
    if (covered !== null) events.push({ commit: covered, at: time(comment.updated_at) })
    const limit = rateLimit(body)
    if (limit !== null) limits.push({ at: time(comment.updated_at ?? comment.created_at), ...limit })
  }
  for (const check of items(input, 'checks')) events.push({ commit: text(check.commit), at: time(check.at) })

  // A review is clean when no source labels a Critical or Major on its commit,
  // and covers a finding only when it arrived later and covers a later commit
  // in the pull request's commit history (or the current head). For a finding
  // whose commit left that history, a listed commit made after the finding
  // counts. A commit missing from the history, which a force-push or more
  // than 250 commits leave out, never counts.
  const clean = events.filter((event) => !findings.some((finding) => same(finding.commit, event.commit)))
  const lastCommit = (sha: string) => {
    for (let i = commits.length - 1; i >= 0; i--) if (same(commits[i].sha, sha)) return i
    return -1
  }
  const covers = (event: Event, finding: Event) => {
    if (event.commit === '' || event.at === null || finding.at === null || event.at <= finding.at) return false
    if (same(finding.commit, head)) return false
    if (same(event.commit, head)) return true
    if (finding.commit === '') return false
    const fPos = lastCommit(finding.commit)
    const ePos = commits.findIndex((commit) => same(commit.sha, event.commit))
    if (fPos >= 0) return ePos > fPos
    return ePos >= 0 && commits[ePos].at !== null && commits[ePos].at > finding.at
  }
  const open = findings.filter((finding) => !clean.some((event) => covers(event, finding)))
  // The latest open finding, where a finding with no time counts as the latest.
  const obligation = open.reduce<Event | null>(
    (last, finding) => (last === null || (last.at !== null && (finding.at === null || finding.at > last.at)) ? finding : last),
    null,
  )

  const lastHeadReview = latest(events.filter((event) => same(event.commit, head)).map((event) => event.at))
  const headLimits = limits.filter((limit) => limit.heads.includes(head))
  const current = headLimits
    .filter((limit) => limit.at !== null && (lastHeadReview === null || limit.at > lastHeadReview))
    .sort((a, b) => (b.at ?? 0) - (a.at ?? 0))[0]
  // A request made before <head> existed, or answered for it, waits on nothing.
  const headAt = commits.find((commit) => same(commit.sha, head))?.at ?? null
  const limitChecks = items(input, 'limitChecks').map((check) => time(check.at))
  const answered = latest([headAt, lastHeadReview, ...headLimits.map((limit) => limit.at), ...limitChecks])
  const requestedAt = latest(
    all.filter((comment) => /^@coderabbitai\s+(full\s+)?review\b/i.test(text(comment.body).trim())).map((comment) => time(comment.created_at)),
  )

  return {
    owed: obligation !== null ? 'fix' : events.length > 0 ? 'none' : 'first',
    obligation: obligation && { commit: obligation.commit, at: iso(obligation.at) },
    limit: current
      ? {
          at: iso(current.at),
          text: `Review limit reached on ${head.slice(0, 7)}`,
          retryAt: current.waitMs === null || current.at === null ? null : iso(current.at + current.waitMs + RETRY_MARGIN_MS),
        }
      : null,
    requestedAt: requestedAt !== null && (answered === null || requestedAt > answered) ? iso(requestedAt) : null,
    head: {
      reviews: reviews.some((review) => text(review.commit_id) === head && major(text(review.body))),
      overflow: headOverflow,
      posted: inline.some((comment) => text(comment.original_commit_id) === head && major(text(comment.body))),
      moved: inline.filter((comment) => text(comment.commit_id) === head && major(text(comment.body))).map((comment) => comment.id),
    },
  }
}

let raw = ''
process.stdin.setEncoding('utf8')
process.stdin.on('data', (chunk: string) => (raw += chunk))
process.stdin.on('end', () => {
  let input: unknown
  try {
    input = JSON.parse(raw)
  } catch {
    fail('input is not JSON')
  }
  if (!isItem(input)) fail('input is not an object')
  process.stdout.write(`${JSON.stringify(decide(input))}\n`)
})
