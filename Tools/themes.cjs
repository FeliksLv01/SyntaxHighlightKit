const fs = require('node:fs')
const path = require('node:path')
const assert = require('node:assert/strict')

// Use the same primary scopes as HighlighterSwift's fast renderer. Resolve
// duplicate declarations deterministically in stylesheet order.
const root = path.resolve(__dirname, '..')
const source = path.resolve(process.argv[2], 'Sources/Assets/styles')
const files = fs.readdirSync(source).filter(x => x.endsWith('.css')).sort()
assert.equal(files.length, 249, 'Expected HighlighterSwift 3.1.0 styles')
const modulePath = path.resolve(__dirname, '../Sources/SyntaxHighlightKit')
const names = new Map()
const tables = []
const notes = ['# Highlight palette credits', '',
  'The palette data was converted from the CSS distributed with [HighlighterSwift 3.1.0](https://github.com/smittytone/HighlighterSwift/tree/3.1.0/Sources/Assets/styles). The original notices are retained below. The conversion keeps primary scopes, solid colors and font traits, omitting web layout and images. Palettes marked CC BY-SA 4.0 are provided under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), including the adaptations.', '',
  fs.readFileSync(path.join(source, '../../../LICENCE.md'), 'utf8').trim(), '']

function color(value) {
  if (value == null) return 'nil'
  assert.match(value, /^#(?:[\da-f]{3,4}|[\da-f]{6}|[\da-f]{8})$/i)
  let hex = value.slice(1)
  if (hex.length <= 4) hex = [...hex].map(x => x + x).join('')
  return '0x' + (hex.length === 6 ? hex + 'ff' : hex).toLowerCase()
}

for (const file of files) {
  const name = path.basename(file, '.css')
  const id = name.replace(/[-_](.)/g, (_, c) => c.toUpperCase()).replace(/^(?=\d)/, 'theme')
  assert.match(id, /^[a-z][A-Za-z0-9]*$/)
  assert(!names.has(id))
  names.set(id, name)
  const raw = fs.readFileSync(path.join(source, file), 'utf8')
  const comments = [...raw.matchAll(/\/\*([\s\S]*?)\*\//g)].map(m => m[1].trim()).join('\n')
  if (comments) notes.push('## ' + name, '', '~~~text', comments, '~~~', '')
  const css = raw.replace(/\/\*[\s\S]*?\*\//g, '')
  const rules = new Map()
  for (const [, selectors, body] of css.matchAll(/([^{}]+)\{([^}]*)\}/g)) {
    for (const selector of selectors.trim().split(',')) {
      const m = /^\.hljs(?:-([\w-]+))?$/.exec(selector)
      if (!m) continue
      const key = m[1] || ''
      const style = rules.get(key) || {}
      for (const declaration of body.split(';')) {
        const [prop, value] = declaration.split(':')
        if (value != null) style[prop] = value.trim()
      }
      rules.set(key, style)
    }
  }
  const base = rules.get('')
  assert(base && (base.background || base['background-color']), name)
  const groups = new Map()
  for (const [scope, style] of rules) {
    const attrs = []
    if (style.color) attrs.push('foreground: ' + color(style.color))
    if (style['background-color']) attrs.push('background: ' + color(style['background-color']))
    if (style.opacity) {
      assert(style.color && Number(style.opacity) === 0.7, name)
      attrs.push('opacity: 0.7')
    }
    const weight = style['font-weight']
    const italic = style['font-style']
    if (weight || italic) {
      assert(!weight || /^(bold|bolder|400|normal)$/.test(weight))
      assert(!italic || italic === 'italic')
      attrs.push('font: .' + (italic ? 'italic' : weight.startsWith('bold') ? 'bold' : 'regular'))
    }
    if (!attrs.length) continue
    const k = attrs.join(', ')
    if (!groups.has(k)) groups.set(k, [])
    groups.get(k).push(scope || 'root')
  }
  tables.push('    static let ' + id + ' = PaletteStyles(' + color(base.background || base['background-color']) + ', [')
  for (const [attrs, scopes] of groups) {
    tables.push('        .init("' + scopes.join(' ') + '", ' + attrs + '),')
  }
  tables.push('    ])')
}

const code = ['public enum HighlightPalette: String, CaseIterable, Sendable {']
for (const [id, name] of names) code.push('    case ' + id + ' = "' + name + '"')
code.push('}', '', '#if canImport(UIKit) || canImport(AppKit)', 'extension HighlightPalette {',
  '    var styles: PaletteStyles {', '        switch self {')
for (const id of names.keys()) code.push('        case .' + id + ': return BuiltinStyles.' + id)
code.push('        }', '    }', '}', '', 'private enum BuiltinStyles {', ...tables, '}', '#endif', '')
fs.writeFileSync(path.join(modulePath, 'Palettes.swift'), code.join('\n'))
fs.writeFileSync(path.join(root, 'THEME_NOTICES.md'), notes.join('\n'))
console.log(names.size, 'palettes')
