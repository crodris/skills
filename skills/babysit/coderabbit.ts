// watch.sh uses the same CodeRabbit history to decide when to ask for a
// review, retry after a rate limit, or pass the final check.
//
// Usage: node coderabbit.ts < input.json
// Input: {head, login, pattern, reviews, comments, issueComments, commits, headReviewedAt}
//   reviews, comments, issueComments and commits are the pull request's REST
//   reviews, review comments, issue comments and commits, every page; pattern
//   is the own_severity regular expression from watch.sh's BOTS; headReviewedAt
//   is the time CodeRabbit's check run or status reported a completed review of
//   <head>, or null.
// Output, one JSON line:
//   owed: "first" while CodeRabbit has never reviewed the pull request, "fix"
//     while a finding it labeled Critical or Major has no clean CodeRabbit review
//     of a later commit after it, else "none".
//   obligation: that finding's {commit, at}, or null.
//   limit: the rate-limit notice for <head> that no review of <head> has answered,
//     as {at, text, retryAt}, where retryAt is the notice's time plus its wait plus
//     RETRY_MARGIN_MS, or null when the notice names no wait.
//   requestedAt: the latest `@coderabbitai review` comment that no review or rate
//     limit has answered yet, or null.
//   head: Critical or Major findings on <head>: review bodies and overflow
//     comments, inline comments posted on it, and ids of inline comments that sit
//     on it now, whose threads the caller reads.
// Missing times never order a review after a finding, so uncertain evidence keeps
// a review owed. Input that is not the expected shape exits 1.

const RETRY_MARGIN_MS = 2 * 60 * 1000
const COMPLETED = ['COMMENTED', 'APPROVED', 'CHANGES_REQUESTED']
const LIMIT_START = '<!-- This is an auto-generated comment: rate limited by coderabbit.ai -->'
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

// A blockquoted copy starts each line with "> ", so only a line that is exactly
// the marker opens the bot's own notice.
const line = (body: string, exact: string) => body.split(/\r?\n/).some((l) => l.trim() === exact)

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
  if (!line(body, LIMIT_START)) return null
  const start = body.indexOf(LIMIT_START)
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
  const all = items(input, 'issueComments')
  const issueComments = all.filter(mine)
  const commits = items(input, 'commits').map((item) => ({
    sha: text(item.sha),
    at: isItem(item.commit) && isItem(item.commit.committer) ? time(item.commit.committer.date) : null,
  }))

  const findings: Event[] = []
  const events: Event[] = []
  const add = (commit: string, at: number | null, body: string) => {
    events.push({ commit, at })
    if (major(body)) findings.push({ commit, at })
  }
  for (const review of reviews) {
    const body = text(review.body)
    const at = time(review.submitted_at)
    if (major(body)) findings.push({ commit: text(review.commit_id), at })
    if (COMPLETED.includes(text(review.state))) events.push({ commit: text(review.commit_id), at })
  }
  for (const comment of inline) add(text(comment.original_commit_id) || text(comment.commit_id), time(comment.created_at), text(comment.body))
  let headOverflow = false
  const limits: { at: number | null; heads: string[]; waitMs: number | null }[] = []
  for (const comment of issueComments) {
    const body = text(comment.body)
    const overflow = major(body) ? overflowCommit(body) : null
    if (overflow !== null) {
      add(overflow, time(comment.created_at), body)
      if (same(overflow, head)) headOverflow = true
    }
    const covered = cleanSummary(body)
    if (covered !== null) events.push({ commit: covered, at: time(comment.updated_at) })
    const limit = rateLimit(body)
    if (limit !== null) limits.push({ at: time(comment.updated_at ?? comment.created_at), ...limit })
  }
  const headReviewedAt = time(input.headReviewedAt)
  if (headReviewedAt !== null) events.push({ commit: head, at: headReviewedAt })

  // A review is clean when no source labels a Critical or Major on its commit,
  // and covers a finding only when it arrived later and covers a later commit
  // in the pull request's commit history (or the current head).
  const clean = events.filter((event) => !findings.some((finding) => same(finding.commit, event.commit)))
  const truncated = commits.length >= 250 && !commits.some((commit) => same(commit.sha, head))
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
    if (fPos >= 0) return ePos >= 0 ? ePos > fPos : truncated
    if (ePos >= 0) return commits[ePos].at !== null && commits[ePos].at > finding.at
    return true
  }
  const open = findings.filter((finding) => !clean.some((event) => covers(event, finding)))
  // The latest open finding, where a finding with no time counts as the latest.
  const obligation = open.reduce<Event | null>(
    (last, finding) => (last === null || (last.at !== null && (finding.at === null || finding.at > last.at)) ? finding : last),
    null,
  )

  const lastReview = latest(events.map((event) => event.at))
  const lastHeadReview = latest(events.filter((event) => same(event.commit, head)).map((event) => event.at))
  const current = limits
    .filter((limit) => limit.heads.includes(head) && limit.at !== null && (lastHeadReview === null || limit.at > lastHeadReview))
    .sort((a, b) => (b.at ?? 0) - (a.at ?? 0))[0]
  const lastLimit = latest(limits.map((limit) => limit.at))
  const answered = latest([lastReview, lastLimit])
  const requestedAt = latest(
    all.filter((comment) => /^@coderabbitai\s+(full\s+)?review\b/i.test(text(comment.body).trim())).map((comment) => time(comment.created_at)),
  )

  return {
    owed: obligation !== null ? 'fix' : reviews.length > 0 || events.length > 0 ? 'none' : 'first',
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
