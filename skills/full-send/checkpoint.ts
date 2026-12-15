// Only dispatch metadata crosses the command line. The caller reads the reports.
function block(reason: string): never {
  console.log('BLOCKED ' + reason)
  process.exit(2)
}

function reports([role, sha, roster, ...receipts]: string[]) {
  const missing = new Map<string, string>()
  const calls = new Set<string>()
  if (!['Review', 'Confirm'].includes(role) || !/^[a-f0-9]{40}$/.test(sha)) block('invalid round')
  for (const entry of roster.split('+')) {
    const [model, id] = entry.split('@')
    if (!['fable', 'astra', 'neon', 'opus'].includes(model) || !id || entry !== `${model}@${id}` ||
        missing.has(model) || calls.has(id)) block('invalid round')
    missing.set(model, `${model}:${role}:${sha}@${id}`)
    calls.add(id)
  }
  for (const receipt of receipts) {
    const model = receipt.split(':')[0]
    if (receipt !== missing.get(model)) block('unexpected report')
    missing.delete(model)
  }
  if (missing.size) block('missing ' + [...missing.keys()].join(','))
  return 'COMPLETE'
}

function checkpoint([action, ...args]: string[]) {
  if (action === 'reports' && args.length >= 3) return reports(args)
  const [step, count, status, workState, outcome] = args
  if (action !== 'recover' || args.length !== 5 ||
      !['settle', 'prove', 'simplify', 'review', 'triage', 'fix', 'confirm', 'push', 'file-pr', 'babysit', 'land'].includes(step) ||
      !/^\d+$/.test(count)) block('invalid checkpoint')
  if (status !== 'completed' || workState !== 'result_available' || outcome !== 'missing') return 'STOP'
  if (Number(count) >= 2) block('recovery limit')
  return `RESUME ${Number(count) + 1} ${step}`
}

console.log(checkpoint(process.argv.slice(2)))
