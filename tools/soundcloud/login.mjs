// Single-process OAuth relay. Bind only to loopback behind an HTTPS proxy.
import { createServer } from 'node:http'
import { createHash, randomBytes, randomInt } from 'node:crypto'
import { pathToFileURL } from 'node:url'

const nonce = () => randomBytes(32).toString('base64url')
const hash = value => createHash('sha256').update(value).digest('base64url')
const valid = value => typeof value === 'string' && /^[a-zA-Z0-9_-]{43}$/.test(value)

export function relay({ origin, clientId, secret, exchange = fetch, now = Date.now }) {
  if (!origin?.startsWith('https://') || new URL(origin).origin !== origin || !clientId || !secret)
    throw Error('Expected an HTTPS origin, SoundCloud client ID and secret')
  const redirect = origin + '/callback'
  const pending = new Map()
  return createServer(async (req, res) => {
    res.setHeader('Cache-Control', 'no-store')
    res.setHeader('Referrer-Policy', 'no-referrer')
    res.setHeader('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'")
    res.setHeader('X-Content-Type-Options', 'nosniff')
    function reply(status, text) {
      res.writeHead(status, {'Content-Type': 'text/plain; charset=utf-8'})
      res.end(text)
    }
    try {
      for (const [key, item] of pending) if (item.expires <= now()) pending.delete(key)
      const {pathname, searchParams: params} = new URL(req.url, origin)
      if (req.method === 'GET' && pathname === '/connect') {
        const challenge = params.get('challenge')
        if (!valid(challenge)) return reply(400, 'Restart sign-in from SCANCORE.')
        if (pending.size >= 1000) return reply(429, 'Please try later.')
        const state = nonce(), cookie = nonce()
        pending.set(state, {challenge, cookie, expires: now() + 300000})
        res.setHeader('Set-Cookie', '__Host-sc=' + cookie + '; Secure; HttpOnly; SameSite=Lax; Path=/; Max-Age=300')
        const authorization = new URL('https://secure.soundcloud.com/authorize')
        authorization.search = new URLSearchParams({client_id: clientId, redirect_uri: redirect,
          response_type: 'code', code_challenge_method: 'S256', code_challenge: challenge, state})
        res.writeHead(302, {Location: authorization.href})
        return res.end()
      }
      if (req.method === 'GET' && pathname === '/callback') {
        const state = params.get('state'), session = pending.get(state)
        if (!session?.cookie || !req.headers.cookie?.split(/; */).includes('__Host-sc=' + session.cookie))
          return reply(400, 'This sign-in expired. Start again from SCANCORE.')
        pending.delete(state)
        res.setHeader('Set-Cookie', '__Host-sc=; Secure; HttpOnly; SameSite=Lax; Path=/; Max-Age=0')
        const code = params.get('code')
        if (!code || params.has('error')) return reply(400, 'Sign-in cancelled. You can close this tab.')
        const pin = String(randomInt(100000000)).padStart(8, '0')
        pending.set(session.challenge, {pin, code, attempts: 0, expires: now() + 120000})
        return reply(200, 'SCANCORE sign-in code\n\n' + pin + '\n\nEnter this code only in the app on the device where you started sign-in. It expires in two minutes. Never share it.')
      }
      if (req.method !== 'POST' || pathname !== '/finish') return reply(404, 'Unknown request')
      if (req.headers['content-type'] !== 'application/json') return reply(415, 'JSON required')
      let raw = ''
      for await (const chunk of req) {
        raw += chunk
        if (raw.length > 1024) return reply(413, 'Request too large')
      }
      const {code, verifier} = JSON.parse(raw)
      if (!valid(verifier)) return reply(400, 'Invalid request')
      const key = hash(verifier), item = pending.get(key)
      if (!item?.pin || item.expires <= now()) return reply(400, 'Restart sign-in')
      if (code !== item.pin) {
        if (++item.attempts >= 5) pending.delete(key)
        return reply(400, 'Invalid code')
      }
      pending.delete(key)
      const response = await exchange('https://secure.soundcloud.com/oauth/token', {
        method: 'POST', redirect: 'error', signal: AbortSignal.timeout(10000),
        headers: {Accept: 'application/json'},
        body: new URLSearchParams({grant_type: 'authorization_code', code: item.code,
          code_verifier: verifier, client_id: clientId, client_secret: secret, redirect_uri: redirect})
      })
      if (!response.ok) return reply(502, 'Authorization failed')
      const {access_token} = await response.json()
      if (!access_token) return reply(502, 'Missing access token')
      res.writeHead(200, {'Content-Type': 'application/json'})
      res.end(JSON.stringify({access_token}))
    } catch {
      reply(400, 'Could not complete sign-in')
    }
  })
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const env = process.env
  relay({origin: env.SCANCORE_SOUNDCLOUD_ORIGIN, clientId: env.SOUNDCLOUD_CLIENT_ID,
    secret: env.SOUNDCLOUD_CLIENT_SECRET}).listen(Number(env.PORT || 8787), '127.0.0.1')
}
