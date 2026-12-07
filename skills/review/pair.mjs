#!/usr/bin/env node
// Combines a before and an after screenshot into one labelled side-by-side PNG,
// with optional crop and highlight boxes, so a pull request reader compares
// them in one image.
//
// Usage, from the checkout whose Playwright it should use:
//   node pair.mjs <out.png> <before.png> <after.png>
//     [--crop x,y,w,h] [--mark x,y,w,h] [--mark-before x,y,w,h] [--mark-after x,y,w,h]
// Coordinates are pixels of the source screenshots. --crop applies to both.
// --mark draws a box on both images; --mark-before and --mark-after draw on one.
// Each mark flag may repeat.
import { createRequire } from 'node:module'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'

const args = process.argv.slice(2)
const [out, before, after] = args
if (!out || !before || !after) {
  console.error('usage: node pair.mjs <out.png> <before.png> <after.png> [--crop x,y,w,h] [--mark x,y,w,h]')
  process.exit(2)
}

const rect = (s) => {
  const parts = s.split(',')
  const r = parts.map(Number)
  const bad = parts.length !== 4 || parts.some((p) => p.trim() === '') || r.some((n) => !Number.isFinite(n))
  if (bad || r[2] <= 0 || r[3] <= 0) throw new Error(`not x,y,w,h with a positive width and height: ${s}`)
  return r
}
let crop
const marks = { before: [], after: [] }
for (let i = 3; i < args.length; i += 2) {
  const flag = args[i]
  const value = args[i + 1]
  if (value === undefined) throw new Error(`${flag} needs x,y,w,h`)
  if (flag === '--crop') crop = rect(value)
  else if (flag === '--mark') { marks.before.push(rect(value)); marks.after.push(rect(value)) }
  else if (flag === '--mark-before') marks.before.push(rect(value))
  else if (flag === '--mark-after') marks.after.push(rect(value))
  else throw new Error(`unknown flag ${flag}`)
}

const [cx, cy, cw, ch] = crop ?? [0, 0, 0, 0]
const panel = (label, file, boxes) => {
  const src = 'data:image/png;base64,' + readFileSync(file).toString('base64')
  const size = crop ? `width:${cw}px;height:${ch}px;` : ''
  const overlays = boxes
    .map(([x, y, w, h]) => `<div style="position:absolute;left:${x - cx}px;top:${y - cy}px;width:${w}px;height:${h}px;border:3px solid #e8590c;border-radius:6px;box-sizing:border-box"></div>`)
    .join('')
  return `<figure style="margin:0"><figcaption style="margin:0 0 10px">${label}</figcaption>
<div style="position:relative;overflow:hidden;outline:1px solid #ccc;${size}">
<img src="${src}" style="display:block;margin:${-cy}px 0 0 ${-cx}px">${overlays}</div></figure>`
}
const html = `<!doctype html><html><body style="margin:0;background:#fff;font:600 22px -apple-system,Helvetica,Arial,sans-serif">
<div id="pair" style="display:inline-flex;gap:24px;padding:16px;align-items:flex-start">
${panel('Before', before, marks.before)}${panel('After', after, marks.after)}</div></body></html>`

const require = createRequire(join(process.cwd(), 'package.json'))
let playwright
for (const name of ['playwright', '@playwright/test']) {
  try {
    playwright = require(name)
    break
  } catch {
    // Try the next package name.
  }
}
if (!playwright) {
  console.error('pair.mjs needs playwright or @playwright/test in this checkout. Without either, run: npm i -g playwright, then NODE_PATH="$(npm root -g)" node pair.mjs ...')
  process.exit(3)
}
const { chromium } = playwright
// The checkout's Playwright may not have its own browser downloaded, so fall back to installed Chrome.
const firstLine = (e) => String(e?.message ?? e).split('\n')[0]
const browser = await chromium.launch().catch((own) =>
  chromium.launch({ channel: 'chrome' }).catch((chrome) => {
    throw new Error(`no browser. Playwright's: ${firstLine(own)} Chrome: ${firstLine(chrome)} Install Playwright's chromium browser, or Google Chrome.`)
  }),
)
try {
  const page = await browser.newPage({ deviceScaleFactor: 1 })
  await page.setContent(html)
  await page.locator('#pair').screenshot({ path: out })
} finally {
  await browser.close()
}
console.log(out)
