// A match must contain at least one of the returned strings. Only consider
// mandatory forward paths. Unsupported syntax disables this optimization.
const { RegExpParser } = require('@eslint-community/regexpp')
const parser = new RegExpParser()

function required(node) {
  if (node.type === 'Character' && node.value >= 33 && node.value < 127) {
    return [String.fromCharCode(node.value)]
  }
  if (node.type === 'Quantifier') return node.min > 0 ? required(node.element) : null
  if (node.type === 'Alternative') {
    let run = '', best = null, weight = 0
    function consider(list) {
      if (!list || !list.length || list.length > 8) return
      const score = Math.min(...list.map(x => x.length)) / Math.sqrt(list.length)
      if (score > weight) { weight = score; best = list }
    }
    for (const item of node.elements) {
      const next = required(item)
      if (item.type === 'Character' && next) {
        run += next[0]
        consider([run])
      } else {
        run = ''
        consider(next)
      }
    }
    return best
  }
  if (node.type === 'Assertion' && (node.kind !== 'lookahead' || node.negate)) return null
  if (node.alternatives) {
    const list = new Set()
    for (const branch of node.alternatives) {
      const options = required(branch)
      if (!options) return null
      for (const s of options) list.add(s)
      if (list.size > 8) return null
    }
    return [...list]
  }
  return null
}

module.exports = function literals(source, unicode, insensitive) {
  if (source.length < 12) return
  let ast
  try { ast = parser.parsePattern(source, 0, source.length, {unicode}) }
  catch { return }
  const list = required(ast)
  if (list && list.every(s => /^[^A-Za-z0-9]+$/.test(s)) && source.length >= 40) return list
  if (insensitive) return
  if (list && list.every(s => s.length >= 2 || /[.@#\x60\\]/.test(s))) return list
}
