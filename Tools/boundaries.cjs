// Reduce an ASCII word boundary to a one-sided test when the neighboring
// expression must consume a word character. No guessed character properties.
const { RegExpParser, visitRegExpAST } = require('@eslint-community/regexpp')
const parser = new RegExpParser()
const word = c => (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c === 95

function requiredWord(node, dir) {
  switch (node?.type) {
    case 'Character': return word(node.value)
    case 'CharacterSet': return !node.negate && (node.kind === 'word' || node.kind === 'digit')
    case 'CharacterClassRange':
      if (node.max.value > 127) return false
      for (let i = node.min.value; i <= node.max.value; i++) if (!word(i)) return false
      return true
    case 'CharacterClass': return !node.negate && node.elements.every(e => requiredWord(e, dir))
    case 'Quantifier': return node.min > 0 && requiredWord(node.element, dir)
    case 'Group':
    case 'CapturingGroup': return node.alternatives.every(branch => {
      const terms = branch.elements
      return requiredWord(terms[dir > 0 ? 0 : terms.length - 1], dir)
    })
    default: return false
  }
}

// A flat choice of operator literals followed by optional whitespace
// always accepts the first matching branch. Preserve that ordering when
// collapsing single-character branches into a single character class.
function operators(ast) {
  if (ast.alternatives.length !== 1) return null
  const [group, tail, more] = ast.alternatives[0].elements
  if (more || group?.type !== 'CapturingGroup' || tail?.raw !== '\\s*' || group.alternatives.length < 12) return null
  const list = group.alternatives.slice(0,-1)
  const last = group.alternatives.at(-1).raw
  if (last !== '\\b(case|return|throw)\\b') return null
  const literals = []
  for (const choice of list) {
    if (choice.elements.length === 0 || !choice.elements.every(e => e.type === 'Character' &&
        e.value >= 33 && e.value < 127 && !word(e.value))) return null
    const text = String.fromCharCode(...choice.elements.map(e => e.value))
    if (!literals.some(x => text.startsWith(x.text))) literals.push({text, raw:choice.raw})
  }
  const single = literals.filter(x => x.text.length === 1)
  const compound = literals.filter(x => x.text.length > 1)
  if (!single.length) return null
  const special = single.map(x => '\\x' + x.text.charCodeAt(0).toString(16)).join('')
  return '(' + [...compound.map(x=>x.raw), '['+special+']', last].join('|') + ')\\s*'
}

module.exports = function simplify(source, unicode) {
  if (!source.includes('\\b')) return source
  let ast
  try { ast = parser.parsePattern(source, 0, source.length, {unicode}) }
  catch { return source }
  const combined = operators(ast)
  if (combined && combined !== source) return simplify(combined, unicode)
  const edits = []
  visitRegExpAST(ast, {
    onAssertionEnter(node) {
      if (node.kind !== 'word' || node.negate) return
      const terms = node.parent.elements
      const i = terms.indexOf(node)
      let j = i+1
      while (terms[j]?.type === 'Assertion') j++
      if (requiredWord(terms[j], 1)) edits.push([node.start, '(?<![a-zA-Z0-9_])'])
      else if (requiredWord(terms[i-1], -1)) edits.push([node.start, '(?![a-zA-Z0-9_])'])
    }
  })
  for (const [i, value] of edits.reverse()) source = source.slice(0,i) + value + source.slice(i+2)
  return source
}
