const assert = require('node:assert/strict')
const simplify = require('./boundaries.cjs')
const nameHint = require('./name-hints.cjs')
const literals = require('./literals.cjs')

// Compare positions, lexemes and captures as well as failure. The proof
// cases use ASCII word boundaries, just as the exporter's translations do.
function equivalent(original, optimized, samples) {
  const before = new RegExp(original, 'gd')
  const after = new RegExp(optimized, 'gd')
  for (const sample of samples) {
    for (let i = 0; i <= sample.length; i++) {
      before.lastIndex = after.lastIndex = i
      assert.deepEqual(after.exec(sample)?.indices, before.exec(sample)?.indices, sample + '@' + i)
    }
  }
}

const samples = ['aX if foo 0x12', '价格 = 1; a!ä', 'atom foo1 bar_9', 'a==b! return >= x', 'case throw']
for (const rule of [/\b(?:if|foo)\b/, /\b(?!bar)[a-z_]\w*/, /\b([0-9]+)\b/, /(\b[a-z]\b)/]) {
  const optimized = simplify(rule.source)
  assert.notEqual(optimized, rule.source)
  equivalent(rule.source, optimized, samples)
}
for (const rule of [/\b(a|!)/, /\b\d*$/, /\b[a-z-]/, /\b(?:a|)/]) {
  assert.equal(simplify(rule.source), rule.source)
}
const ops = /(!|!=|!==|%|%=|\*|\+|>=|>|==|=|:|\b(case|return|throw)\b)\s*/.source
const grouped = simplify(ops)
assert.ok(grouped.includes('\\x21'))
equivalent(ops, grouped, [...samples, '! == != !== >= > % %= * + : throw'])

// Changing a keyword list must not invalidate a structural call-site hint.
for (const list of ['foo|bar', 'baz|newBuiltin|other']) {
  const call = '\\b(?!' + list + ')[a-zA-Z_][a-zA-Z0-9_]*(?=\\s*\\()'
  assert.equal(nameHint(call)?.hint, 'call')
  assert.equal(nameHint(call.replace('[a-zA-Z_]', '[a-zA-Z_:]')), undefined)
  assert.equal(nameHint(call.replace('\\(', '\\[')), undefined)
}
const label = /(?:(?=[a-z]+\s*:)|(?=[a-z]+\s+[a-z]+\s*:))/.source
const plan = nameHint(label)
assert.equal(plan.hint, 'parameter')
equivalent(label, plan.source, ['foo bar: baz', 'a:b:', 'f(x y  : 0)', 'x\n abc :', 'x: y', 'no match'])
assert.equal(nameHint(label.replaceAll(':)', ';)')), undefined)
assert.equal(nameHint(/(?:(?=(\w+)\s*:)|(?=(\w+)\s+(\w+)\s*:))/.source), undefined)
assert.equal(literals(/(?<!abc)[a-z]+(?:=)?/.source, false, false), undefined)
assert.equal(literals(/\bMyChangingKeyword\b/.source, false, true), undefined)
console.log('Optimizer equivalence and fallback checks passed')
