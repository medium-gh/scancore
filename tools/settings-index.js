// Builds src/qml/settings/SettingsIndex.qml: every row of every Settings
// category, so Settings' search finds single settings and changes simple
// ones in place. Run with node after changing a settings page:
//   node tools/settings-index.js
const fs = require('fs');
const path = require('path');
const dir = path.join(__dirname, '..', 'src', 'qml', 'settings');
const cats = {
  'ProfileSettings.qml': 'account', 'AccountSettings.qml': 'sync', 'ProfilesSettings.qml': 'profiles',
  'ConnectionsSettings.qml': 'connections', 'ThemeSettings.qml': 'theme', 'HomeSettings.qml': 'home', 'InterfaceSettings.qml': 'interface',
  'AccessibilitySettings.qml': 'accessibility', 'KeyboardSettings.qml': 'keyboard',
  'ReadingSettings.qml': 'reading', 'AnimeSettings.qml': 'anime',
  'LibrarySettings.qml': 'library', 'NotificationsSettings.qml': 'notifications',
  'PrivacySettings.qml': 'privacy', 'SourcesSettings.qml': 'sources',
  'StorageSettings.qml': 'storage', 'AdvancedSettings.qml': 'advanced', 'AboutSettings.qml': 'about'
};
const str = (s) => {
  if (!s) return null;
  let m = s.match(/^\s*qsTr\("((?:[^"\\]|\\.)*)"\)\s*$/);
  if (m) return { text: m[1] };
  m = s.match(/^\s*qsTranslate\("([^"]+)",\s*"((?:[^"\\]|\\.)*)"\)\s*$/);
  if (m) return { ctx: m[1], text: m[2] };
  return null;
};
// Where a row shows: only simple platform tests are understood.
const where = (expr) => {
  if (!expr) return '';
  const e = expr.trim();
  const known = { '!App.mobile': 'desktop', 'App.mobile': 'mobile', 'App.platform === "windows"': 'windows',
    'App.platform === "android"': 'android', 'App.platform !== "android"': 'notandroid', 'App.platform === "ios"': 'ios',
    'Theme.pairs': 'pairs' };
  return known[e] !== undefined ? known[e] : '?';
};
const out = [];
for (const [file, cat] of Object.entries(cats)) {
  const src = fs.readFileSync(path.join(dir, file), 'utf8').replace(/\r\n/g, '\n');
  const ctx = file.replace('.qml', '');
  const lines = src.split('\n');
  // A stack of open blocks: {type, depth, info}.
  const stack = [];
  let depth = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const open = line.match(/^\s*([A-Z][A-Za-z]*)\s*\{\s*(.*)$/);
    if (open) stack.push({ type: open[1], depth, info: {}, start: i });
    const top = stack[stack.length - 1];
    const prop = line.match(/^\s*(title|description|visible):\s*(.*)$/);
    if (prop && top && top.depth === depth - (open ? 0 : 1) && (top.type === 'SettingRow' || top.type === 'SettingsGroup'))
      top.info[prop[1]] = prop[2];
    for (const ch of line.replace(/"(?:[^"\\]|\\.)*"/g, '""')) {
      if (ch === '{') depth++;
      else if (ch === '}') {
        depth--;
        while (stack.length && stack[stack.length - 1].depth >= depth) {
          const b = stack.pop();
          if (b.type !== 'SettingRow') continue;
          const title = str(b.info.title);
          if (!title) continue;
          const group = [...stack].reverse().find((x) => x.type === 'SettingsGroup');
          const body = lines.slice(b.start, i + 1).join('\n');
          const e = { cat, ctx: title.ctx || ctx, title: title.text };
          const d = str(b.info.description);
          if (d) e.desc = d.text, e.descCtx = d.ctx || ctx;
          const g = group && str(group.info.title);
          if (g) e.group = g.text, e.groupCtx = g.ctx || ctx;
          const shown = [b.info.visible, group && group.info.visible].filter(Boolean).map(where);
          if (shown.includes('?')) e.conditional = true;
          const only = shown.find((s) => s && s !== '?');
          if (only) e.only = only;
          // One simple control: a Toggle or a Segmented bound to one setting.
          const toggles = body.match(/Toggle\s*\{/g) || [];
          const segs = body.match(/Segmented\s*\{/g) || [];
          const t = body.match(/Toggle\s*\{\s*checked:\s*App\.settings\.(\w+)\s*(!== false|=== true)?\s*;\s*onToggled:\s*App\.setSetting\("(\w+)",\s*checked\)\s*\}/);
          if (toggles.length === 1 && segs.length === 0 && t && t[1] === t[3])
            e.toggle = { key: t[1], def: t[2] === '!== false' };
          const s = body.match(/Segmented\s*\{\s*\n?\s*options:\s*(\[[\s\S]*?\])\s*\n\s*value:\s*([^\n]*)\n\s*onPicked:\s*\(v\)\s*=>\s*App\.setSetting\("(\w+)",\s*v\)/);
          if (segs.length === 1 && toggles.length === 0 && s) {
            const opts = [];
            const re = /\{\s*value:\s*("(?:[^"]*)"|-?[\d.]+|true|false),\s*label:\s*(qsTr\("[^"]*"\)|qsTranslate\("[^"]+",\s*"[^"]*"\)|"[^"]*")\s*\}/g;
            let m, count = 0;
            for (const _ of s[1].matchAll(/value:/g)) count++;
            while ((m = re.exec(s[1]))) {
              const l = str(m[2]) || { text: JSON.parse(m[2]) };
              opts.push({ value: JSON.parse(m[1]), label: l.text, ctx: l.ctx || ctx });
            }
            const def = s[2].match(/^App\.settings\.(\w+)\s*(?:\|\||\?\?)\s*("[^"]*"|-?[\d.]+)\s*$/);
            if (opts.length && opts.length === count && def && def[1] === s[3])
              e.seg = { key: s[3], def: JSON.parse(def[2]), options: opts };
          }
          const keys = [...new Set([...body.matchAll(/App\.setSetting\("(\w+)"/g)].map((m) => m[1]))];
          if (keys.length) e.keys = keys;
          out.push(e);
        }
      }
    }
  }
}
const body = JSON.stringify(out, null, 1).replace(/\n\s*/g, ' ');
const qml = `import QtQuick

// Generated by tools/settings-index.js from the pages in this folder: do not
// edit by hand. Every Settings row: its category (cat), group and title (with
// their translation contexts), where it shows (only), whether something else
// hides it (conditional), and a toggle or segmented control simple enough to
// change from search.
QtObject {
    readonly property var entries: ${body}
}
`;
const checkOnly = process.argv.includes('--check');
const targetPath = path.join(dir, 'SettingsIndex.qml');
const stats = out.length + ' rows, ' + out.filter((e) => e.toggle).length + ' toggles, ' + out.filter((e) => e.seg).length + ' segmented';
if (checkOnly) {
  const existing = fs.existsSync(targetPath) ? fs.readFileSync(targetPath, 'utf8') : null;
  if (existing !== null && existing.replace(/\r\n/g, '\n') === qml) {
    console.log('SettingsIndex.qml is in sync (' + stats + ')');
    process.exit(0);
  }
  console.error('SettingsIndex.qml is out of date (' + stats + '). Run: node tools/settings-index.js');
  process.exit(1);
}
fs.writeFileSync(targetPath, qml);
console.log(stats);
