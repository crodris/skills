// check-version-bumps.ts - fails when the commits since <base> change files of a
// plugin whose version in .claude-plugin/marketplace.json is the same as on <base>.
// A plugin's files are the skill folders its "skills" list names, or its whole
// source folder when it has no list, such as a mod under mods/. Folders it claimed
// on <base> count too, and a folder it claims on only one side counts as changed,
// so adding, removing, or moving a skill needs a new version.
// A plugin that <base> does not have yet needs no new version.
//
// Usage: node bin/check-version-bumps.ts <base>
import { execFileSync } from 'node:child_process'
import { posix } from 'node:path'

const MARKETPLACE = '.claude-plugin/marketplace.json'

type Plugin = { name: string; version: string; folders: string[] }

const git = (...args: string[]) => execFileSync('git', args, { encoding: 'utf8' })

// No trailing slash, so `${folder}/` matches exactly the files inside it.
const folder = (path: string) => posix.normalize(path).replace(/\/+$/, '')

function parsePlugin(entry: unknown): Plugin {
  if (typeof entry !== 'object' || entry === null) throw new Error(`${MARKETPLACE} has a plugin entry that is not an object`)
  // Parsed JSON: each field reads as unknown and is narrowed below.
  const { name, version, source, skills } = entry as Record<string, unknown>
  if (typeof name !== 'string' || typeof version !== 'string' || typeof source !== 'string') {
    throw new Error(`${MARKETPLACE} has a plugin entry without a string name, version, and source`)
  }
  if (skills === undefined) return { name, version, folders: [folder(source)] }
  if (!Array.isArray(skills) || !skills.every((skill) => typeof skill === 'string')) {
    throw new Error(`${MARKETPLACE}: plugin ${name} has a "skills" list that is not all strings`)
  }
  return { name, version, folders: skills.map((skill) => folder(posix.join(source, skill))) }
}

function plugins(commit: string): Plugin[] {
  const data: unknown = JSON.parse(git('show', `${commit}:${MARKETPLACE}`))
  if (typeof data !== 'object' || data === null || !('plugins' in data) || !Array.isArray(data.plugins)) {
    throw new Error(`${MARKETPLACE} at ${commit} has no "plugins" list`)
  }
  return data.plugins.map(parsePlugin)
}

const base = process.argv[2]
if (!base) {
  console.error('usage: node bin/check-version-bumps.ts <base>')
  process.exit(2)
}

const forkPoint = git('merge-base', base, 'HEAD').trim()
// -z prints paths with non-ASCII characters as they are, not quoted.
const changed = git('diff', '--name-only', '--no-renames', '-z', forkPoint, 'HEAD').split('\0').filter(Boolean)
const basePlugins = new Map(plugins(forkPoint).map((plugin) => [plugin.name, plugin]))

let failed = false
for (const plugin of plugins('HEAD')) {
  const before = basePlugins.get(plugin.name)
  const folders = [...plugin.folders, ...(before?.folders ?? [])]
  const claimed = before
    ? folders.filter((dir) => !before.folders.includes(dir) || !plugin.folders.includes(dir))
    : []
  const paths = [
    ...changed.filter((file) => folders.some((dir) => file.startsWith(`${dir}/`))),
    ...claimed.map((dir) => `${dir}/`),
  ]
  if (paths.length === 0) continue
  if (before?.version === plugin.version) {
    failed = true
    console.error(`${plugin.name}: ${paths.length} path(s) changed but the version is still ${plugin.version}, such as ${paths[0]}.`)
    console.error(`  Update its "version" in ${MARKETPLACE} and run bin/sync-versions.sh.`)
  } else {
    console.log(`ok: ${plugin.name} changed and has version ${plugin.version}`)
  }
}
if (failed) process.exit(1)
console.log('Every changed plugin has a new version.')
