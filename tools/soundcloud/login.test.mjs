import test from 'node:test'
import assert from 'node:assert/strict'
import {createHash, randomBytes} from 'node:crypto'
import {once} from 'node:events'
import {relay} from './login.mjs'

test('pairing binds browser and device, rejects expired and reused codes', async t => {
  let time = 0, exchanges = 0
  const verifier = randomBytes(32).toString('base64url')
  const challenge = createHash('sha256').update(verifier).digest('base64url')
  const server = relay({origin: 'https://login.example', clientId: 'fixture', secret: 'private',
    now: () => time, exchange: async (url, options) => {
      exchanges++
      assert.equal(url, 'https://secure.soundcloud.com/oauth/token')
      assert.equal(options.body.get('code_verifier'), verifier)
      assert.equal(options.body.get('code'), 'authorized')
      assert.equal(options.body.get('redirect_uri'), 'https://login.example/callback')
      return Response.json({access_token: 'short-lived', refresh_token: 'private'})
    }})
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  t.after(() => server.close())
  const base = 'http://127.0.0.1:' + server.address().port
  async function begin() {
    const res = await fetch(base + '/connect?challenge=' + challenge, {redirect: 'manual'})
    assert.equal(res.status, 302)
    const dest = new URL(res.headers.get('location'))
    assert.equal(dest.hostname, 'secure.soundcloud.com')
    assert.equal(dest.searchParams.get('code_challenge'), challenge)
    assert.equal(dest.searchParams.get('code_challenge_method'), 'S256')
    const cookie = res.headers.get('set-cookie').split(';')[0]
    const callback = base + '/callback?code=authorized&state=' + dest.searchParams.get('state')
    assert.equal((await fetch(callback)).status, 400)
    const result = await fetch(callback, {headers: {cookie}})
    assert.equal(result.status, 200)
    assert.equal((await fetch(callback, {headers: {cookie}})).status, 400)
    return (await result.text()).match(/[0-9]{8}/)[0]
  }
  const finish = (code, key = verifier) => fetch(base + '/finish', {method:'POST',
    headers:{'Content-Type':'application/json'}, body:JSON.stringify({code,verifier:key})})
  const pin = await begin()
  assert.equal((await finish(pin, randomBytes(32).toString('base64url'))).status, 400)
  assert.equal((await finish('bad')).status, 400)
  assert.deepEqual(await (await finish(pin)).json(), {access_token:'short-lived'})
  assert.equal((await finish(pin)).status, 400)
  const expired = await begin()
  time += 121000
  assert.equal((await finish(expired)).status, 400)
  assert.equal(exchanges, 1)
})
