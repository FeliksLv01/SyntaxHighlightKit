const fs = require('node:fs')
const assert = require('node:assert/strict')
const path = require('node:path')
const hljs = require('highlight.js')
// Use independent matcher state for strict and permissive calls.
const strictInstance = hljs.newInstance()
for (const id of hljs.listLanguages()) {
  strictInstance.registerLanguage(id, require('highlight.js/lib/languages/' + id))
}
const cases = []
// Preserve the emitter's nested scopes in opening order. JS and NSRange both use UTF-16.
function reference(code, language, r) {
  if (r.errorRaised) throw r.errorRaised
  const tokens = []
  let offset = 0
  function visit(n) {
    if (typeof n === 'string') { offset += n.length; return }
    const start = offset
    const row = { scope: n.scope, location: start }
    if (n.scope) tokens.push(row)
    n.children.forEach(visit)
    row.length = offset - start
  }
  visit(r._emitter.rootNode)
  if (offset !== code.length) throw Error('source length changed: ' + language)
  return tokens.filter(x => x.length > 0)
}
for (const suite of ['markup', 'detect']) {
  const root = path.join(process.argv[2], suite)
  for (const language of fs.readdirSync(root).sort()) {
    const dir = path.join(root, language)
    if (!fs.statSync(dir).isDirectory()) continue
    for (const file of fs.readdirSync(dir).sort()) {
      if (!file.endsWith('.txt') || file.endsWith('.expect.txt')) continue
      const code = fs.readFileSync(path.join(dir, file), 'utf8')
      const strict = strictInstance.highlight(code, { language, ignoreIllegals: false })
      if (strict.errorRaised) throw strict.errorRaised
      const name = [suite, language, file].join('/')
      const tokens = reference(code, language, hljs.highlight(code, { language, ignoreIllegals: true }))
      if (!strict.illegal) assert.deepEqual(reference(code, language, strict), tokens, name)
      const item = { illegal: !!strict.illegal, name, language, code, tokens }
      if (suite === 'detect') {
        const best = hljs.highlightAuto(code)
        item.automatic = { language: best.language, score: best.relevance, tokens: reference(code, best.language, best) }
      }
      cases.push(item)
    }
  }
}
fs.writeFileSync(path.join(__dirname, 'fixtures.json'), JSON.stringify(cases))
console.log(hljs.versionString, cases.length, 'samples,', cases.reduce((n,x)=>n+x.tokens.length,0), 'tokens')
