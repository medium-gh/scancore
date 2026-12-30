import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import vm from 'node:vm'
import { fileURLToPath } from 'node:url'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const repoRoot = path.resolve(__dirname, '..', '..')

function readQml(relPath) {
  return fs.readFileSync(path.join(repoRoot, relPath), 'utf8')
}

// Extract a complete `function <name>(...) { ... }` declaration from QML source
// using a string/comment-aware brace matcher so tests always execute production code.
function extractFunction(src, name) {
  const re = new RegExp(`\\bfunction\\s+${name}\\s*\\(`)
  const match = re.exec(src)
  assert.ok(match, `Could not find function ${name}() in QML source`)
  const start = match.index
  let i = src.indexOf('{', match.index + match[0].length)
  assert.ok(i >= 0, `Could not find opening brace for function ${name}()`)
  let depth = 0
  const n = src.length
  while (i < n) {
    const ch = src[i]
    const nxt = src[i + 1]
    if (ch === '/' && nxt === '/') {
      while (i < n && src[i] !== '\n') i++
      continue
    }
    if (ch === '/' && nxt === '*') {
      i += 2
      while (i < n && !(src[i] === '*' && src[i + 1] === '/')) i++
      i += 2
      continue
    }
    if (ch === '"' || ch === "'") {
      const q = ch
      i++
      while (i < n) {
        if (src[i] === '\\') { i += 2; continue }
        if (src[i] === q) { i++; break }
        i++
      }
      continue
    }
    if (ch === '/' && (src[i - 1] === '(' || src[i - 1] === '=' || src[i - 1] === ' ' || src[i - 1] === '\t' || src[i - 1] === ',' || src[i - 1] === '!')) {
      // Minimal regex literal skip for expressions like `/[...]/g`
      let j = i + 1
      let inClass = false
      let closed = false
      while (j < n && src[j] !== '\n') {
        if (src[j] === '\\') { j += 2; continue }
        if (src[j] === '[') inClass = true
        else if (src[j] === ']') inClass = false
        else if (src[j] === '/' && !inClass) { closed = true; j++; break }
        j++
      }
      if (closed) {
        while (j < n && /[gimsuy]/.test(src[j])) j++
        i = j
        continue
      }
    }
    if (ch === '{') depth++
    else if (ch === '}') {
      depth--
      if (depth === 0) return src.slice(start, i + 1)
    }
    i++
  }
  throw new Error(`Unterminated function ${name}()`)
}

function extractArrayProp(src, propName) {
  const re = new RegExp(`readonly\\s+property\\s+var\\s+${propName}:\\s*(\\[[\\s\\S]*?\\])`)
  const match = re.exec(src)
  assert.ok(match, `Could not find array property ${propName}`)
  return JSON.parse(match[1])
}

function extractIntProp(src, propName) {
  const re = new RegExp(`readonly\\s+property\\s+int\\s+${propName}:\\s*(\\d+)`)
  const match = re.exec(src)
  assert.ok(match, `Could not find int property ${propName}`)
  return Number(match[1])
}

function extractStringArrayProp(src, propName) {
  const re = new RegExp(`readonly\\s+property\\s+var\\s+${propName}:\\s*(\\[[\\s\\S]*?\\])`)
  const match = re.exec(src)
  assert.ok(match, `Could not find array property ${propName}`)
  return vm.runInNewContext(match[1])
}

function extractObjectProp(src, propName) {
  const re = new RegExp(`readonly\\s+property\\s+var\\s+${propName}:\\s*(\\(\\{[\\s\\S]*?\\}\\))`)
  const match = re.exec(src)
  assert.ok(match, `Could not find object property ${propName}`)
  return vm.runInNewContext(match[1])
}

function extractBlockProp(src, propName) {
  const re = new RegExp(`readonly\\s+property\\s+\\w+\\s+${propName}:\\s*\\{`)
  const match = re.exec(src)
  assert.ok(match, `Could not find block property ${propName}`)
  let i = match.index + match[0].length - 1
  const start = i
  let depth = 0
  while (i < src.length) {
    if (src[i] === '{') depth++
    else if (src[i] === '}') {
      depth--
      if (depth === 0) return `(() => ${src.slice(start, i + 1)})()`
    }
    i++
  }
  throw new Error(`Unterminated block property ${propName}`)
}

function qtColor(hex) {
  if (typeof hex !== 'string' || !/^#[0-9a-fA-F]{6}$/.test(hex)) {
    throw new Error(`Unexpected color in Qt.color shim: ${hex}`)
  }
  return {
    r: parseInt(hex.slice(1, 3), 16) / 255,
    g: parseInt(hex.slice(3, 5), 16) / 255,
    b: parseInt(hex.slice(5, 7), 16) / 255,
    a: 1
  }
}

function loadPageLayout(initialSettings = {}) {
  const src = readQml('src/qml/PageLayout.qml')
  const fns = [
    'stored', 'save', 'reset', '_isUnsafeKey', '_stripCtrl', '_utf8Length',
    'sanitizeLayout', 'exportLayout', 'importLayout',
    '_savedKey', 'savedLayouts', '_writeSavedLayouts',
    'saveNamedLayout', 'applyNamedLayout', 'deleteNamedLayout',
    'renameNamedLayout', 'duplicateNamedLayout'
  ].map(name => extractFunction(src, name)).join('\n\n')

  const settings = { ...initialSettings }
  const writes = []
  const ctx = {
    revision: 0,
    maxPayloadBytes: extractIntProp(src, 'maxPayloadBytes'),
    maxSavedLayouts: extractIntProp(src, 'maxSavedLayouts'),
    qsTr: (s) => s,
    App: {
      settings,
      setSetting(k, v) {
        writes.push({ key: k, value: v })
        settings[k] = v
      }
    }
  }
  vm.createContext(ctx)
  vm.runInContext(fns, ctx)
  return { ctx, settings, writes }
}

function loadThemeHelpers() {
  const themeSrc = readQml('src/qml/theme/Theme.qml')
  const settingsSrc = readQml('src/qml/settings/ThemeSettings.qml')
  const themeFns = ['clamp', 'hexOr', 'luminance', 'isDark']
    .map(name => extractFunction(themeSrc, name)).join('\n\n')
  const contrastFn = extractFunction(settingsSrc, 'contrastRatio')

  const ctx = {
    Qt: { color: qtColor },
    accentNames: extractArrayProp(themeSrc, 'accentNames'),
    retroAccentNames: extractArrayProp(themeSrc, 'retroAccentNames')
  }
  vm.createContext(ctx)
  vm.runInContext(themeFns, ctx)
  ctx.Theme = { luminance: ctx.luminance, hexOr: ctx.hexOr }
  vm.runInContext(contrastFn, ctx)
  return ctx
}

function loadThemePresetsPanel(initialSettings = {}) {
  const src = readQml('src/qml/settings/ThemePresetsPanel.qml')
  const theme = loadThemeHelpers()
  const fns = [
    'parsePresets', 'writePresets', 'captureCurrent', 'savePreset',
    'renamePreset', 'duplicatePreset', 'updatePresetFromCurrent',
    'sanitizeName', 'sanitizeSettings', 'utf8Length', 'importPreset',
    'summaryText', 'filterPresets'
  ].map(name => extractFunction(src, name)).join('\n\n')

  const settings = { ...initialSettings }
  const toasts = []
  const ctx = {
    maxPresets: extractIntProp(src, 'maxPresets'),
    maxPayloadBytes: extractIntProp(src, 'maxPayloadBytes'),
    presetKeys: extractStringArrayProp(src, 'presetKeys'),
    nameField: { text: '' },
    qsTr: (s) => ({
      arg: (v) => s.replace('%1', String(v)),
      toString: () => s
    }),
    Theme: {
      accentNames: theme.accentNames,
      retroAccentNames: theme.retroAccentNames,
      hexOr: theme.hexOr
    },
    App: {
      settings,
      setSetting(k, v) { settings[k] = v }
    },
    Router: {
      toast(msg, level) { toasts.push({ msg: String(msg), level }) }
    }
  }
  Object.defineProperty(ctx, 'presets', {
    get() { return ctx.parsePresets(settings.localPresets) }
  })
  vm.createContext(ctx)
  vm.runInContext(fns, ctx)
  return { ctx, settings, toasts }
}

function loadMotion(initialSettings = {}) {
  const src = readQml('src/qml/theme/Motion.qml')
  const scaleMatch = /readonly\s+property\s+real\s+scale:\s*([^\n]+)/.exec(src)
  assert.ok(scaleMatch, 'Could not find property scale in Motion.qml')
  const intensityExpr = extractBlockProp(src, 'motionIntensity')
  const transitionExpr = extractBlockProp(src, 'transitionStyle')
  const fns = ['ms', 'stagger', 'staggerMs', 'pulseScale']
    .map(name => extractFunction(src, name)).join('\n\n')

  const settings = { ...initialSettings }
  const ctx = {
    App: { settings }
  }
  vm.createContext(ctx)
  Object.defineProperty(ctx, 'reduced', {
    get() { return settings.reducedMotion === true || settings.eink === true }
  })
  Object.defineProperty(ctx, 'scale', {
    get() { return vm.runInContext(scaleMatch[1], ctx) }
  })
  Object.defineProperty(ctx, 'motionIntensity', {
    get() { return vm.runInContext(intensityExpr, ctx) }
  })
  Object.defineProperty(ctx, 'transitionStyle', {
    get() { return vm.runInContext(transitionExpr, ctx) }
  })
  vm.runInContext(fns, ctx)
  return { ctx, settings }
}

