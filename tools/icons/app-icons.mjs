// The app's icons to choose from (Settings → Theme → App icon), drawn from
// the logo (resources/branding/scancore.svg): node tools/icons/app-icons.mjs [out]
//   resources/branding/icons/<key>.svg       computers, the choice itself, and iOS (tools/ios/icons.sh)
//   packaging/android/res/…                   the phone's: a ground and the mark on it (adaptive icons)
// A key stays for good once released: phones remember which one they show.
import fs from 'node:fs'
const out = (process.argv[2] || '.') + '/', res = out + 'packaging/android/res/'
const logo = fs.readFileSync('resources/branding/scancore.svg', 'utf8')
const paths = [...logo.matchAll(/ d="([^"]+)"/g)].map((m) => m[1].replace(/\s+/g, ' ').trim())
const at = { x: 66.56, y: 162.1, by: 0.25377 }

// Everything is drawn on a 512 square; a phone shows the middle of a larger
// one (108 of which 72 are seen) and cuts its own shape out of it.
const EDGE = 128, SIZE = 512 + 2 * EDGE
const n = (v) => +v.toFixed(1)
const dots = () => {
    let d = ''
    for (let row = 0; row < 14; ++row)
        for (let x = -EDGE + (row % 2 ? 14 : 0); x < 512 + EDGE; x += 28) {
            const y = 386 + row * 24, r = Math.min(15, 3 + row * 2.1)
            if (y < 512 + EDGE) d += `M${n(x - r)} ${y}a${n(r)} ${n(r)} 0 1 0 ${n(2 * r)} 0a${n(r)} ${n(r)} 0 1 0 ${n(-2 * r)} 0z`
        }
    return d
}
// [key, ground, mark, shapes on the ground: [colour, path]]
const icons = [
    ['black', '#0a0a0a', '#ffffff'],
    ['white', '#f4f4f5', '#0a0a0a'],
    ['paper', '#ece4d4', '#1b1713'],
    ['red', '#d8262c', '#ffffff'],
    ['blue', '#2347e8', '#ffffff'],
    ['yellow', '#f6c915', '#0a0a0a'],
    ['dots', '#f4f4f5', '#0a0a0a', [['#0a0a0a', dots()]]],
    // Three panels, the mark in the middle one.
    ['comic', '#0a0a0a', '#ffffff', [['#f4f4f5', 'M-128 -128H640V86L-128 164z'], ['#d8262c', 'M-128 426L640 348V640H-128z']]],
]
const write = (name, text) => { fs.mkdirSync(name.slice(0, name.lastIndexOf('/')), { recursive: true }); fs.writeFileSync(name, text) }
const say = '<!-- Drawn by tools/icons/app-icons.mjs. -->'
for (const [key, ground, mark, shapes = []] of icons) {
    write(`${out}resources/branding/icons/${key}.svg`,
        `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512"><rect width="512" height="512" fill="${ground}"/>`
        + shapes.map(([c, d]) => `<path fill="${c}" d="${d}"/>`).join('')
        + `<g transform="translate(${at.x} ${at.y}) scale(${at.by})"><g fill="${mark}" transform="translate(0 740) scale(0.1 -0.1)">${paths.map((d) => `<path d="${d}"/>`).join('')}</g></g></svg>\n`)
    const vector = (body) => `<?xml version="1.0" encoding="utf-8"?>\n${say}\n<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="${SIZE}" android:viewportHeight="${SIZE}">\n${body}</vector>\n`
    write(`${res}drawable/icon_${key}_ground.xml`, vector(`    <path android:fillColor="${ground}" android:pathData="M0 0H${SIZE}V${SIZE}H0z" />\n`
        + (shapes.length ? `    <group android:translateX="${EDGE}" android:translateY="${EDGE}">\n${shapes.map(([c, d]) => `        <path android:fillColor="${c}" android:pathData="${d}" />\n`).join('')}    </group>\n` : '')))
    write(`${res}drawable/icon_${key}_mark.xml`, vector(`    <group android:translateX="${n(at.x + EDGE)}" android:translateY="${n(at.y + EDGE)}" android:scaleX="${at.by}" android:scaleY="${at.by}">\n        <group android:translateY="740" android:scaleX="0.1" android:scaleY="-0.1">\n${paths.map((d) => `            <path android:fillColor="${mark}" android:pathData="${d}" />\n`).join('')}        </group>\n    </group>\n`))
    write(`${res}mipmap-anydpi-v26/ic_launcher${key === 'black' ? '' : '_' + key}.xml`, `<?xml version="1.0" encoding="utf-8"?>\n${say}\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n    <background android:drawable="@drawable/icon_${key}_ground" />\n    <foreground android:drawable="@drawable/icon_${key}_mark" />\n    <!-- "Themed icons" (Android 13+): the wallpaper's colours. -->\n    <monochrome android:drawable="@drawable/icon_black_mark" />\n</adaptive-icon>\n`)
}
console.log(icons.map(([key]) => key).join(' '))
