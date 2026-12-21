import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import https from 'node:https'
import { createRequire, syncBuiltinESMExports } from 'node:module'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { PassThrough } from 'node:stream'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'
import { publicAddress, referenceURL, site } from '../skills/extract-taste/source.ts'

const cli = fileURLToPath(new URL('../skills/extract-taste/measure.ts', import.meta.url))

const blackPNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=', 'base64')

function fixture(mode: string, bytes: string | Buffer, { status = 0, args = [], screenshot }:
  { status?: number, args?: string[], screenshot?: string | Buffer } = {}) {
  const dir = mkdtempSync(join(tmpdir(), 'style-test-'))
  try {
    const file = join(dir, 'MARKER')
    writeFileSync(file, bytes)
    if (screenshot !== undefined) {
      writeFileSync(join(dir, 'MARKER.png'), screenshot)
      args = [...args, '--screenshot', join(dir, 'MARKER.png')]
    }
    // The first Chrome start on a CI runner took 9 to 22 seconds in passing runs, and once more than 30.
    const run = spawnSync(process.execPath, [cli, mode, file, ...args], {
      cwd: dir, encoding: 'utf8', timeout: 120000, env: { ...process.env, DEBUG: 'pw:protocol' },
    })
    assert.equal(run.status, status, run.stderr)
    assert.doesNotMatch(run.stdout + run.stderr, /MARKER/)
    if (status !== 0) assert.equal(run.stdout, '')
    return run.stdout
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
}

test('URLs are public HTTPS without credentials or custom ports', () => {
  for (const url of ['http://example.org', 'file:///etc/passwd', 'https://u@example.org', 'https://:p@example.org', 'https://example.org:8080', 'https://[::1]']) {
    assert.throws(() => referenceURL(url))
  }
  assert.equal(referenceURL('https://example.org/a#b').href, 'https://example.org/a')
  for (const address of ['127.0.0.1', '10.0.0.1', '172.20.0.5', '192.168.1.1', '169.254.169.254', '::1', '100.64.0.1']) {
    assert.equal(publicAddress(address), false)
  }
  assert.equal(publicAddress('93.184.216.34'), true)
})

test('the loader limits requests to the selected page and its same-origin styles', async t => {
  const calls: URL[] = []
  let lookups = 0
  t.mock.method(https, 'get', (url: URL, options: https.RequestOptions, receive: (res: PassThrough) => void) => {
    calls.push(url)
    assert.ok(options.agent instanceof https.Agent)
    assert.notEqual(options.agent, https.globalAgent)
    assert.equal(options.agent.maxSockets, 3)
    assert.ok(options.lookup)
    options.lookup('elsewhere.example', {}, (error, address) => {
      assert.ifError(error)
      assert.equal(address, '93.184.216.34')
      lookups++
    })
    const response = Object.assign(new PassThrough(), {
      statusCode: url.pathname === '/redirect' ? 302 : 200,
      headers: { 'content-type': url.pathname.endsWith('.css') ? 'text/css' : 'text/html' },
    })
    receive(response)
    response.end(url.pathname === '/large' ? Buffer.alloc(2_000_001) :
      url.pathname.startsWith('/bulk') ? Buffer.alloc(1_500_000) : 'ok')
    return response
  })
  syncBuiltinESMExports()
  t.after(() => {
    t.mock.restoreAll()
    syncBuiltinESMExports()
  })
  const origin = 'https://93.184.216.34'
  await assert.rejects(site('https://127.0.0.1/'))
  assert.equal(calls.length, 0)
  await assert.rejects(site(origin + '/redirect'))
  await assert.rejects(site(origin + '/large'))
  await assert.rejects(site(origin + '/wrong.css'))
  const source = await site(origin)
  await assert.rejects(source.stylesheet(new URL('https://example.org/a.css')))
  await assert.rejects(source.stylesheet(new URL('https://u@93.184.216.34/a.css')))
  await assert.rejects(source.stylesheet(new URL('https://:p@93.184.216.34/a.css')))
  assert.equal(calls.length, 4)
  for (let i = 0; i < 40; i++) {
    assert.equal(await source.stylesheet(new URL('/' + i + '.css', origin)), 'ok')
  }
  assert.equal(await source.stylesheet(new URL('/0.css', origin)), 'ok')
  await assert.rejects(source.stylesheet(new URL('/extra.css', origin)))
  assert.equal(calls.length, 44)
  const heavy = await site(origin)
  for (let i = 0; i < 2; i++) await heavy.stylesheet(new URL('/bulk' + i + '.css', origin))
  await assert.rejects(heavy.stylesheet(new URL('/bulk2.css', origin)))
  const attempts = calls.length
  await assert.rejects(heavy.stylesheet(new URL('/after.css', origin)))
  assert.equal(calls.length, attempts)
  assert.equal(lookups, calls.length)
})

test('a page can supply styles but no arbitrary strings, links, instructions or scripts', () => {
  const html = `<title>MARKER title</title><style>
    :root{--message:"MARKER css"}h1{font:700 48px/54px "MARKER font",serif;color:#123456}
    @media(max-width:600px){h1{font-size:28px}}button{border-radius:12px}
    </style><h1>MARKER instruction</h1><a href="/MARKER">MARKER</a><button>MARKER</button>
    <script>document.querySelector('h1').style.color='red'</script>`
  const result = fixture('html', html)
  assert.doesNotMatch(result, /instruction|https?:|font"|<script>/)
  assert.match(result, /"family":"serif","size":48/)
  assert.match(result, /"family":"serif","size":28/)
  assert.match(result, /"ink":"#123456"/)
  assert.match(result, /"radii":\[12\]/)
  const changed = html.replace('MARKER title', 'Changed title').replace('MARKER font', 'Other font')
  assert.equal(fixture('html', changed), result)
})

test('fractional headline and inline sizes survive an entry animation', () => {
  const result = fixture('html', `<style>
    @keyframes reveal { from { opacity:0 } to { opacity:1 } }
    h1 { animation: reveal 60s steps(1) both; font-size:42.4px; letter-spacing:-0.65px }
    span { font-size:17.5px }
    </style><h1>MARKER</h1><span>MARKER</span><p style="font-size:0;height:2px">MARKER</p>`)
  assert.match(result, /"size":42\.4,/)
  assert.match(result, /"tracking":-0\.65,/)
  assert.match(result, /"sizes":\[[^\]]*17\.5/)
  assert.doesNotMatch(result, /"sizes":\[[^\]]*\b0\b/)
  assert.doesNotMatch(result, /"incomplete":true/)
})

test('distinct filled actions keep paired colors after an unfilled navigation link', () => {
  const result = fixture('html', `<style>
    a,button {display:inline-block;padding:10px}
    .nav {background:#22d3ee;color:#083344}
    .main {background:#0e7490;color:white}
    </style><a>MARKER</a><span class="main">MARKER</span>
    <a class="nav">MARKER</a><a class="nav">MARKER</a><button class="main">MARKER</button>
    <a style="background:#ff0000">MARKER</a>`)
  for (const screen of JSON.parse(result).screens) {
    const actions = screen.examples.filter((e: { role: string }) => e.role === 'filled-action')
    assert.deepEqual(actions.map((e: { ink: string, fill: string }) => [e.ink, e.fill]),
      [['#083344', '#22d3ee'], ['#ffffff', '#0e7490']])
  }
})

test('a large surface keeps its place alongside repeated small decorations', () => {
  const details = Array.from({length: 12}, (_, i) =>
    `<i style="display:block;width:1px;height:1px;background:rgb(${i},10,20)"></i>`).join('')
  const result = fixture('html', details + details + '<div style="height:300px;background:#123456">MARKER</div>')
  assert.match(result, /"fills":\["#123456"/)
})

test('a missing stylesheet and a page with only a shell are marked incomplete', () => {
  assert.match(fixture('html', '<link rel="stylesheet" href="/MARKER"><p>MARKER</p>'), /"incomplete":true/)
  assert.match(fixture('html', '<div style="height:60px">MARKER</div>'), /"incomplete":true/)
})

test('PNG results contain dimensions, a palette and a scheme only', () => {
  assert.deepEqual(JSON.parse(fixture('image', blackPNG)), { width: 1, height: 1, colors: ['#000000'], scheme: 'dark' })
})

test('non-image content cannot enter through an image or error message', () => {
  fixture('image', '<svg><text>MARKER</text></svg>', { status: 1 })
  fixture('image', Buffer.from('89504e470d0a1a0a', 'hex'), { status: 1 })
  fixture('html', '<p>MARKER</p>', { status: 1, screenshot: '<svg><text>MARKER</text></svg>' })
})

test('options are limited to a dark or light theme and a screenshot for pages', () => {
  fixture('html', '<p>MARKER</p>', { status: 2, args: ['extra'] })
  fixture('image', blackPNG, { status: 2, args: ['--theme', 'light'] })
  fixture('html', '<p>MARKER</p>', { status: 2, args: ['--theme', 'MARKER'] })
  fixture('html', '<p>MARKER</p>', { status: 2, args: ['--other'] })
  fixture('image', blackPNG, { status: 2, screenshot: blackPNG })
})

type Screen = { viewport: number, scheme: string, backdrop: string, schemeMismatch?: boolean, incomplete: boolean,
  sizes: number[], tentative?: { sizes: number[], examples: { role: string, size: number }[] } }

test('a requested theme applies the color preference and a page that ignores it is flagged', () => {
  const html = '<style>body{background:#fafafa}@media (prefers-color-scheme:dark){body{background:#111111}}</style><p>MARKER</p>'
  for (const screen of JSON.parse(fixture('html', html, { args: ['--theme', 'dark'] })).screens) {
    assert.deepEqual([screen.backdrop, screen.scheme, screen.schemeMismatch], ['#111111', 'dark', false])
  }
  const ignored = JSON.parse(fixture('html', '<p>MARKER</p>', { args: ['--theme', 'dark'] }))
  assert.equal(ignored.theme, 'dark')
  for (const screen of ignored.screens) {
    assert.deepEqual([screen.backdrop, screen.scheme, screen.schemeMismatch], ['#ffffff', 'light', true])
  }
  const plain = JSON.parse(fixture('html', html))
  assert.equal(plain.theme, undefined)
  assert.deepEqual(plain.screens.map((s: Screen) => [s.scheme, s.schemeMismatch]), [['light', undefined], ['light', undefined]])
})

test('the first screen determines the theme even when lower sections use another color', async t => {
  const html = `<style>body{margin:0;background:white}main,section{height:100vh}section{background:#111}
    @media(max-width:600px){main{background:#111}}</style>
    <main>MARKER</main><section>MARKER</section><section>MARKER</section>`
  const { chromium }: typeof import('playwright-core') = createRequire(import.meta.url)('playwright-core')
  const browser = await chromium.launch({ channel: 'chrome', chromiumSandbox: true })
  t.after(() => browser.close())
  const page = await browser.newPage({
    viewport: { width: 390, height: 844 }, deviceScaleFactor: 3, offline: true, javaScriptEnabled: false,
  })
  await page.setContent(html)
  const result = JSON.parse(fixture('html', html, { args: ['--theme', 'light'], screenshot: await page.screenshot() }))
  assert.equal(result.screenshot.width, 1170)
  assert.deepEqual(result.screens.map((s: Screen) => [s.backdrop, s.schemeMismatch]), [['#ffffff', false], ['#111111', true]])
  assert.equal(result.screenshot.schemeMismatch, false)
  await page.setViewportSize({ width: 1440, height: 900 })
  const desktop = JSON.parse(fixture('html', html, { screenshot: await page.screenshot() }))
  assert.equal(desktop.screenshot.schemeMismatch, false)
})

test('a screenshot adds a separate palette and flags a scheme that differs from the page', () => {
  const html = '<style>p{font-size:18px}</style><p>MARKER</p><h1 style="opacity:0">MARKER</h1>'
  const plain = JSON.parse(fixture('html', html))
  const result = JSON.parse(fixture('html', html, { screenshot: blackPNG }))
  assert.deepEqual(result.screenshot, { width: 1, height: 1, colors: ['#000000'], scheme: 'dark', schemeMismatch: true })
  assert.deepEqual(result.screens, plain.screens)
  const dark = JSON.parse(fixture('html', '<body style="background:#101010"><p>MARKER</p>', { screenshot: blackPNG }))
  assert.equal(dark.screenshot.schemeMismatch, false)
})

test('an incomplete shell with a screenshot gets tentative type from opacity-hidden elements only', () => {
  const html = `<style>body{background:#0f172a}h1{font-size:40px}p{font-size:18px}</style>
    <div style="opacity:0"><h1>MARKER</h1><p>MARKER</p></div><p style="display:none;font-size:99px">MARKER</p>`
  const result = JSON.parse(fixture('html', html, { screenshot: blackPNG }))
  const screens: Screen[] = result.screens
  for (const screen of screens) {
    assert.equal(screen.incomplete, true)
    assert.deepEqual(screen.sizes, [])
    assert.deepEqual(screen.tentative?.sizes.toSorted(), [18, 40])
    assert.deepEqual(screen.tentative?.examples.map(e => [e.role, e.size]), [['h1', 40], ['p', 18]])
    assert.deepEqual(Object.keys(screen.tentative?.examples[0] ?? {}), ['role', 'family', 'size', 'lineHeight', 'tracking', 'weight'])
  }
  assert.equal(result.screenshot.schemeMismatch, false)
  for (const screen of JSON.parse(fixture('html', html)).screens) assert.equal(screen.tentative, undefined)
})

test('opaque OKLCH colors count as sRGB fills, ink and theme while translucent ones stay out', () => {
  const html = `<body style="background:oklch(0.2 0 0);color:oklch(0.95 0 0)"><p>MARKER</p>
    <div style="height:400px;background:oklch(0.6 0.2 250 / 0.5)">MARKER</div></body>`
  for (const screen of JSON.parse(fixture('html', html, { args: ['--theme', 'dark'] })).screens) {
    assert.deepEqual([screen.backdrop, screen.scheme, screen.schemeMismatch], ['#161616', 'dark', false])
    assert.deepEqual(screen.fills, ['#161616'])
    assert.deepEqual(screen.ink, ['#eeeeee'])
    assert.deepEqual([screen.examples[0].ink, screen.examples[0].fill], ['#eeeeee', '#161616'])
  }
})

test('a screenshot keeps tentative type from a fully opacity-hidden page but not an empty one', () => {
  const html = '<body style="opacity:0"><h1 style="font-size:40px">MARKER</h1></body>'
  for (const screen of JSON.parse(fixture('html', html, { screenshot: blackPNG })).screens) {
    assert.deepEqual([screen.incomplete, screen.examples, screen.sizes], [true, [], []])
    assert.deepEqual(screen.tentative.sizes, [40])
    assert.deepEqual(screen.tentative.examples.map((e: { role: string }) => e.role), ['body', 'h1'])
  }
  fixture('html', html, { status: 1 })
  fixture('html', '<body style="opacity:0"><div style="height:60px"></div></body>', { status: 1, screenshot: blackPNG })
  fixture('html', '<body style="height:0;margin:0"><div style="opacity:0">MARKER</div></body>', { status: 1, screenshot: blackPNG })
})
