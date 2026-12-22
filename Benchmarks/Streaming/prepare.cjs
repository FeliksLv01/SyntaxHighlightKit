const fs = require('node:fs')
const path = require('node:path')
const hljs = require(require.resolve('highlight.js', { paths: [path.resolve(__dirname, '../../Tools')] }))
const source = fs.readFileSync(path.join(__dirname, '../Sources/Benchmark.swift'), 'utf8')
const templates = [...source.matchAll(/^    \("(\w+)", ("(?:\\.|[^"\\])*")\),?$/gm)]
if (templates.length !== 10 || hljs.versionString !== '11.13.0') throw Error('Unexpected benchmark input')
const root = process.argv[2]
const scenarios = []
function add(language, name, text, step) {
  const key = language + '-' + name + '-' + step
  const parts = [...new Intl.Segmenter('en').segment(text)].map(x => x.segment)
  const chunks = []
  const expected = []
  let code = ''
  for (let i = 0; i < parts.length; i += step) {
    const chunk = parts.slice(i, i + step).join('')
    chunks.push(chunk)
    code += chunk
    const result = hljs.highlight(code, {language, ignoreIllegals: true})
    if (result.errorRaised) throw result.errorRaised
    let offset = 0
    const tokens = []
    function visit(node) {
      if (typeof node === 'string') { offset += node.length; return }
      const start = offset, slot = tokens.length
      if (node.scope) tokens.push('')
      node.children.forEach(visit)
      if (node.scope && start < offset) tokens[slot] = node.scope + '@' + start + '+' + (offset - start)
    }
    visit(result._emitter.rootNode)
    if (offset !== code.length) throw Error('Unexpected emitter offsets')
    expected.push(tokens.filter(Boolean).join(','))
  }
  scenarios.push({key, language, chunks})
  fs.writeFileSync(path.join(root, key+'.json'), JSON.stringify(expected))
}
for (const [, lang, literal] of templates) {
  const sample = lines => {
    const rows = Array.from({length: lines / 5}, (_, i) => JSON.parse(literal).replaceAll('IDX', '1_'+i))
    return lang === 'json' ? '[' + rows.join(',\n') + ']' : rows.join('\n')
  }
  add(lang, '40', sample(40), 3)
  if (lang === 'swift') {
    add(lang, '40', sample(40), 1)
    add(lang, '40', sample(40), 7)
    add(lang, '200', sample(200), 3)
  }
}
add('swift', 'plain', Array.from({length: 40}, (_, i) => 'let a' + i + ' = 22 // hi').join('\n'), 3)
add('swift', 'edge', 'func f() {\r\n let x = "👩🏽‍💻e\u0301"\n /* one /* two */ */\n print("你好 \\(x)")\n}\n', 1)
add('javascript', 'edge', 'f();g(); const f = (x, k = (a) => 2) \n => x; const a = <Title>x</Title>;', 1)
add('json', 'edge', '{"k"\n   : [true, false, null], "x": "👋"}', 1)
add('python', 'edge', "class A:\n  n=22\n  x = '''hi\nthere '''\n  # TODO: go\n", 1)
fs.writeFileSync(path.join(root, 'samples.json'), JSON.stringify(scenarios))
console.log(scenarios.length, scenarios.reduce((n, s) => n+s.chunks.length, 0), 'prefixes')