function loadReadingPreset(initialSettings = {}, media = 'comic') {
  const src = readQml('src/qml/components/ReadingPreset.qml')
  const fns = [
    'known', 'isBlockedKey', 'cleanText', 'utf8Length', 'sanitizePrefs',
    'change', 'update', 'pick', 'add', 'duplicate',
    'exportJson', 'importJson', 'remove'
  ].map(name => extractFunction(src, name)).join('\n\n')

  const settings = { ...initialSettings }
  const ctx = {
    media,
    kind: '',
    series: {},
    own: '',
    maxJsonBytes: extractIntProp(src, 'maxJsonBytes'),
    maxPresets: extractIntProp(src, 'maxPresets'),
    allowedComicKeys: extractObjectProp(src, 'allowedComicKeys'),
    allowedNovelKeys: extractObjectProp(src, 'allowedNovelKeys'),
    Router: { toast() {} },
    qsTr: (s) => ({
      arg: (v) => s.replace('%1', String(v)),
      toString: () => s
    }),
    App: {
      settings,
      setSetting(k, v) { settings[k] = v }
    },
    Library: {
      seriesSettings() { return {} },
      setSeriesSetting() {}
    }
  }
  Object.defineProperty(ctx, 'all', {
    get() { return Array.from(settings.readerPresets || []).filter(p => p.media === ctx.media) }
  })
  Object.defineProperty(ctx, 'ofKind', {
    get() {
      const id = ctx.kind ? (settings.readerPresetFor || {})[ctx.kind] || '' : ''
      return ctx.known(id) ? id : ''
    }
  })
  vm.createContext(ctx)
  vm.runInContext(fns, ctx)
  return { ctx, settings }
}

test('PageLayout.sanitizeLayout strips control chars, blocks proto keys, dedupes order/extras, drops empty extras, allowlists feed', () => {
  const { ctx } = loadPageLayout()
  const raw = JSON.parse(`{
    "order": ["continue\\u0007", "trending", "continue", "", "__proto__", "constructor", "prototype", "  recent  "],
    "hidden": { "popular": true, "__proto__": true, "constructor": true, "bad": "yes" },
    "removed": { "wtr": false, "prototype": true, "bad": 123 },
    "look": {
      "continue": { "style": "tiles", "size": "large", "count": 999, "columns": -3, "feed": "auto", "title": "My\\u0000Title" },
      "trending": { "style": "invalid", "feed": "bad feed; DROP TABLE" },
      "__proto__": { "style": "grid" }
    },
    "extras": [
      { "key": "src:a:latest", "source": "a", "listing": "latest", "label": "A · Latest" },
      { "key": "src:a:latest", "source": "a", "listing": "latest", "label": "Duplicate" },
      { "key": "", "source": "a", "listing": "latest", "label": "Missing key" },
      { "key": "src:b:top", "source": "  ", "listing": "top", "label": "Missing source" },
      { "key": "src:c:new", "source": "c", "listing": "\\u001f", "label": "Missing listing" },
      { "key": "src:d:hot", "source": "d", "listing": "hot", "label": "" },
      { "key": "__proto__", "source": "x", "listing": "y", "label": "Unsafe key" }
    ]
  }`)
  const clean = ctx.sanitizeLayout(raw)
  assert.deepEqual(Array.from(clean.order), ['continue', 'trending', 'recent'])
  assert.deepEqual(Object.keys(clean.hidden), ['popular'])
  assert.equal(clean.hidden.popular, true)
  assert.deepEqual(Object.keys(clean.removed), ['wtr'])
  assert.equal(clean.removed.wtr, false)
  assert.equal(Object.prototype.hasOwnProperty.call(clean.look, '__proto__'), false)
  assert.deepEqual({ ...clean.look.continue }, {
    style: 'tiles',
    size: 'large',
    count: 60,
    columns: 0,
    feed: 'auto',
    title: 'MyTitle'
  })
  assert.equal(clean.look.trending, undefined)
  assert.equal(clean.extras.length, 1)
  assert.equal(clean.extras[0].key, 'src:a:latest')
})

test('PageLayout.importLayout enforces 64 KB cap, rejects empty {} and arrays, round-trips valid layout', () => {
  const { ctx, settings } = loadPageLayout()

  const oversized = JSON.stringify({ order: ['a'.repeat(70000)] })
  assert.equal(ctx.importLayout('home', oversized).ok, false)
  assert.equal(settings['layout.home'], undefined)

  assert.equal(ctx.importLayout('home', '{}').ok, false)
  assert.equal(ctx.importLayout('home', JSON.stringify({ layout: {} })).ok, false)
  assert.equal(ctx.importLayout('home', '[]').ok, false)
  assert.equal(ctx.importLayout('home', JSON.stringify({ layout: ['continue'] })).ok, false)
  assert.equal(settings['layout.home'], undefined)

  const valid = JSON.stringify({
    version: 1,
    page: 'home',
    layout: { order: ['continue', 'trending'], look: { continue: { style: 'tiles', feed: 'library' } } }
  })
  const res = ctx.importLayout('home', valid)
  assert.equal(res.ok, true)
  const stored = JSON.parse(settings['layout.home'])
  assert.deepEqual(stored.order, ['continue', 'trending'])
  assert.deepEqual(stored.look.continue, { style: 'tiles', feed: 'library' })
})

test('PageLayout savedLayouts rejects array layout, caps at 32, strips control chars, matches case-insensitively', () => {
  const { ctx, settings } = loadPageLayout({
    homeLayouts: JSON.stringify([
      { name: 'Good', layout: { order: ['continue'] } },
      { name: 'ArrayLayout', layout: ['continue'] },
      { name: 'NullLayout', layout: null }
    ])
  })
  const initial = ctx.savedLayouts('home')
  assert.equal(initial.length, 1)
  assert.equal(initial[0].name, 'Good')

  assert.equal(ctx.saveNamedLayout('home', '\u0007\u001f'), false)

  for (let i = 0; i < 35; i++) {
    settings['layout.home'] = JSON.stringify({ order: [`sec_${i}`] })
    assert.equal(ctx.saveNamedLayout('home', `Preset\u0000_${i}`), true)
  }
  const saved = ctx.savedLayouts('home')
  assert.equal(saved.length, 32)
  assert.equal(saved.some(x => x.name.includes('\u0000')), false)
  assert.equal(saved[saved.length - 1].name, 'Preset_34')

  assert.equal(ctx.applyNamedLayout('home', 'preset_34'), true)
  assert.deepEqual(JSON.parse(settings['layout.home']).order, ['sec_34'])
  assert.equal(ctx.applyNamedLayout('home', 'does_not_exist'), false)

  ctx.deleteNamedLayout('home', 'PRESET_34')
  assert.equal(ctx.savedLayouts('home').length, 31)
  assert.equal(ctx.savedLayouts('home').some(x => x.name === 'Preset_34'), false)
})

test('ThemePresetsPanel.parsePresets rejects array settings', () => {
  const { ctx } = loadThemePresetsPanel()
  const raw = JSON.stringify([
    { id: '1', name: 'Valid', settings: { theme: 'dark' } },
    { id: '2', name: 'ArraySettings', settings: ['dark'] },
    { id: '3', name: 'NullSettings', settings: null }
  ])
  const parsed = ctx.parsePresets(raw)
  assert.equal(parsed.length, 1)
  assert.equal(parsed[0].id, '1')
})

test('ThemePresetsPanel.sanitizeSettings allowlists accent and clamps out-of-range numbers', () => {
  const { ctx } = loadThemePresetsPanel()
  const clean = ctx.sanitizeSettings({
    accent: 'violet',
    glassBlur: 99,
    glassTint: -1,
    glassOpacity: 0.01,
    glassRim: 4.5,
    customAccent: '#aabbcc'
  })
  assert.deepEqual({ ...clean }, {
    accent: 'violet',
    glassBlur: 16.0,
    glassTint: 0.10,
    glassOpacity: 0.20,
    glassRim: 1.0,
    customAccent: '#aabbcc'
  })

  assert.equal(ctx.sanitizeSettings({ accent: 'retro-cobalt' }).accent, 'retro-cobalt')
  assert.equal(ctx.sanitizeSettings({ accent: 'custom' }).accent, 'custom')
  assert.equal(ctx.sanitizeSettings({ accent: 'not-a-real-accent' }), null)
  assert.equal(ctx.sanitizeSettings({ accent: '__proto__' }), null)
  assert.equal(ctx.sanitizeSettings({ glassBlur: true, glassTint: '', glassOpacity: NaN }), null)
})

