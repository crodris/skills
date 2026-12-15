import { readFile, stat } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { homedir, tmpdir } from 'node:os'
import { join, parse } from 'node:path'
import { parseArgs } from 'node:util'
import { isMainThread, parentPort, Worker, workerData } from 'node:worker_threads'
import type { Browser } from 'playwright-core'
import { site } from './source.ts'

type Options = { mode: string, input: string, theme?: 'dark' | 'light', screenshot?: string }

function styles(withHidden: boolean) {
  function pixels(value: string) {
    if (!/^-?\d+(\.\d+)?px$/.test(value)) return null
    return Math.min(4096, Math.max(-4096, Number(parseFloat(value).toFixed(3))))
  }
  // Computed colors keep forms such as oklch(), so Chrome paints each distinct value once to read it as sRGB.
  const paint = Object.assign(document.createElement('canvas'), { width: 1, height: 1 }).getContext('2d', { willReadFrequently: true })
  if (!paint) throw new Error()
  const hexes = new Map<string, string | null>()
  const color = (value: string) => {
    let hex = hexes.get(value)
    if (hex === undefined) {
      paint.clearRect(0, 0, 1, 1)
      paint.fillStyle = value
      paint.fillRect(0, 0, 1, 1)
      const [r, g, b, alpha] = paint.getImageData(0, 0, 1, 1).data
      hex = alpha === 255 ? '#' + [r, g, b].map(n => n.toString(16).padStart(2, '0')).join('') : null
      hexes.set(value, hex)
    }
    return hex
  }
  function common<T extends string | number>(values: (T | null)[], weights?: number[]) {
    const counts = new Map<T, number>()
    values.forEach((v, index) => {
      const weight = weights?.[index] ?? 1
      if (v !== null && weight > 0) counts.set(v, (counts.get(v) ?? 0) + weight)
    })
    return [...counts].sort((a, b) => b[1] - a[1]).slice(0, 8).map(([v]) => v)
  }

  for (const animation of document.getAnimations()) {
    if (Number.isFinite(animation.effect?.getComputedTiming().endTime) && animation.playbackRate > 0) animation.finish()
  }
  const elements = document.querySelectorAll('html, body, body *')
  const laidOut = Array.from(elements).slice(0, 2000).filter(el => {
    const rect = el.getBoundingClientRect()
    return rect.width > 0 && rect.height > 0 && rect.right > 0 && rect.left < innerWidth &&
      el.checkVisibility({ visibilityProperty: true })
  })
  const visible = laidOut.filter(el => el.checkVisibility({ opacityProperty: true }))
  const all = visible.map(el => getComputedStyle(el))
  function textLength(el: Element) {
    return Array.from(el.childNodes).reduce((n, child) => n + (child instanceof Text ? child.length : 0), 0)
  }
  const lengths = visible.map(textLength)
  const areas = visible.map(el => {
    const box = el.getBoundingClientRect()
    return Math.min(box.width, innerWidth) * Math.min(box.height, innerHeight)
  })
  const roles = ['body', 'header', 'nav', 'main', 'h1', 'h2', 'p', 'button', 'a', 'input', 'footer']
  function example(role: string, element: Element) {
    const style = getComputedStyle(element)
    const rect = element.getBoundingClientRect()
    const fonts = ['system-ui', 'sans-serif', 'serif', 'monospace', 'cursive', 'Georgia', 'Arial', 'Helvetica', 'Inter']
    const families = style.fontFamily.split(',').map(f => f.trim().replace(/["']/g, ''))
    const family = families.find(f => fonts.includes(f)) ?? 'unknown'
    return {
      role, family, size: pixels(style.fontSize), lineHeight: pixels(style.lineHeight),
      tracking: pixels(style.letterSpacing), weight: Math.round(Number(style.fontWeight)) || null,
      ink: color(style.color), fill: color(style.backgroundColor), radius: pixels(style.borderTopLeftRadius),
      padding: [pixels(style.paddingTop), pixels(style.paddingRight), pixels(style.paddingBottom), pixels(style.paddingLeft)],
      x: Math.min(4096, Math.max(-4096, Math.round(rect.x))), width: Math.min(4096, Math.round(rect.width)),
      layout: ['flex', 'grid', 'block', 'inline', 'inline-flex'].find(v => v === style.display) ?? 'other',
    }
  }
  const examples = roles.flatMap(role => {
    const element = visible.find(el => el.matches(role))
    return element ? [example(role, element)] : []
  })
  const actionFills = new Set<string>()
  for (const el of visible) {
    if (!el.matches('a, button, [role="button"]')) continue
    const fill = color(getComputedStyle(el).backgroundColor)
    if (!fill || actionFills.has(fill)) continue
    actionFills.add(fill)
    examples.push(example('filled-action', el))
    if (actionFills.size === 2) break
  }
  const hidden = withHidden ? laidOut.filter(el => !el.checkVisibility({ opacityProperty: true })) : []
  const tentative = {
    sizes: common(hidden.map(el => pixels(getComputedStyle(el).fontSize) || null), hidden.map(textLength)),
    examples: roles.flatMap(role => {
      const element = hidden.find(el => el.matches(role))
      if (!element) return []
      const { family, size, lineHeight, tracking, weight } = example(role, element)
      return [{ role, family, size, lineHeight, tracking, weight }]
    }),
  }
  const fills = common(all.map(s => color(s.backgroundColor)), areas)
  const probe = document.createElement('i')
  probe.style.background = 'Canvas'
  document.documentElement.append(probe)
  const canvas = color(getComputedStyle(probe).backgroundColor)
  probe.remove()
  // Sample the first screen. Repeated panels below it can dominate the full-page palette.
  const ground = color(getComputedStyle(document.documentElement).backgroundColor) ??
    color(getComputedStyle(document.body).backgroundColor) ?? canvas
  const samples = []
  for (const x of [0.1, 0.3, 0.5, 0.7, 0.9]) {
    for (const y of [0.1, 0.3, 0.5, 0.7, 0.9]) {
      const layers = document.elementsFromPoint(innerWidth * x, innerHeight * y)
      const top = layers.find(el => el.checkVisibility({ opacityProperty: true }) && color(getComputedStyle(el).backgroundColor))
      samples.push(top ? color(getComputedStyle(top).backgroundColor) : ground)
    }
  }
  return {
    viewport: innerWidth, backdrop: common(samples)[0] ?? ground, examples, tentative,
    incomplete: elements.length > 2000 || examples.every(e => e.role === 'body') ||
      Array.from(document.querySelectorAll('link[rel~="stylesheet"]')).some(link => link instanceof HTMLLinkElement && !link.sheet),
    sizes: common(all.map(s => pixels(s.fontSize) || null), lengths),
    fills,
    ink: common(all.map(s => color(s.color)), lengths),
    radii: common(all.map(s => pixels(s.borderTopLeftRadius)).filter(v => v !== 0)),
    spacing: common(all.flatMap(s => [s.rowGap, s.columnGap, s.paddingTop, s.paddingLeft, s.marginBottom])
      .map(pixels).filter(v => v !== 0)),
  }
}

async function palette(data: string) {
  const img = new Image()
  img.src = data
  await img.decode()
  const canvas = document.createElement('canvas')
  canvas.width = canvas.height = 128
  const ctx = canvas.getContext('2d')
  if (!ctx) throw new Error()
  ctx.drawImage(img, 0, 0, 128, 128)
  const pixels = ctx.getImageData(0, 0, 128, 128).data
  const counts = new Map<string, number>()
  for (let i = 0; i < pixels.length; i += 4) {
    if (pixels[i + 3] < 128) continue
    const hex = '#' + [pixels[i], pixels[i+1], pixels[i+2]].map(n => n.toString(16).padStart(2, '0')).join('')
    counts.set(hex, (counts.get(hex) ?? 0) + 1)
  }
  const colors: string[] = []
  for (const [hex] of [...counts].sort((a, b) => b[1] - a[1])) {
    const similar = colors.some(prev => [1, 3, 5].every(i =>
      Math.abs(parseInt(prev.slice(i, i + 2), 16) - parseInt(hex.slice(i, i + 2), 16)) < 20))
    if (!similar) colors.push(hex)
    if (colors.length === 8) break
  }
  if (!colors.length) throw new Error()
  return { width: img.naturalWidth, height: img.naturalHeight, colors }
}

function scheme(hex: string | null) {
  if (!hex) return null
  const [r, g, b] = [1, 3, 5].map(i => {
    const c = parseInt(hex.slice(i, i + 2), 16) / 255
    return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
  })
  return 0.2126 * r + 0.7152 * g + 0.0722 * b < 0.18 ? 'dark' : 'light'
}

async function image(browser: Browser, input: string) {
  const info = await stat(input)
  if (!info.isFile() || info.size > 12_000_000) throw new Error()
  const bytes = await readFile(input)
  const mime = bytes.subarray(0, 8).equals(Buffer.from('89504e470d0a1a0a', 'hex')) ? 'png' :
    bytes.subarray(0, 3).equals(Buffer.from('ffd8ff', 'hex')) ? 'jpeg' : null
  if (!mime) throw new Error()
  const context = await browser.newContext({ javaScriptEnabled: false, offline: true })
  const shot = await (await context.newPage()).evaluate(palette, 'data:image/' + mime + ';base64,' + bytes.toString('base64'))
  return { ...shot, scheme: scheme(shot.colors[0]) }
}

async function measure(browser: Browser, { mode, input, theme, screenshot }: Options) {
  if (mode === 'image') return image(browser, input)
  const shot = screenshot === undefined ? undefined : await image(browser, screenshot)
  if (mode !== 'site') {
    const info = await stat(input)
    if (!info.isFile() || info.size > 12_000_000) throw new Error()
  }
  const context = await browser.newContext({
    javaScriptEnabled: false, serviceWorkers: 'block', offline: true, acceptDownloads: false, reducedMotion: 'reduce',
    colorScheme: theme ?? 'light',
  })
  const page = await context.newPage()
  const source = mode === 'site' ? await site(input) : {
    url: new URL('https://reference.invalid/'), html: await readFile(input, 'utf8'), stylesheet: undefined,
  }
  let served = false
  let missingSheet = false
  await context.route('**/*', async route => {
    const req = route.request()
    if (!served && req.resourceType() === 'document' && req.url() === source.url.href) {
      served = true
      return route.fulfill({
        contentType: 'text/html; charset=utf-8', body: source.html,
        headers: { 'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline' 'self'; base-uri 'none'; form-action 'none'" },
      })
    }
    if (req.resourceType() === 'stylesheet') {
      const css = await source.stylesheet?.(new URL(req.url())).catch(() => undefined)
      if (css !== undefined) return route.fulfill({ contentType: 'text/css', body: css })
      missingSheet = true
    }
    return route.abort()
  })
  await page.goto(source.url.href, { waitUntil: 'load', timeout: 15000 })
  const screens = []
  for (const [width, height] of [[1440, 900], [390, 844]]) {
    await page.setViewportSize({ width, height })
    const { tentative, ...screen } = await page.evaluate(styles, shot !== undefined)
    if (screen.examples.length === 0 && !(tentative.sizes.length && tentative.examples.length)) throw new Error()
    const incomplete = missingSheet || screen.incomplete
    const measured = scheme(screen.backdrop)
    screens.push({
      ...screen, incomplete, scheme: measured,
      ...(theme && { schemeMismatch: measured !== theme }),
      ...(incomplete && tentative.sizes.length && { tentative }),
    })
  }
  if (!shot) return { theme, screens }
  const [desktop, phone] = screens
  const target = shot.width > shot.height ? desktop : phone
  return { theme, screens, screenshot: { ...shot, schemeMismatch: shot.scheme !== target.scheme } }
}

function browserEnvironment(): Record<string, string> {
  if (process.platform !== 'win32') return {}
  const home = homedir()
  return { HOMEDRIVE: parse(home).root, LOCALAPPDATA: join(home, 'AppData', 'Local'), TEMP: tmpdir() }
}

async function run() {
  const { playwright, options }: { playwright: string, options: Options } = workerData
  const { chromium }: typeof import('playwright-core') = createRequire(import.meta.url)(playwright)
  const browser = await chromium.launch({ channel: 'chrome', chromiumSandbox: true, env: browserEnvironment() })
  try {
    return await measure(browser, options)
  } finally {
    await browser.close()
  }
}

function options(): Options | undefined {
  try {
    const { values, positionals: [mode, input, ...extra] } = parseArgs({
      allowPositionals: true, options: { theme: { type: 'string' }, screenshot: { type: 'string' } },
    })
    const { theme, screenshot } = values
    if (!['site', 'html', 'image'].includes(mode) || !input || extra.length) return
    if (theme !== undefined && theme !== 'dark' && theme !== 'light') return
    if (mode === 'image' && (theme || screenshot !== undefined)) return
    return { mode, input, theme, screenshot }
  } catch {
    return
  }
}

function main() {
  const parsed = options()
  if (!parsed) {
    console.error('Usage: node measure.ts site <https-url> | html <saved-file> [--theme dark|light] [--screenshot <png-or-jpeg>]')
    console.error('       node measure.ts image <png-or-jpeg>')
    process.exitCode = 2
    return
  }
  const worker = new Worker(new URL(import.meta.url), {
    workerData: { playwright: createRequire(import.meta.url).resolve('playwright-core'), options: parsed },
    env: browserEnvironment(), stdout: true, stderr: true,
  })
  worker.stdout.resume()
  worker.stderr.resume()
  worker.once('message', result => console.log(JSON.stringify(result)))
  worker.once('error', failed)
}

function failed() {
  console.error('Measurement failed. Check the source, Node, playwright-core and Chrome. No reference content returned.')
  process.exitCode = 1
}

if (isMainThread) {
  try { main() } catch { failed() }
} else {
  run().then(result => parentPort?.postMessage(result))
}
