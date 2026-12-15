import { lookup } from 'node:dns/promises'
import { Agent, get } from 'node:https'
import { BlockList, isIPv4 } from 'node:net'

const excluded = new BlockList()
for (const [ip, prefix] of [
  ['0.0.0.0', 8], ['10.0.0.0', 8], ['100.64.0.0', 10], ['127.0.0.0', 8],
  ['169.254.0.0', 16], ['172.16.0.0', 12], ['192.0.0.0', 24], ['192.0.2.0', 24],
  ['192.88.99.0', 24], ['192.168.0.0', 16], ['198.18.0.0', 15], ['198.51.100.0', 24],
  ['203.0.113.0', 24], ['224.0.0.0', 3],
] satisfies [string, number][]) excluded.addSubnet(ip, prefix)

export function publicAddress(address: string) {
  return isIPv4(address) && !excluded.check(address)
}

export function referenceURL(input: string) {
  const url = new URL(input)
  if (url.protocol !== 'https:' || url.port || url.username || url.password || url.hostname.startsWith('[')) {
    throw new Error('Expected a public HTTPS page')
  }
  url.hash = ''
  return url
}

export async function site(input: string) {
  const url = referenceURL(input)
  const { address } = await lookup(url.hostname, { family: 4 })
  if (!publicAddress(address)) throw new Error('Non-public address')
  const agent = new Agent({ keepAlive: true, maxSockets: 3 })
  let remaining = 4_000_000

  // Pin the connection to the checked address. Keep the original hostname for TLS.
  function read(target: URL, mime: 'text/html' | 'text/css') {
    return new Promise<string>((resolve, reject) => {
      if (remaining <= 0) return reject()
      const req = get(target, {
        agent, family: 4, lookup: (_host, _opts, done) => done(null, address, 4),
        signal: AbortSignal.timeout(12000), headers: { Accept: mime },
      }, response => {
        if (response.statusCode !== 200 || response.headers['content-type']?.split(';')[0].trim() !== mime) {
          response.destroy()
          return reject()
        }
        let size = 0
        const chunks: Buffer[] = []
        response.on('error', reject)
        response.on('data', (data: Buffer) => {
          size += data.length
          remaining -= data.length
          if (size > 2_000_000 || remaining < 0) response.destroy(new Error('Response too large'))
          else chunks.push(data)
        })
        response.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')))
      })
      req.on('error', reject)
    })
  }

  const html = await read(url, 'text/html')
  const sheets = new Map<string, Promise<string>>()
  async function stylesheet(target: URL) {
    if (target.origin !== url.origin || target.username || target.password) throw new Error('Unexpected stylesheet origin')
    const cached = sheets.get(target.href)
    if (cached) return cached
    if (sheets.size >= 40) throw new Error('Too many stylesheets')
    const css = read(target, 'text/css')
    sheets.set(target.href, css)
    return css
  }
  return { url, html, stylesheet }
}