test('ThemePresetsPanel.importPreset enforces 64 KB cap and rejects array settings', () => {
  const { ctx, settings } = loadThemePresetsPanel()
  assert.equal(ctx.importPreset('x'.repeat(70000)), false)
  assert.equal(ctx.importPreset(JSON.stringify({ name: 'Bad', settings: ['dark'] })), false)
  assert.equal(settings.localPresets, undefined)

  assert.equal(ctx.importPreset(JSON.stringify({
    name: 'Night\u0007Look',
    settings: { theme: 'dark', accent: 'emerald', glassBlur: 40 }
  })), true)
  const stored = JSON.parse(settings.localPresets)
  assert.equal(stored.length, 1)
  assert.equal(stored[0].name, 'Night Look')
  assert.deepEqual(stored[0].settings, { theme: 'dark', accent: 'emerald', glassBlur: 16 })
})

test('Theme.clamp handles null, undefined, empty string, booleans, NaN, and bounds', () => {
  const { clamp } = loadThemeHelpers()
  assert.equal(clamp(null, 0, 10, 5), 5)
  assert.equal(clamp(undefined, 0, 10, 5), 5)
  assert.equal(clamp('', 0, 10, 5), 5)
  assert.equal(clamp(true, 0, 10, 5), 5)
  assert.equal(clamp(false, 0, 10, 5), 5)
  assert.equal(clamp(NaN, 0, 10, 5), 5)
  assert.equal(clamp('abc', 0, 10, 5), 5)
  assert.equal(clamp(-3, 0, 10, 5), 0)
  assert.equal(clamp(42, 0, 10, 5), 10)
  assert.equal(clamp('7.5', 0, 10, 5), 7.5)
})

test('Theme.hexOr validates 6-digit hex strings and falls back safely', () => {
  const { hexOr } = loadThemeHelpers()
  assert.equal(hexOr('#1a2b3c', '#000000'), '#1a2b3c')
  assert.equal(hexOr('#ABCDEF', '#000000'), '#ABCDEF')
  assert.equal(hexOr('#abc', '#112233'), '#112233')
  assert.equal(hexOr('123456', '#112233'), '#112233')
  assert.equal(hexOr('#12345g', '#112233'), '#112233')
  assert.equal(hexOr(null, '#112233'), '#112233')
})

test('Theme.luminance and ThemeSettings.contrastRatio match WCAG math', () => {
  const { luminance, contrastRatio } = loadThemeHelpers()
  assert.ok(Math.abs(luminance('#000000') - 0) < 1e-6)
  assert.ok(Math.abs(luminance('#ffffff') - 1) < 1e-6)
  assert.ok(Math.abs(contrastRatio('#000000', '#ffffff') - 21) < 1e-4)
  assert.ok(Math.abs(contrastRatio('#ffffff', '#000000') - 21) < 1e-4)
  assert.ok(Math.abs(contrastRatio('#777777', '#777777') - 1) < 1e-6)
  assert.ok(contrastRatio('#f2f2f3', '#0c0c0d') > 15)
})

test('PageLayout.stored returns {} when setting holds a JSON array', () => {
  const { ctx } = loadPageLayout({ 'layout.home': '[1,2,3]' })
  const res = ctx.stored('home')
  assert.equal(Array.isArray(res), false)
  assert.deepEqual({ ...res }, {})
})

test('PageLayout saves and restores default empty {} layout while importLayout still rejects {}', () => {
  const { ctx, settings } = loadPageLayout({ 'layout.home': '' })
  assert.equal(ctx.saveNamedLayout('home', 'DefaultHome'), true)

  // Customize home, then restore the saved default empty layout
  settings['layout.home'] = JSON.stringify({ order: ['trending', 'continue'] })
  assert.equal(ctx.applyNamedLayout('home', 'DefaultHome'), true)
  assert.equal(settings['layout.home'], '')

  // External empty imports must still be rejected
  assert.equal(ctx.importLayout('home', '{}').ok, false)
  assert.equal(ctx.importLayout('home', JSON.stringify({ layout: {} })).ok, false)
})

test('PageLayout.importLayout does not fall back when parsed.layout is invalid', () => {
  const { ctx, settings } = loadPageLayout()
  assert.equal(ctx.importLayout('home', JSON.stringify({ layout: [], order: ['continue'] })).ok, false)
  assert.equal(ctx.importLayout('home', JSON.stringify({ layout: null, order: ['continue'] })).ok, false)
  assert.equal(ctx.importLayout('home', JSON.stringify({ layout: 'bad', order: ['continue'] })).ok, false)
  assert.equal(settings['layout.home'], undefined)
})

test('PageLayout.sanitizeLayout preserves Object.prototype property names in order and extras', () => {
  const { ctx } = loadPageLayout()
  const clean = ctx.sanitizeLayout({
    order: ['toString', 'valueOf', 'hasOwnProperty', 'toString'],
    extras: [
      { key: 'toString', source: 'src', listing: 'latest', label: 'ToString' },
      { key: 'toString', source: 'src', listing: 'latest', label: 'Duplicate' },
      { key: 'valueOf', source: 'src', listing: 'top', label: 'ValueOf' }
    ]
  })
  assert.deepEqual(Array.from(clean.order), ['toString', 'valueOf', 'hasOwnProperty'])
  assert.equal(clean.extras.length, 2)
  assert.deepEqual(Array.from(clean.extras, e => e.key), ['toString', 'valueOf'])
})

test('PageLayout.importLayout rejects multi-byte UTF-8 payloads over 64 KB', () => {
  const { ctx, settings } = loadPageLayout()
  // 25,000 CJK chars => UTF-16 length ~25,020 (< 65,536) but UTF-8 bytes ~75,020 (> 65,536)
  const payload = JSON.stringify({ look: { continue: { title: '日'.repeat(25000) } } })
  assert.ok(payload.length < 65536)
  assert.ok(Buffer.byteLength(payload, 'utf8') > 65536)
  const res = ctx.importLayout('home', payload)
  assert.equal(res.ok, false)
  assert.equal(settings['layout.home'], undefined)
})

test('ThemePresetsPanel.sanitizeSettings rejects arrays, strings, booleans, and non-finite numbers', () => {
  const { ctx } = loadThemePresetsPanel()
  assert.equal(ctx.sanitizeSettings({
    glassBlur: [],
    glassTint: [0.5],
    glassOpacity: '0.7',
    glassRim: true
  }), null)
  assert.equal(ctx.sanitizeSettings({ glassBlur: NaN, glassTint: Infinity, glassOpacity: -Infinity }), null)
  assert.deepEqual({ ...ctx.sanitizeSettings({ glassBlur: 8, glassTint: 0.5 }) }, { glassBlur: 8, glassTint: 0.5 })
})

test('ThemePresetsPanel.importPreset rejects invalid settings wrapper without fallback and enforces UTF-8 64 KB cap', () => {
  const { ctx, settings } = loadThemePresetsPanel()
  assert.equal(ctx.importPreset(JSON.stringify({ name: 'Bad', settings: [], theme: 'dark' })), false)
  assert.equal(ctx.importPreset(JSON.stringify({ name: 'Bad', settings: null, theme: 'dark' })), false)
  assert.equal(ctx.importPreset(JSON.stringify({ name: 'Bad', settings: 'dark', theme: 'dark' })), false)

  const multiByte = JSON.stringify({ name: '日'.repeat(25000), settings: { theme: 'dark' } })
  assert.ok(multiByte.length < 65536)
  assert.ok(Buffer.byteLength(multiByte, 'utf8') > 65536)
  assert.equal(ctx.importPreset(multiByte), false)
  assert.equal(settings.localPresets, undefined)
})

test('PageLayout.renameNamedLayout handles happy path, case-insensitivity, control chars, empty, and duplicates', () => {
  const { ctx, settings } = loadPageLayout({
    homeLayouts: JSON.stringify([
      { name: 'Library First', layout: { order: ['library', 'continue'] } },
      { name: 'Minimal', layout: { order: ['continue'] } }
    ])
  })

  // Empty / whitespace / control-only rejected
  assert.equal(ctx.renameNamedLayout('home', 'Minimal', ''), false)
  assert.equal(ctx.renameNamedLayout('home', 'Minimal', '   \u0000\u001f  '), false)
  assert.equal(ctx.renameNamedLayout('home', '', 'Other'), false)
  assert.equal(ctx.renameNamedLayout('home', 'DoesNotExist', 'Other'), false)

  // Duplicate conflict (case-insensitive) rejected
  assert.equal(ctx.renameNamedLayout('home', 'Minimal', 'library first'), false)
  assert.equal(ctx.savedLayouts('home')[1].name, 'Minimal')

  // Case-insensitive match + control char stripping on new name
  assert.equal(ctx.renameNamedLayout('home', 'MINIMAL', '  Focus\u0007Mode  '), true)
  const after = ctx.savedLayouts('home')
  assert.equal(after[1].name, 'FocusMode')
  assert.deepEqual(JSON.parse(JSON.stringify(after[1].layout)), { order: ['continue'] })

  // Renaming an entry to different casing of its own name succeeds
  assert.equal(ctx.renameNamedLayout('home', 'focusmode', 'FOCUSMODE'), true)
  assert.equal(ctx.savedLayouts('home')[1].name, 'FOCUSMODE')
  assert.equal(JSON.parse(settings.homeLayouts).length, 2)
})

