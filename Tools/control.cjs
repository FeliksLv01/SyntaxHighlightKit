// Prepare a separate benchmark-only checkout. Never edit SwiftPM's managed checkout.
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const assert = require('node:assert/strict')
const reference = require('highlight.js')
const root = path.resolve(__dirname, '../Benchmarks')
const checkout = path.join(root, 'HighlighterSwift')
const source = path.resolve(process.argv[2])
assert(!fs.existsSync(checkout), 'Remove the previous Benchmarks/HighlighterSwift copy before running again')
const cdn = path.resolve(__dirname, 'node_modules/@highlightjs/cdn-assets')
let script = fs.readFileSync(path.join(cdn, 'highlight.min.js'), 'utf8')
const ctx = {}
vm.runInNewContext(script, ctx)
for (const id of reference.listLanguages()) {
  if (!ctx.hljs.getLanguage(id)) {
    script += ';\n' + fs.readFileSync(path.join(cdn, 'languages', id + '.min.js'), 'utf8')
  }
}
const check = {}
vm.runInNewContext(script, check)
assert.equal(check.hljs.versionString, reference.versionString)
assert.deepEqual(Array.from(check.hljs.listLanguages()).sort(), reference.listLanguages().sort())
for (const file of ['Package.swift', 'Sources', 'Tests', 'LICENCE.md']) {
  fs.cpSync(path.join(source, file), path.join(checkout, file), {recursive: true})
}
const js = path.join(checkout, 'Sources/Assets/highlight.min.js')
fs.chmodSync(js, 0o644)
fs.writeFileSync(js, script)
const spec = fs.readFileSync(path.join(root, 'project.yml'), 'utf8')
fs.writeFileSync(path.join(root, 'control.yml'), spec.replace(/    url: .*\n    exactVersion: 3\.1\.0/, '    path: HighlighterSwift'))
console.log(check.hljs.versionString, check.hljs.listLanguages().length, 'languages')
