const { RegExpParser } = require('@eslint-community/regexpp')
const parser = new RegExpParser()

// ScannerSession.possibleName skips separators. Only issue a hint when every
// identifier path consumes a character and excludes those separators.
const breaks = '\t\n\v\f\r (),:;[]{}'
function namePart(node) {
  switch (node.type) {
    case 'CharacterSet': return !node.negate && ['digit', 'word'].includes(node.kind)
    case 'Character': return !breaks.includes(String.fromCodePoint(node.value))
    case 'CharacterClass':
      return !node.negate && node.elements.every(e => ['Character', 'CharacterClassRange'].includes(e.type)) &&
        !new RegExp(node.raw, 'u').test(breaks)
    case 'Quantifier': return namePart(node.element)
    case 'Group': return node.alternatives.every(a => isName(a.elements))
    default: return false
  }
}
function isName(terms) {
  return terms.some(t => t.type !== 'Quantifier' || t.min > 0) && terms.every(namePart)
}

// The optimizer is optional. A grammar change can remove a hint without
// preventing the original pattern from being used.
function analyze(source, unicode) {
  if (!source.endsWith('\\()') && !source.endsWith(':))')) return
  const ast = parser.parsePattern(source, 0, source.length, {unicode})
  if (ast.alternatives.length !== 1) return
  const terms = ast.alternatives[0].elements
  const [first, exclusion] = terms
  if (terms.length === 1 && first.type === 'Group' && first.alternatives.length === 2) {
    const [one] = first.alternatives.map(branch => branch.elements[0])
    if (one?.kind !== 'lookahead' || one.negate || one.alternatives.length !== 1) return
    const name = one.alternatives[0].elements.slice(0, -2)
    const id = name.map(t => t.raw).join('')
    if (source !== '(?:(?=' + id + '\\s*:)|(?=' + id + '\\s+' + id + '\\s*:))' || !isName(name)) return
    return {hint:'parameter', source:'(?=' + id + '(?:\\s+' + id + ')?\\s*:)'}
  }
  if (terms.length < 4 || !['\\b', '(?:\\b|#)'].includes(first.raw) ||
      exclusion.kind !== 'lookahead' || !exclusion.negate) return
  const tail = terms.at(-1).raw
  if (!['(?=\\s*\\()', '(?=[^\\S\\r\\n]*\\()'].includes(tail)) return
  const name = terms.slice(2,-1)
  if (!isName(name)) return
  // No captures or backreferences are permitted in the duplicated lookahead.
  // Only duplicate the prefix test for very large exclusion lists.
  if (exclusion.raw.length > 1000) {
    const candidate = name.map(t => t.raw).join('') + tail
    source = first.raw + '(?=' + candidate + ')' + exclusion.raw + candidate
  }
  return {hint:'call', source}
}

module.exports = function nameHint(source, unicode) {
  try { return analyze(source, unicode) }
  catch (error) {
    if (error instanceof SyntaxError) return
    throw error
  }
}