test('PageLayout.duplicateNamedLayout generates unique suffixes, enforces 32-cap, and preserves deep layout fields', () => {
  const deepLayout = {
    order: ['continue', 'trending'],
    hidden: { popular: true },
    removed: { wtr: false },
    look: {
      continue: {
        style: 'tiles',
        size: 'large',
        count: 12,
        subtitles: false,
        progress: true,
        columns: 3,
        spacing: 'spacious',
        coverShape: 'wide',
        background: 'glass',
        feed: 'library',
        title: 'Reading'
      }
    },
    extras: [{ key: 'src:demo:latest', source: 'demo', listing: 'latest', label: 'Demo · Latest' }]
  }
  const { ctx } = loadPageLayout({
    homeLayouts: JSON.stringify([{ name: 'Studio', layout: deepLayout }])
  })

  // Missing / blank returns ""
  assert.equal(ctx.duplicateNamedLayout('home', ''), '')
  assert.equal(ctx.duplicateNamedLayout('home', 'Missing'), '')

  // Case-insensitive match and unique suffixes
  const firstCopy = ctx.duplicateNamedLayout('home', 'studio')
  assert.equal(firstCopy, 'Studio copy')
  const secondCopy = ctx.duplicateNamedLayout('home', 'STUDIO')
  assert.equal(secondCopy, 'Studio copy 2')

  // Deep fields preserved accurately
  const savedCopy = ctx.savedLayouts('home').find(x => x.name === firstCopy)
  assert.ok(savedCopy)
  assert.deepEqual(JSON.parse(JSON.stringify(savedCopy.layout)), deepLayout)

  // Long name truncated cleanly to 40 chars with suffix
  const longName = 'A'.repeat(40)
  ctx.saveNamedLayout('home', longName)
  const longCopy = ctx.duplicateNamedLayout('home', longName)
  assert.ok(longCopy.length <= 40)
  assert.ok(longCopy.endsWith(' copy'))

  // 32-layout cap enforced
  for (let i = 0; i < 35; i++) {
    ctx.duplicateNamedLayout('home', 'Studio')
  }
  assert.equal(ctx.savedLayouts('home').length, 32)
})

test('ThemePresetsPanel preserves version: 1 and stays backward compatible with legacy presets lacking version', () => {
  const legacy = [
    { id: 'legacy-1', name: 'OldTheme', settings: { theme: 'dark', accent: 'emerald' } }
  ]
  const { ctx, settings } = loadThemePresetsPanel({
    theme: 'black',
    accent: 'violet',
    motionSpeed: 'snappy',
    motionIntensity: 'subtle',
    transitionStyle: 'scale',
    localPresets: JSON.stringify(legacy)
  })

  // Legacy preset lacking version parses cleanly
  const initial = ctx.parsePresets(settings.localPresets)
  assert.equal(initial.length, 1)
  assert.equal(initial[0].version, undefined)

  // savePreset stamps version: 1
  ctx.nameField.text = 'Modern'
  ctx.savePreset()
  let list = JSON.parse(settings.localPresets)
  assert.equal(list[0].name, 'Modern')
  assert.equal(list[0].version, 1)
  assert.equal(list[0].settings.motionSpeed, 'snappy')
  assert.equal(list[0].settings.motionIntensity, 'subtle')
  assert.equal(list[0].settings.transitionStyle, 'scale')

  // renamePreset backfills version: 1 on legacy entry
  assert.equal(ctx.renamePreset('legacy-1', 'Renamed\u0007Legacy'), true)
  list = JSON.parse(settings.localPresets)
  const renamed = list.find(p => p.id === 'legacy-1')
  assert.equal(renamed.name, 'Renamed Legacy')
  assert.equal(renamed.version, 1)

  // duplicatePreset stamps version: 1
  const dupName = ctx.duplicatePreset(renamed)
  assert.equal(dupName, 'Renamed Legacy copy')
  list = JSON.parse(settings.localPresets)
  const dup = list.find(p => p.name === dupName)
  assert.equal(dup.version, 1)
  assert.deepEqual(dup.settings, { theme: 'dark', accent: 'emerald' })

  // updatePresetFromCurrent stamps version: 1
  settings.motionIntensity = 'off'
  assert.equal(ctx.updatePresetFromCurrent(dup.id), true)
  list = JSON.parse(settings.localPresets)
  const updated = list.find(p => p.id === dup.id)
  assert.equal(updated.version, 1)
  assert.equal(updated.settings.motionIntensity, 'off')

  // importPreset stamps version: 1
  assert.equal(ctx.importPreset(JSON.stringify({ name: 'Imported', settings: { transitionStyle: 'none' } })), true)
  list = JSON.parse(settings.localPresets)
  assert.equal(list[0].version, 1)
  assert.deepEqual(list[0].settings, { transitionStyle: 'none' })
})

test('ThemePresetsPanel.sanitizeSettings allowlists motionSpeed, motionIntensity, and transitionStyle scale/none', () => {
  const { ctx } = loadThemePresetsPanel()

  for (const speed of ['relaxed', 'default', 'snappy']) {
    assert.deepEqual({ ...ctx.sanitizeSettings({ motionSpeed: speed }) }, { motionSpeed: speed })
  }
  for (const intensity of ['full', 'subtle', 'off']) {
    assert.deepEqual({ ...ctx.sanitizeSettings({ motionIntensity: intensity }) }, { motionIntensity: intensity })
  }
  for (const style of ['slide', 'fade', 'minimal', 'scale', 'none']) {
    assert.deepEqual({ ...ctx.sanitizeSettings({ transitionStyle: style }) }, { transitionStyle: style })
  }

  // Invalid values dropped / return null when nothing valid remains
  assert.equal(ctx.sanitizeSettings({ motionSpeed: 'turbo' }), null)
  assert.equal(ctx.sanitizeSettings({ motionIntensity: 'extreme' }), null)
  assert.equal(ctx.sanitizeSettings({ transitionStyle: 'zoom' }), null)
  assert.equal(ctx.sanitizeSettings({ motionSpeed: 123, motionIntensity: false, transitionStyle: [] }), null)

  // Mixed payload keeps only valid allowlisted keys
  const mixed = ctx.sanitizeSettings({
    theme: 'dark',
    motionSpeed: 'relaxed',
    motionIntensity: 'invalid',
    transitionStyle: 'scale',
    __proto__: 'evil'
  })
  assert.deepEqual({ ...mixed }, {
    theme: 'dark',
    motionSpeed: 'relaxed',
    transitionStyle: 'scale'
  })

  // summaryText surfaces non-default transitionStyle and motionIntensity
  assert.equal(ctx.summaryText({
    settings: { visualStyle: 'yugen', theme: 'dark', transitionStyle: 'scale', motionIntensity: 'subtle' },
    createdAt: '2026-12-28T00:00:00Z'
  }), 'yugen · dark · scale · subtle · 2026-12-28')
  assert.equal(ctx.summaryText({
    settings: { visualStyle: 'default', theme: 'light', transitionStyle: 'slide', motionIntensity: 'full' }
  }), 'light')
})

test('Motion helpers respect motionIntensity, transitionStyle, motionSpeed, and reduced motion', () => {
  const { ctx, settings } = loadMotion()

  // Defaults
  assert.equal(ctx.motionIntensity, 'full')
  assert.equal(ctx.transitionStyle, 'slide')
  assert.equal(ctx.scale, 1)
  assert.equal(ctx.ms(100), 100)
  assert.equal(ctx.stagger(2), 48)
  assert.equal(ctx.staggerMs(3), 48)
  assert.equal(ctx.pulseScale(true), 0.96)
  assert.equal(ctx.pulseScale(false), 1.0)

  // Invalid values fall back safely
  settings.motionIntensity = 'bogus'
  settings.transitionStyle = 'flip'
  assert.equal(ctx.motionIntensity, 'full')
  assert.equal(ctx.transitionStyle, 'slide')

  // Allowlisted transition styles
  for (const style of ['slide', 'fade', 'minimal', 'scale', 'none']) {
    settings.transitionStyle = style
    assert.equal(ctx.transitionStyle, style)
  }

  // Subtle intensity + snappy speed
  settings.motionIntensity = 'subtle'
  settings.motionSpeed = 'snappy'
  assert.equal(ctx.motionIntensity, 'subtle')
  assert.equal(ctx.scale, 0.7)
  assert.equal(ctx.ms(100), 70)
  assert.equal(ctx.stagger(2), Math.round(24 * 0.7))
  assert.equal(ctx.staggerMs(3), 24)
  assert.equal(ctx.pulseScale(true), 0.985)

  // Off intensity collapses stagger & pulse while preserving base ms
  settings.motionIntensity = 'off'
  settings.motionSpeed = 'relaxed'
  assert.equal(ctx.motionIntensity, 'off')
  assert.equal(ctx.scale, 1.35)
  assert.equal(ctx.stagger(5), 0)
  assert.equal(ctx.staggerMs(4), 0)
  assert.equal(ctx.pulseScale(true), 1.0)

  // reducedMotion / eink collapses everything to 0 / 1.0
  settings.motionIntensity = 'full'
  settings.reducedMotion = true
  assert.equal(ctx.ms(240), 0)
  assert.equal(ctx.stagger(5), 0)
  assert.equal(ctx.staggerMs(3), 0)
  assert.equal(ctx.pulseScale(true), 1.0)
  settings.reducedMotion = false
  settings.eink = true
  assert.equal(ctx.ms(240), 0)
  assert.equal(ctx.pulseScale(true), 1.0)
})

