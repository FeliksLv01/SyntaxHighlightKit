// Compile conservative append barriers. A match (including its lookarounds)
// cannot pass more than N separators from a given set. Count even the
// characters inside assertions, so alternatives that used to fail are covered.
const { RegExpParser } = require('@eslint-community/regexpp')
const parser = new RegExpParser()
const separators = '\n\r\t !"#$%&\'()*+,-./:;<=>?@[\\]^_{}|~'
const paired = String.raw`\([^()]*(\([^()]*(\([^()]*\)[^()]*)*\)[^()]*)*\)`
const quotedKey = String.raw`(("(\\.|[^\\"\r\n])*")|('(\\.|[^\\'\r\n])*'))(?=\s*:)`
const supported = new Set('swift javascript typescript python java kotlin go sql bash json'.split(' '))

function limits(node, chars) {
  if (node.alternatives) return Math.max(...node.alternatives.map(a => limits(a, chars)))
  if (node.type === 'Alternative') return node.elements.reduce((sum, x) => sum + limits(x, chars), 0)
  if (node.type === 'Quantifier') {
    const count = limits(node.element, chars)
    return count ? node.max * count : 0
  }
  if (node.type === 'Assertion') return 0
  if (node.type === 'Backreference') return Infinity
  if (!node.testChar) node.testChar = new RegExp(node.raw, 'u')
  return node.testChar.test(chars) ? 1 : 0
}

function resume(id, grammar) {
  if (!supported.has(id)) return
  const flags = new Set()
  const plans = []
  for (const mode of grammar.modes) {
    if (mode.beginAction === 'jsx' || mode.sub || mode.auto) {
      if (!['javascript', 'typescript'].includes(id)) return
      flags.add('embedded')
    }
    for (const action of [mode.beginAction, mode.endAction, mode.before]) {
      if (action && !['notAfterDot', 'firstLine', 'shellComment', 'delimiter', 'jsx'].includes(action)) return
    }
  }
  for (let pattern of grammar.patterns) {
    if (pattern === quotedKey) {
      flags.add('quotedKey')
      continue
    }
    // A bounded nesting of balanced parenthesized lists in JS declarations.
    // The surrounding identifier and whitespace cannot consume parentheses.
    if (pattern.includes(paired)) {
      const rest = pattern.replace(paired, '')
      const ast = parser.parsePattern(rest, 0, rest.length, {unicode: true})
      if (limits(ast, '()') !== 0) return
      flags.add('balanced')
      continue
    }
    // Java's possessive quantifier has the same consumption bound.
    if (id === 'java') pattern = pattern.replaceAll('[À-ʸa-zA-Z_$0-9]*+', '[À-ʸa-zA-Z_$0-9]*')
    pattern = pattern.replaceAll('\\:', ':').replaceAll('\\s*]', '\\s*\\]')
    let ast
    try { ast = parser.parsePattern(pattern, 0, pattern.length, {unicode: true}) }
    catch { return }
    // A single whitespace run may span blank lines, but cannot cross a
    // nonblank line on either side (e.g. 'func' followed by an operator).
    const terms = ast.alternatives.length === 1 ? ast.alternatives[0].elements : []
    const crossing = terms.filter(term => limits(term, '\n') > 0)
    if (crossing.length === 1 && ['(\\s+)', '\\s+'].includes(crossing[0].raw)) {
      flags.add('separated')
      continue
    }
    const possible = [...separators].filter(ch => limits(ast, ch) !== Infinity)
    if (!possible.length) return
    const never = possible.filter(ch => limits(ast, ch) === 0)
    const chars = (never.length >= 8 || never.includes('\n') ? never : possible).join('')
    const count = limits(ast, chars)
    if (!Number.isSafeInteger(count)) return
    plans.push({chars, count})
  }
  // A stricter constraint subsumes a looser one.
  const unique = [...new Map(plans.map(p => [p.chars + ':' + p.count, p])).values()]
  const keep = unique.filter(p => !unique.some(q => p !== q && q.count >= p.count &&
    [...q.chars].every(c => p.chars.includes(c))))
  return [...flags, ...keep.map(p => p.count + ':' + p.chars)]
}
module.exports = resume
