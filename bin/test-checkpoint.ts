import { strict as assert } from 'node:assert'
import { spawnSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'

const script = resolve(process.argv[1], '../../skills/full-send/checkpoint.ts')
function check(expected: string, ...args: string[]) {
  const result = spawnSync(process.execPath, [script, ...args], { encoding: 'utf8' })
  assert.equal(result.stdout.trim(), expected, result.stderr || args.join(' '))
  assert.equal(result.status, expected.startsWith('BLOCKED') ? 2 : 0)
}

// A skill looks up the latest release of a model family, since a pinned id goes out of date.
const pinned = spawnSync('git', ['grep', '-nE', 'model: "[^"]*[0-9]|(claude-[a-z]+|gpt|gemini)-[0-9]', '--', 'skills'], { cwd: resolve(script, '../../..'), encoding: 'utf8' })
assert.equal(pinned.status, 1, 'A skill pins a model id. Resolve it as skills/review-loop/models.md does.\n' + pinned.stdout + pinned.stderr)

// A council round once reused the ids an earlier round looked up, after a newer model had shipped.
const council = readFileSync(resolve(script, '../../council/SKILL.md'), 'utf8')
assert.match(council, /`refresh: true`.*\s+Do this again before every round,.* use only the IDs it returns\./, 'The council skill no longer looks models up again before every round.')

const sha = '60b8a140946782b10e818050437799260eacfcc0'
const round = ['reports', 'Review', sha, 'fable@f+astra@a']
const astra = 'astra:Review:' + sha + '@a'
const fable = 'fable:Review:' + sha + '@f'

// The shipping agent returned after Astra finished. Fable arrived on an empty continuation.
check('BLOCKED missing fable', ...round, astra)
check('COMPLETE', ...round, astra, fable)
check('BLOCKED missing fable,astra', ...round)
check('BLOCKED unexpected report', ...round, astra, astra)
check('BLOCKED unexpected report', ...round, astra, fable.replace(sha, 'a'.repeat(40)))
check('BLOCKED unexpected report', ...round, astra, fable.replace('Review', 'Confirm'))
check('BLOCKED unexpected report', ...round, astra, fable, 'opus:Review:' + sha + '@o')
check('COMPLETE', 'reports', 'Confirm', sha, 'opus@o', 'opus:Confirm:' + sha + '@o')
check('BLOCKED unexpected report', ...round, astra, fable + '-prior')
for (const invalid of ['', 'other@f', 'astra@', 'astra', 'astra@a@b', 'fable@f+astra@f']) {
  check('BLOCKED invalid round', 'reports', 'Review', sha, invalid)
}
check('BLOCKED invalid round', 'reports', 'Review', sha, 'fable@f+fable@b')
check('BLOCKED invalid round', 'reports', 'Review', sha.slice(0, 7), 'astra@a')
check('BLOCKED invalid round', 'reports', 'Other', sha, 'astra@a')

check('BLOCKED invalid checkpoint', 'reports', 'Review', sha)
check('BLOCKED invalid checkpoint', 'other', 'fix', '0', 'completed', 'result_available', 'missing')
const recovery = ['recover', 'triage', '0']
check('RESUME 1 triage', ...recovery, 'completed', 'result_available', 'missing')
check('RESUME 2 fix', 'recover', 'fix', '1', 'completed', 'result_available', 'missing')
check('BLOCKED recovery limit', 'recover', 'fix', '2', 'completed', 'result_available', 'missing')
for (const work of ['waiting_for_children', 'working', 'unknown']) {
  check('STOP', ...recovery, 'completed', work, 'missing')
}
for (const state of ['pending', 'cancelled', 'interrupted', 'failed']) {
  check('STOP', ...recovery, state, 'result_available', 'missing')
}
for (const result of ['pr', 'merged', 'blocked', 'hold', 'quick', 'approval', 'scheduled', 'unknown']) {
  check('STOP', ...recovery, 'completed', 'result_available', result)
}
check('BLOCKED invalid checkpoint', 'recover', 'fix', '-1', 'completed', 'result_available', 'missing')
check('BLOCKED invalid checkpoint', 'recover', 'guess', '0', 'completed', 'result_available', 'missing')
check('BLOCKED invalid checkpoint', ...recovery, 'completed', 'result_available', 'missing', 'extra')
check('BLOCKED invalid checkpoint', 'unknown')
console.log('Reviewer, recovery, and model id checks passed')