test('ReadingPreset.sanitizePrefs filters proto keys, strips control chars, clamps bounds, and rejects invalid types', () => {
  const { ctx: comic } = loadReadingPreset({}, 'comic')
  const rawComic = JSON.parse(`{
    "__proto__": { "evil": true },
    "constructor": "bad",
    "prototype": "bad",
    "readerMode": "strip\\u0007",
    "readerDirection": "diagonal",
    "readerGap": 999,
    "readerWidth": 100,
    "readerCrop": "yes",
    "readerSplitWide": true,
    "readerProgressBar": "controls",
    "novelTheme": "sepia"
  }`)
  const cleanComic = comic.sanitizePrefs(rawComic, 'comic')
  assert.deepEqual({ ...cleanComic }, {
    readerMode: 'strip',
    readerGap: 40,
    readerWidth: 360,
    readerSplitWide: true,
    readerProgressBar: 'controls'
  })
  assert.equal(Object.prototype.hasOwnProperty.call(cleanComic, '__proto__'), false)
  assert.equal(Object.prototype.hasOwnProperty.call(cleanComic, 'novelTheme'), false)
  assert.deepEqual({ ...comic.sanitizePrefs(null, 'comic') }, {})
  assert.deepEqual({ ...comic.sanitizePrefs(['strip'], 'comic') }, {})
  assert.deepEqual({ ...comic.sanitizePrefs({ readerGap: 'abc', readerWidth: NaN, readerCrop: 1 }, 'comic') }, {})

  const { ctx: novel } = loadReadingPreset({}, 'novel')
  const cleanNovel = novel.sanitizePrefs({
    novelTheme: 'sepia',
    novelFont: 'Comic Sans',
    novelSize: 99,
    novelLineHeight: 0.5,
    novelJustify: true,
    novelDim: 2.0,
    readerMode: 'paged'
  }, 'novel')
  assert.deepEqual({ ...cleanNovel }, {
    novelTheme: 'sepia',
    novelFont: 'Comic Sans',
    novelSize: 34,
    novelLineHeight: 1.2,
    novelJustify: true,
    novelDim: 0.8
  })
})

test('ReadingPreset.importJson enforces 64 KB cap, media match, control-char stripping, 32-preset cap, and round-trips', () => {
  const { ctx, settings } = loadReadingPreset({}, 'comic')

  // Empty, malformed, non-object, oversized rejected
  assert.equal(ctx.importJson('').ok, false)
  assert.equal(ctx.importJson('{bad').ok, false)
  assert.equal(ctx.importJson('[]').ok, false)
  assert.equal(ctx.importJson('null').ok, false)
  assert.equal(ctx.importJson('x'.repeat(65537)).ok, false)

  // Wrong media rejected
  assert.equal(ctx.importJson(JSON.stringify({
    name: 'Novel One',
    media: 'novel',
    prefs: { novelTheme: 'paper' }
  })).ok, false)

  // No recognized settings rejected
  assert.equal(ctx.importJson(JSON.stringify({
    name: 'Empty',
    media: 'comic',
    prefs: { __proto__: true, bogusKey: 123 }
  })).ok, false)

  // Valid import strips control chars and round-trips via exportJson
  const imp = ctx.importJson(JSON.stringify({
    version: 1,
    name: 'Manga\u0000Night\u001f',
    media: 'comic',
    prefs: { readerMode: 'paged', readerDirection: 'rtl', readerGap: -5, readerSpread: 'double', novelFont: 'Literata' }
  }))
  assert.equal(imp.ok, true)
  assert.equal(imp.name, 'MangaNight')
  const exported = JSON.parse(ctx.exportJson(imp.id))
  assert.equal(exported.version, 1)
  assert.equal(exported.name, 'MangaNight')
  assert.equal(exported.media, 'comic')
  assert.deepEqual(exported.prefs, {
    readerMode: 'paged',
    readerDirection: 'rtl',
    readerGap: 0,
    readerSpread: 'double'
  })

  // Duplicate & update work cleanly
  const dupId = ctx.duplicate(imp.id)
  assert.ok(dupId)
  assert.equal(ctx.update('missing-id', { readerMode: 'strip' }), false)
  assert.equal(ctx.update(dupId, { bogus: 1 }), false)
  assert.equal(ctx.update(dupId, { readerMode: 'strip' }), true)
  assert.equal(settings.readerPresets.find(p => p.id === dupId).prefs.readerMode, 'strip')

  // 32-preset cap enforced
  for (let i = 0; i < 35; i++) {
    ctx.add(`P${i}`, { readerMode: 'strip' })
  }
  assert.equal(settings.readerPresets.length, 32)
  assert.equal(ctx.importJson(JSON.stringify({
    name: 'Overflow',
    media: 'comic',
    prefs: { readerMode: 'paged' }
  })).ok, false)
})

test('Existing reader settings survive a preset export and import', () => {
  for (const [media, prefs] of Object.entries({
    comic: { readerBrightness: 0.5, readerWarmth: 0.4, readerContrast: 2, readerTapInvert: 'both', readerGuided: true, readerFirstAlone: false },
    novel: { novelFont: 'My installed font', novelIndent: true, novelTapPages: false, novelAutoScrollSpeed: 70 }
  })) {
    const { ctx: source } = loadReadingPreset({}, media)
    const json = source.exportJson(source.add('Night', prefs))
    const { ctx: target } = loadReadingPreset({}, media)
    const result = target.importJson(json)
    assert.equal(result.ok, true)
    assert.deepEqual(JSON.parse(target.exportJson(result.id)).prefs, prefs)
  }
})

test('ReadingPreset.sanitizePrefs rejects coerced numbers, string arrays, and non-finite values', () => {
  const { ctx, settings } = loadReadingPreset({}, 'comic')

  const badNumericInputs = ['', '   ', null, true, false, [], [12], NaN, Infinity, -Infinity]
  for (const bad of badNumericInputs) {
    assert.deepEqual({ ...ctx.sanitizePrefs({ readerGap: bad }, 'comic') }, {}, `readerGap should reject ${String(bad)}`)
  }
  assert.deepEqual({ ...ctx.sanitizePrefs({ readerMode: ['strip'] }, 'comic') }, {})
  assert.deepEqual({ ...ctx.sanitizePrefs({ readerMode: 123 }, 'comic') }, {})
  assert.deepEqual({ ...ctx.sanitizePrefs({ readerGap: 12, readerMode: 'strip' }, 'comic') }, {
    readerGap: 12,
    readerMode: 'strip'
  })

  // update(id, { readerGap: "" }) must not overwrite an existing preset with 0
  const id = ctx.add('Manga', { readerGap: 12 })
  assert.ok(id)
  assert.equal(ctx.update(id, { readerGap: '' }), false)
  assert.equal(settings.readerPresets.find(p => p.id === id).prefs.readerGap, 12)
})

test('ReadingPreset.importJson rejects multibyte UTF-8 payloads over 64 KB even when length <= 65536', () => {
  const { ctx, settings } = loadReadingPreset({}, 'comic')
  // 25,000 CJK chars => UTF-16 length ~25,050 (<= 65,536) but UTF-8 bytes ~75,050 (> 65,536)
  const payload = JSON.stringify({
    name: '日'.repeat(25000),
    media: 'comic',
    prefs: { readerMode: 'strip' }
  })
  assert.ok(payload.length <= 65536)
  assert.ok(Buffer.byteLength(payload, 'utf8') > 65536)
  const res = ctx.importJson(payload)
  assert.equal(res.ok, false)
  assert.equal(settings.readerPresets, undefined)
})

function loadAdvancedSettingsHelpers() {
  const src = readQml('src/qml/settings/AdvancedSettings.qml')
  const fn = extractFunction(src, 'formatFrameStats')
  const makeArgStr = (template) => {
    const obj = {
      text: template,
      arg(v) {
        const idx = obj.nextIdx || 1
        obj.nextIdx = idx + 1
        obj.text = obj.text.replace(`%${idx}`, String(v))
        return obj
      },
      toString() { return obj.text },
      valueOf() { return obj.text },
      [Symbol.toPrimitive]() { return obj.text }
    }
    return obj
  }
  const ctx = {
    qsTr: (s) => makeArgStr(s)
  }
  vm.createContext(ctx)
  vm.runInContext(fn, ctx)
  return ctx
}

function loadUpdatesPageHelpers() {
  const src = readQml('src/qml/pages/UpdatesPage.qml')
  const fn = extractFunction(src, 'filterDays')
  const ctx = {}
  vm.createContext(ctx)
  vm.runInContext(fn, ctx)
  return ctx
}

function loadHistoryPageHelpers() {
  const src = readQml('src/qml/pages/HistoryPage.qml')
  const fn = extractFunction(src, 'filterHistoryDays')
  const ctx = {}
  vm.createContext(ctx)
  vm.runInContext(fn, ctx)
  return ctx
}

test('AdvancedSettings.formatFrameStats handles empty, normal, slow frames, and render times', () => {
  const { formatFrameStats } = loadAdvancedSettingsHelpers()

  assert.match(String(formatFrameStats(null)), /No frames captured/)
  assert.match(String(formatFrameStats({})), /No frames captured/)
  assert.match(String(formatFrameStats({ intervals: [], renders: [] })), /No frames captured/)

  const normal = String(formatFrameStats({ intervals: [16.0, 16.0, 16.0, 16.0], renders: [] }))
  assert.match(normal, /4 frames/)
  assert.match(normal, /~63 fps/)
  assert.match(normal, /0 slow/)
  assert.doesNotMatch(normal, /render avg/)

  const withSlowAndRenders = String(formatFrameStats({
    intervals: [10, 15, 20, 30, 50],
    renders: [2.0, 4.0, 6.0]
  }))
  assert.match(withSlowAndRenders, /5 frames/)
  assert.match(withSlowAndRenders, /3 slow/)
  assert.match(withSlowAndRenders, /avg 25\.0 ms/)
  assert.match(withSlowAndRenders, /worst 50\.0 ms/)
  assert.match(withSlowAndRenders, /render avg 4\.0 ms, worst 6\.0 ms/)
})

test('UpdatesPage.filterDays filters by media, title query, unreadOnly with marks override, and drops empty days', () => {
  const { filterDays } = loadUpdatesPageHelpers()
  const sample = [
    {
      day: '2026-12-28',
      series: [
        { id: 'c1', media: 'comic', title: 'Alpha Blade', units: [{ key: 'u1', read: false }, { key: 'u2', read: true }] },
        { id: 'n1', media: 'novel', title: 'Beta Chronicles', units: [{ key: 'u1', read: false }] }
      ]
    },
    {
      day: '2026-12-27',
      series: [
        { id: 'a1', media: 'anime', title: 'Gamma Quest', units: [{ key: 'u1', read: true }] }
      ]
    }
  ]

  assert.equal(filterDays([], '', '', false, {}).length, 0)
  assert.equal(filterDays(null, '', '', false, {}).length, 0)

  const all = filterDays(sample, '', '', false, {})
  assert.equal(all.length, 2)
  assert.equal(all[0].items.length, 2)
  assert.equal(all[1].items.length, 1)

  const comics = filterDays(sample, 'comic', '', false, {})
  assert.equal(comics.length, 1)
  assert.equal(comics[0].items[0].series.id, 'c1')

  const searched = filterDays(sample, '', '  CHRONICLES ', false, {})
  assert.equal(searched.length, 1)
  assert.equal(searched[0].items[0].series.id, 'n1')

  // Alpha Blade has u1 unread, u2 read; overriding u1 -> read drops Alpha Blade under unreadOnly
  const unreadDefault = filterDays(sample, '', '', true, {})
  assert.equal(unreadDefault.length, 1)
  assert.equal(unreadDefault[0].items.length, 2)

  const unreadWithMarks = filterDays(sample, '', '', true, {
    'c1\nu1': { read: true },
    'a1\nu1': { read: false }
  })
  assert.equal(unreadWithMarks.length, 2)
  assert.deepEqual(Array.from(unreadWithMarks[0].items, x => x.series.id), ['n1'])
  assert.deepEqual(Array.from(unreadWithMarks[1].items, x => x.series.id), ['a1'])
})

test('HistoryPage.filterHistoryDays filters by media, title query, statusFilter, and groups consecutive days', () => {
  const { filterHistoryDays } = loadHistoryPageHelpers()
  const rows = [
    { id: '1', media: 'comic', title: 'Solo Leveling', completed: false, progressAt: 100 },
    { id: '2', media: 'novel', title: 'Shadow Slave', completed: true, progressAt: 100 },
    { id: '3', media: 'anime', title: 'Frieren', completed: true, progressAt: 200 },
    { id: '4', media: 'comic', title: 'Solo Dungeon', completed: false, progressAt: 200 }
  ]
  const labelFn = (ts) => ts === 100 ? 'Today' : 'Yesterday'

  assert.equal(filterHistoryDays([], '', '', 'all', labelFn).length, 0)
  assert.equal(filterHistoryDays(null, '', '', 'all', labelFn).length, 0)

  const all = filterHistoryDays(rows, '', '', 'all', labelFn)
  assert.equal(all.length, 2)
  assert.equal(all[0].label, 'Today')
  assert.equal(all[0].items.length, 2)
  assert.equal(all[1].label, 'Yesterday')
  assert.equal(all[1].items.length, 2)

  const inProgress = filterHistoryDays(rows, '', '', 'progress', labelFn)
  assert.equal(inProgress.length, 2)
  assert.deepEqual(Array.from(inProgress, d => d.items[0].id), ['1', '4'])

  const finished = filterHistoryDays(rows, '', '', 'finished', labelFn)
  assert.equal(finished.length, 2)
  assert.deepEqual(Array.from(finished, d => d.items[0].id), ['2', '3'])

  const filtered = filterHistoryDays(rows, 'comic', 'solo', 'progress', labelFn)
  assert.equal(filtered.length, 2)
  assert.equal(filtered[0].items[0].title, 'Solo Leveling')
  assert.equal(filtered[1].items[0].title, 'Solo Dungeon')

  const none = filterHistoryDays(rows, 'novel', 'frieren', 'finished', labelFn)
  assert.equal(none.length, 0)
})

function loadLibraryPageHelpers() {
  const src = readQml('src/qml/pages/LibraryPage.qml')
  const fn = extractFunction(src, 'formatEntriesCsv')
  const ctx = {}
  vm.createContext(ctx)
  vm.runInContext(fn, ctx)
  return ctx
}

function loadLibraryCareHelpers() {
  const src = readQml('src/qml/pages/LibraryCare.qml')
  const fns = ['sourceLabel', 'formatHealthReport'].map(n => extractFunction(src, n)).join('\n\n')
  const ctx = {
    Novels: {
      sources() { return [{ key: 'n_demo', label: 'Demo Novels' }] }
    },
    Comics: {
      sourceLabel(k) { return k === 'c_demo' ? 'Demo Comics' : k }
    },
    Extensions: {
      offering(k) { return k === 'ext:foo' ? { source: 'Foo Ext' } : {} }
    },
    qsTranslate: (_ctx, s) => s
  }
  vm.createContext(ctx)
  vm.runInContext(fns, ctx)
  return ctx
}

function loadExtensionsPageHelpers() {
  const src = readQml('src/qml/pages/ExtensionsPage.qml')
  const fn = extractFunction(src, 'formatInstalledList')
  const ctx = {}
  vm.createContext(ctx)
  vm.runInContext(fn, ctx)
  return ctx
}

function loadNovelReaderHelpers() {
  const src = readQml('src/qml/pages/NovelReader.qml')
  const fns = ['countChapterWords', 'estimateReadMinutes', 'formatSleepCountdown']
    .map(n => extractFunction(src, n)).join('\n\n')
  const ctx = {}
  vm.createContext(ctx)
  vm.runInContext(fns, ctx)
  return ctx
}

function loadAnimeDetailsHelpers() {
  const src = readQml('src/qml/pages/AnimeDetails.qml')
  const fn = extractFunction(src, 'remainingRuntimeSeconds')
  const ctx = {}
  vm.createContext(ctx)
  vm.runInContext(fn, ctx)
  return ctx
}

function loadSettingsSearchHelpers() {
  const src = readQml('src/qml/settings/SettingsSearch.qml')
  const fn = extractFunction(src, 'addRecentSearch')
  const ctx = {}
  vm.createContext(ctx)
  vm.runInContext(fn, ctx)
  return ctx
}

function loadKeyboardSettingsHelpers({ profile = '', profileFor = () => '', labels = () => [] } = {}) {
  const src = readQml('src/qml/settings/KeyboardSettings.qml')
  const fn = extractFunction(src, 'formatCheatSheet')
  const ctx = {
    qsTr: (s) => s,
    pane: { profile, profileFor },
    Keymap: { labels }
  }
  vm.createContext(ctx)
  vm.runInContext(fn, ctx)
  return ctx
}

function loadPlaylistPageHelpers() {
  const src = readQml('src/qml/pages/PlaylistPage.qml')
  const fn = extractFunction(src, 'formatTracklist')
  const ctx = {
    qsTr: (s) => s,
    MusicQueue: {
      lengthText(sec) {
        const s = Math.max(0, Math.floor(sec))
        const m = Math.floor(s / 60)
        const r = s % 60
        return `${m}:${r < 10 ? '0' : ''}${r}`
      }
    }
  }
  vm.createContext(ctx)
  vm.runInContext(fn, ctx)
  return ctx
}

test('HistoryPage.filterHistoryDays enforces rangeFilter (today, 7d, 30d, all) against nowSec', () => {
  const { filterHistoryDays } = loadHistoryPageHelpers()
  const refDate = new Date(2026, 11, 29, 15, 0, 0) // local time Dec 29 2026 15:00
  const nowSec = Math.floor(refDate.getTime() / 1000)
  const startOfToday = new Date(refDate.getTime())
  startOfToday.setHours(0, 0, 0, 0)
  const todayStartSec = Math.floor(startOfToday.getTime() / 1000)

  const rows = [
    { id: 'now', media: 'comic', title: 'Now', progressAt: nowSec - 60 },
    { id: 'today_edge', media: 'comic', title: 'Today Edge', progressAt: todayStartSec },
    { id: 'yesterday', media: 'comic', title: 'Yesterday', progressAt: todayStartSec - 1 },
    { id: 'd7_in', media: 'novel', title: '7d In', progressAt: nowSec - 7 * 86400 },
    { id: 'd7_out', media: 'novel', title: '7d Out', progressAt: nowSec - 7 * 86400 - 1 },
    { id: 'd30_in', media: 'anime', title: '30d In', progressAt: nowSec - 30 * 86400 },
    { id: 'd30_out', media: 'anime', title: '30d Out', progressAt: nowSec - 30 * 86400 - 1 },
    { id: 'zero', media: 'anime', title: 'No Timestamp', progressAt: 0 }
  ]
  const labelFn = () => 'Group'
  const idsOf = (days) => days.length ? Array.from(days[0].items, x => x.id) : []

  assert.deepEqual(idsOf(filterHistoryDays(rows, '', '', 'all', labelFn, 'today', nowSec)), ['now', 'today_edge'])
  assert.deepEqual(idsOf(filterHistoryDays(rows, '', '', 'all', labelFn, '7d', nowSec)), ['now', 'today_edge', 'yesterday', 'd7_in'])
  assert.deepEqual(idsOf(filterHistoryDays(rows, '', '', 'all', labelFn, '30d', nowSec)), ['now', 'today_edge', 'yesterday', 'd7_in', 'd7_out', 'd30_in'])
  assert.deepEqual(idsOf(filterHistoryDays(rows, '', '', 'all', labelFn, 'all', nowSec)), [
    'now', 'today_edge', 'yesterday', 'd7_in', 'd7_out', 'd30_in', 'd30_out', 'zero'
  ])
  // Unknown rangeFilter behaves as 'all' (cutoff 0)
  assert.equal(idsOf(filterHistoryDays(rows, '', '', 'all', labelFn, 'bogus', nowSec)).length, 8)
})

test('LibraryPage.formatEntriesCsv handles empty/null, defaults, and RFC 4180 escaping', () => {
  const { formatEntriesCsv } = loadLibraryPageHelpers()
  const header = 'Title,Media,Category,Source,Unread,Favourite'
  assert.equal(formatEntriesCsv(null), header)
  assert.equal(formatEntriesCsv([]), header)
  assert.match(formatEntriesCsv([{ title: '=1+1', source: ' @test' }]), /'=1\+1,.*' @test,/)

  const csv = formatEntriesCsv([
    { title: 'Simple', media: 'comic', source: 'mangadex', unread: 3, favourite: true },
    { title: 'Comma, "Quote"\r\nLine2', media: 'novel', category: 'completed', sourceLabel: 'My, Source', unread: 0, favourite: false }
  ])
  assert.equal(csv, [
    header,
    'Simple,comic,reading,mangadex,3,yes',
    '"Comma, ""Quote""\r\nLine2",novel,completed,"My, Source",0,no'
  ].join('\n'))
})

test('LibraryCare.formatHealthReport handles empty/null, source labels, and 15-item truncation', () => {
  const { formatHealthReport } = loadLibraryCareHelpers()

  const empty = formatHealthReport(null, null)
  assert.match(empty, /^SCANCORE Library Health Report\n/)
  assert.match(empty, /Sync conflicts: 0/)
  assert.match(empty, /Offline gaps: 0/)
  assert.match(empty, /Dead sources: 0/)
  assert.match(empty, /Not answering: 0/)
  assert.match(empty, /Stopped updating: 0/)
  assert.match(empty, /Duplicate groups: 0/)
  assert.doesNotMatch(empty, /\nDead sources:\n/)
  assert.doesNotMatch(empty, /Not answering \(sample\):/)

  const sources = Array.from({ length: 18 }, (_, i) => ({
    media: i === 0 ? 'novel' : (i === 1 ? 'comic' : 'comic'),
    source: i === 0 ? 'n_demo' : (i === 1 ? 'c_demo' : (i === 2 ? 'ext:foo' : `unknown:s${i}`)),
    count: i + 1,
    days: i + 10
  }))
  const failing = Array.from({ length: 20 }, (_, i) => ({
    media: 'comic',
    source: 'c_demo',
    title: i === 0 ? '' : `Fail ${i}`,
    days: i + 1
  }))
  const rep = {
    gaps: [{}, {}],
    sources,
    failing,
    stalled: [{}],
    duplicates: [{}, {}, {}]
  }
  const text = formatHealthReport([{}, {}, {}, {}], rep)
  assert.match(text, /Sync conflicts: 4/)
  assert.match(text, /Offline gaps: 2/)
  assert.match(text, /Dead sources: 18/)
  assert.match(text, /Not answering: 20/)
  assert.match(text, /Stopped updating: 1/)
  assert.match(text, /Duplicate groups: 3/)
  assert.match(text, /- Demo Novels \(1 series, 10 days\)/)
  assert.match(text, /- Demo Comics \(2 series, 11 days\)/)
  assert.match(text, /- Foo Ext \(3 series, 12 days\)/)
  assert.match(text, /- Unknown extension \(4 series, 13 days\)/)
  // Truncated to 15 items per section
  assert.doesNotMatch(text, /16 series, 25 days/)
  assert.doesNotMatch(text, /Fail \d+/)
})

test('ExtensionsPage.formatInstalledList handles empty/null, fallbacks, singular/plural sources', () => {
  const { formatInstalledList } = loadExtensionsPageHelpers()
  assert.equal(formatInstalledList(null), '')
  assert.equal(formatInstalledList([]), '')

  const text = formatInstalledList([
    { name: 'Alpha', pkg: 'org.alpha', version: '1.2', kind: 'comic', sources: ['a'] },
    { pkg: 'org.beta', sources: ['a', 'b', 'c'] },
    { name: 'Gamma', version: '2.0', sourceCount: 1 },
    { name: 'Delta', sourceCount: 0 }
  ])
  assert.equal(text, [
    'Alpha (v1.2) [comic] — 1 source',
    'org.beta — 3 sources',
    'Gamma (v2.0) — 1 source',
    'Delta'
  ].join('\n'))
})

test('NovelReader helpers count words (Latin + CJK), estimate minutes, and format sleep countdown', () => {
  const { countChapterWords, estimateReadMinutes, formatSleepCountdown } = loadNovelReaderHelpers()

  // countChapterWords
  assert.equal(countChapterWords(null), 0)
  assert.equal(countChapterWords([]), 0)
  assert.equal(countChapterWords([null, { text: '' }]), 0)
  const latinWords = countChapterWords([{ text: 'a'.repeat(60) }])
  assert.equal(latinWords, 10)
  const cjkWords = countChapterWords([{ text: '漢'.repeat(17) }])
  assert.equal(cjkWords, 10)
  // Sampling stops updating share after seen > 6000
  const sampled = countChapterWords([{ text: 'a'.repeat(6001) }, { text: '漢'.repeat(600) }])
  assert.equal(sampled, Math.round(6601 / 6))

  // estimateReadMinutes
  assert.equal(estimateReadMinutes(0, 0, 230), 0)
  assert.equal(estimateReadMinutes(-50, 0, 230), 0)
  assert.equal(estimateReadMinutes(1000, 1, 230), 0)
  assert.equal(estimateReadMinutes(1000, 1.5, 230), 0)
  assert.equal(estimateReadMinutes(230, 0, 0), 1)
  assert.equal(estimateReadMinutes(460, -0.5, 230), 2)
  assert.equal(estimateReadMinutes(120, 0.5, 10), 1) // wpm clamped to 60

  // formatSleepCountdown
  assert.equal(formatSleepCountdown(1000, 1000), '0:00')
  assert.equal(formatSleepCountdown(500, 1000), '0:00')
  assert.equal(formatSleepCountdown(1001, 1000), '0:01') // ceil
  assert.equal(formatSleepCountdown(65000, 0), '1:05')
  assert.equal(formatSleepCountdown(3605000, 0), '1:00:05')
  assert.equal(formatSleepCountdown(7384000, 0), '2:03:04')
})

test('AnimeDetails.remainingRuntimeSeconds computes remaining time with precedence and edge cases', () => {
  const { remainingRuntimeSeconds } = loadAnimeDetailsHelpers()
  assert.equal(remainingRuntimeSeconds(null, {}, 24, 0), 0)
  assert.equal(remainingRuntimeSeconds([], {}, 24, 0), 0)

  const eps = [
    { key: 'e1' },
    { key: 'e2' },
    { key: 'e3' },
    null
  ]
  const progress = { e1: { completed: true }, e2: { completed: false } }
  // 3 episodes left (e2, e3, null) * 24 min = 4320 sec
  assert.equal(remainingRuntimeSeconds(eps, progress, 24, 0), 3 * 24 * 60)
  // perUnitSeconds takes precedence over defaultMinutes
  assert.equal(remainingRuntimeSeconds(eps, progress, 24, 1500.4), Math.round(3 * 1500.4))
  // null progressMap counts all
  assert.equal(remainingRuntimeSeconds([{ key: 'e1' }, { key: 'e2' }], null, 20, 0), 2400)
  // all completed -> 0
  assert.equal(remainingRuntimeSeconds([{ key: 'e1' }], { e1: { completed: true } }, 24, 1440), 0)
  // no duration -> 0
  assert.equal(remainingRuntimeSeconds([{ key: 'e1' }], {}, 0, 0), 0)
})

test('SettingsSearch.addRecentSearch trims, dedupes case-insensitively, drops blanks/non-strings, and caps at 5', () => {
  const { addRecentSearch } = loadSettingsSearchHelpers()
  assert.deepEqual(Array.from(addRecentSearch(['a', 'b', 'c', 'd', 'e', 'f'], '   ')), ['a', 'b', 'c', 'd', 'e'])
  assert.deepEqual(Array.from(addRecentSearch(null, 'Theme')), ['Theme'])
  assert.deepEqual(
    Array.from(addRecentSearch(['dark', 42, '', '  ', 'font', 'motion', 'backup'], '  DARK  ')),
    ['DARK', 'font', 'motion', 'backup']
  )
  assert.deepEqual(
    Array.from(addRecentSearch(['1', '2', '3', '4', '5'], 'new')),
    ['new', '1', '2', '3', '4']
  )
})

test('KeyboardSettings.formatCheatSheet handles profiles, empty scopes, unbound actions, and multiple keys', () => {
  const { formatCheatSheet } = loadKeyboardSettingsHelpers({
    profile: 'vim',
    profileFor: (id) => id === 'next' ? 'reader' : 'global',
    labels: (id, prof) => {
      if (id === 'next' && prof === 'reader') return ['j', 'Down']
      if (id === 'open') return ['Ctrl+O']
      return []
    }
  })

  const empty = formatCheatSheet([], [])
  assert.equal(empty, 'SCANCORE Keyboard Shortcuts (vim)')

  const sheet = formatCheatSheet(
    [
      { id: 'open', scope: 'nav', label: 'Open' },
      { id: 'next', scope: 'reader', label: 'Next page' },
      { id: 'quit', scope: 'nav', label: 'Quit' }
    ],
    [
      { scope: 'nav', title: 'Navigation' },
      { scope: 'empty', title: 'Empty Scope' },
      { scope: 'reader', title: 'Reader' }
    ]
  )
  assert.equal(sheet, [
    'SCANCORE Keyboard Shortcuts (vim)',
    '',
    '## Navigation',
    '- Open: Ctrl+O',
    '- Quit: Unbound',
    '',
    '## Reader',
    '- Next page: j / Down'
  ].join('\n'))

  const noProfile = loadKeyboardSettingsHelpers().formatCheatSheet([], [])
  assert.equal(noProfile, 'SCANCORE Keyboard Shortcuts')
})

test('PlaylistPage.formatTracklist handles empty/null, title header, artist formats, and duration fallbacks', () => {
  const { formatTracklist } = loadPlaylistPageHelpers()
  assert.equal(formatTracklist(null), '')
  assert.equal(formatTracklist({ title: 'Empty', songs: [] }), '')

  const text = formatTracklist({
    title: 'Night Drive',
    songs: [
      { title: 'One', artists: ['A', 'B'], seconds: 125 },
      { title: 'Two', artist: 'Solo', duration: 60 },
      { title: '', artists: '' },
      null
    ]
  })
  assert.equal(text, [
    'Night Drive',
    '1. One — A, B (2:05)',
    '2. Two — Solo (1:00)',
    '3. Untitled',
    '4. Untitled'
  ].join('\n'))

  // Without playlist title
  assert.equal(formatTracklist({ songs: [{ title: 'Only' }] }), '1. Only')
})

test('ThemePresetsPanel.filterPresets matches name and summaryText case-insensitively and handles edge cases', () => {
  const { ctx } = loadThemePresetsPanel()
  assert.deepEqual(Array.from(ctx.filterPresets(null, 'dark')), [])

  const list = [
    { id: '1', name: 'Midnight Glass', settings: { theme: 'dark', visualStyle: 'yugen' } },
    null,
    { id: '2', name: 'Paper Day', settings: { theme: 'light', transitionStyle: 'scale' } },
    { id: '3', name: 'Retro Glow', settings: { theme: 'dark', motionIntensity: 'subtle' } }
  ]
  assert.equal(ctx.filterPresets(list, ''), list)
  assert.equal(ctx.filterPresets(list, '   '), list)
  assert.equal(ctx.filterPresets(list, 123), list)

  assert.deepEqual(Array.from(ctx.filterPresets(list, 'glass'), p => p.id), ['1'])
  assert.deepEqual(Array.from(ctx.filterPresets(list, 'YUGEN'), p => p.id), ['1'])
  assert.deepEqual(Array.from(ctx.filterPresets(list, '  SCALE '), p => p.id), ['2'])
  assert.deepEqual(Array.from(ctx.filterPresets(list, 'dark'), p => p.id), ['1', '3'])
  assert.deepEqual(Array.from(ctx.filterPresets(list, 'nonexistent')), [])
})

test('native reader actions use the active passage and preserve select-all', () => {
  const src = readQml('src/qml/pages/NovelReader.qml')
  const events = []
  const ctx = vm.createContext({
    selection: { overlaps: true, selectAll() { events.push('all') } },
    menuText: 'Sample text',
    App: { copy(t) { events.push(t) } },
    updateReaderMenu() { events.push('refresh') },
    saveHighlight(remove) { events.push(remove ? 'remove' : 'highlight') },
    clearSelection() { events.push('clear') }
  })
  vm.runInContext(extractFunction(src, 'readerAction'), ctx)
  ctx.readerAction(4)
  ctx.readerAction(2)
  ctx.selection.overlaps = false
  ctx.readerAction(2)
  ctx.readerAction(0)
  ctx.selection = null
  ctx.readerAction(0)
  assert.deepEqual(events, ['all', 'refresh', 'remove', 'highlight', 'Sample text', 'clear'])
})

test('torrent actions require a manual choice, including after reconnect', () => {
  const src = readQml('src/qml/pages/WatchPage.qml')
  const calls = []
  const hash = 'a'.repeat(40)
  const h = { name: 'Mock', videos: [], torrents: [{ hash, fileIdx: 0, title: 'Episode' }] }
  const ctx = vm.createContext({
    nativeStream: true, torBox: false, videoState: { hosters: [h] },
    qsTranslate: (_, text) => text, qsTr: text => text,
    pickGrace: { stop() {} }, progressReady: false, resolveTask: null,
    currentId: '', position: 0, refreshedStream: false, dropSubtitles() {}, resetSamples() {},
    Anime: {
      openMagnet(id) { calls.push(id); return true },
      torBoxVideo(t) {
        calls.push(t.fileIdx)
        return { finished: { connect() {} }, failed: { connect() {} } }
      }
    }
  })
  const choices = () => vm.runInContext(extractBlockProp(src, 'streams'), ctx)
  const [external] = choices()
  assert.equal(choices().length, 1)
  assert.equal(external.type, 'magnet')
  ctx.torBox = true
  h.videos = [{ id: 'direct', url: 'https://cdn.test/video', title: 'Direct' }]
  const [direct, play, magnet] = choices()
  assert.equal(direct.type, 'video')
  assert.equal(play.type, 'debrid')
  vm.runInContext(extractFunction(src, 'playVideo') + '\n' + extractFunction(src, 'pickServer'), ctx)
  ctx.playVideo(play)
  ctx.playVideo(magnet)
  assert.deepEqual(calls, [])
  ctx.pickServer(magnet)
  ctx.pickServer(play)
  assert.deepEqual(calls, [hash, 0])
})
