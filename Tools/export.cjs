const resume = require('./resume.cjs')
const nameHint = require('./name-hints.cjs')
const simplify = require('./boundaries.cjs')
const literals = require('./literals.cjs')
// Offline only. The app reads a data graph and never evaluates JavaScript.
const fs = require('node:fs')
const path = require('node:path')
const zlib = require('node:zlib')
const hljs = require('highlight.js')
const out = path.join(__dirname, '../Sources/SyntaxHighlightKit/Grammars')
const languages = hljs.listLanguages()
const baselines = require('../Tests/SyntaxHighlightKitTests/Baselines.json')
if (!baselines[hljs.versionString]) throw Error('Review the upstream release and add a test baseline before exporting')
if (hljs.versionString !== require('./package.json').dependencies['highlight.js']) throw Error('Unexpected highlight.js version')
fs.mkdirSync(out, { recursive: true })

// Translate the character classes used by this release from ECMAScript to ICU.
// Keep group numbers stable: the matcher uses them to dispatch alternatives.
function icu(source) {
  if (source === '\\B|\\b') return '(?=)'
  const word = 'a-zA-Z0-9_', w = '[' + word + ']'
  const boundary = '(?:(?<!'+w+')(?='+w+')|(?<='+w+')(?!'+w+'))'
  let result = '', inClass = false
  for (let i = 0; i < source.length; i++) {
    const ch = source[i]
    if (ch === '\\') {
      const next = source[++i]
      if (/[pPu]/.test(next) && source[i+1] === '{') {
        const end = source.indexOf('}', i+1)
        if (end < 0) throw Error(source)
        result += source.slice(i-1, end+1)
        i = end
      } else if ('wWdD'.includes(next)) {
        const letters = next.toLowerCase() === 'w' ? word : '0-9'
        result += next === next.toUpperCase() ? '[^'+letters+']' : inClass ? letters : '['+letters+']'
      } else if (!inClass && next === 'B' && source[i-2] === '(' && source.startsWith('|\\b)', i+1)) {
        result += '(?=)'
        i += 3
      } else if (!inClass && next === 'b') result += boundary
      else if (!inClass && next === 'B') result += '(?!' + boundary + ')'
      else result += '\\'+next
    } else if (inClass) {
      if (ch === ']') inClass = false
      if (ch === '[' || (ch === '&' && source[i+1] === '&') || (ch === ':' && source[i-1] === '[')) result += '\\'
      result += ch
    } else if (source.startsWith('[^]', i)) {
      result += '[\\s\\S]'
      i += 2
    } else if (ch === '{') {
      const q = source.slice(i).match(/^\{\d+(?:,\d*)?\}/)
      if (q) { result += q[0]; i += q[0].length-1 }
      else result += '\\{'
    } else if (ch === '}') result += '\\}'
    else {
      if (ch === '[') inClass = true
      result += ch
    }
  }
  return result
}

function callback(fn, linkIndex) {
  if (!fn) return
  const code = String(fn)
  if (code.includes('skipIfHasPrecedingDot')) return 'notAfterDot'
  if (code.includes('_beginMatch')) return code.includes('m[2]') ? 'phpDelimiter' : 'delimiter'
  if (code.includes('_beginLen')) return 'fence'
  if (code.includes('m.index !== 0')) return 'firstLine'
  if (code.includes('COMMENT_BOUNDARY_CALLBACK')) return 'shellComment'
  if (code.includes('LETTER_BOUNDARY_CALLBACK')) return 'gcode'
  if (code.includes('VALUE_BOUNDARY_CALLBACK')) return 'ini'
  if (code.includes('SYSTEM_SYMBOLS_SET')) return 'symbol'
  if (code.includes('NODE_START_BEFORE_RE')) return 'yamlNode'
  if (code.includes('KEY_RUN_CHAR_CLASS')) return 'yamlKey'
  if (code.includes('hasClosingTag')) return 'jsx'
  if (code.includes('scanLinks')) {
    const kind = ['reference', 'absolute', 'relative', 'any'][linkIndex()]
    if (kind) return kind
  }
  throw Error('Unmapped callback: ' + code)
}

// Swift combines many Unicode blocks with alternation. One character class
// per union avoids backtracking over those blocks for each identifier scalar.
function compactSwift(pattern) {
  const alternatives = /\(\?:(\[(?!\^)(?:\\.|[^\]\\])+\](?:\|\[(?!\^)(?:\\.|[^\]\\])+\])+)\)/g
  for (let i = 0; i < 2; i++) {
    pattern = pattern.replace(alternatives, (_, sets) => sets.replaceAll(']|[', ''))
  }
  return pattern
}

function swiftPatterns(source) {
  let pattern = compactSwift(source)
  // With a known word character ahead only the left side of the
  // ECMAScript word boundary needs testing.
  if (pattern === String.raw`(?=\b[A-Z])`) return '(?=[A-Z])(?<![a-zA-Z0-9_])'
  if (pattern.startsWith('(?:\\bas\\?') && pattern.endsWith('\\bself\\b)')) {
    const choices = pattern.slice(3,-1).split('|')
    if (choices.every(p => /^\\b[a-zA-Z]/.test(p))) {
      pattern = '(?<![a-zA-Z0-9_])(?:' + choices.map(p=>p.slice(2)).join('|') + ')'
    }
  }
  // ICU translation expands the last remaining digit escapes into classes.
  return compactSwift(icu(simplify(pattern, true)))
}

function pack(id) {
  const lang = hljs.getLanguage(id)
  const modes = [], patterns = [], keywordSets = [], requirements = {}
  const indices = new Map(), regexIDs = new Map(), keywordIDs = new Map()
  let linkIndex = 0, call, parameter
  const capture = name => lang.classNameAliases[name] || name
  function pattern(regex) {
    if (!regex) return
    // Odin's character literal consumes a single UTF-16 code unit in JS (no /u).
    // ICU consumes an entire scalar, including supplementary characters.
    const single = String.raw`[^\n\r'\\]`
    const source = id === 'odin' ? regex.source.replaceAll(single, String.raw`(?=[\u0000-\uFFFF])` + single) : regex.source
    const plan = lang.case_insensitive ? null : nameHint(source, !!lang.unicodeRegex)
    const input = plan?.source ?? source
    let value = id === 'swift' ? swiftPatterns(input) : icu(lang.case_insensitive ? input : simplify(input, !!lang.unicodeRegex))
    // Java declarations can backtrack over every prefix of the identifier.
    // These two rules always follow identifiers with punctuation or whitespace,
    // so consuming the identifier tail possessively preserves the captures.
    if (id === 'java' && value.startsWith('([À-ʸa-zA-Z_$][À-ʸa-zA-Z_$0-9]*)((?:') && value.length > 9000) {
      value = value.replaceAll('[À-ʸa-zA-Z_$0-9]*', '[À-ʸa-zA-Z_$0-9]*+')
    }
    if (!regexIDs.has(value)) {
      const index = patterns.push(value)-1
      regexIDs.set(value, index)
      const required = literals(source, !!lang.unicodeRegex, !!lang.case_insensitive)
      if (required) requirements[index] = required
    }
    if (plan?.hint === 'call') call = regexIDs.get(value)
    if (plan?.hint === 'parameter') parameter = regexIDs.get(value)
    return regexIDs.get(value)
  }
  function scopes(scope) {
    if (scope?._wrap) return [{group:0, scope:capture(scope._wrap)}]
    if (scope?._multi) return Object.keys(scope._emit).filter(k => scope._emit[k])
      .map(k => ({group:Number(k),scope:capture(scope[k])}))
  }
  function keywords(m) {
    if (!m.keywords) return
    const words = {}, scores = {}
    for (const [key,[scope,score]] of Object.entries(m.keywords)) {
      words[key] = capture(scope)
      if (Number.isFinite(score) && score !== 1) scores[key] = score
    }
    const value = {words, scores, pattern:pattern(m.keywordPatternRe)}
    const key = JSON.stringify(value)
    if (!keywordIDs.has(key)) keywordIDs.set(key, keywordSets.push(value)-1)
    return keywordIDs.get(key)
  }
  function visit(m) {
    if (!m) return
    if (indices.has(m)) return indices.get(m)
    const index = modes.length
    indices.set(m,index)
    const row = {}
    modes.push(row)
    const advance = () => linkIndex++
    row.before = callback(m.__beforeBegin, advance)
    row.beginAction = callback(m['on:begin'], advance)
    row.endAction = callback(m['on:end'], advance)
    if (m.scope) row.scope = capture(m.scope)
    row.keywords = keywords(m)
    row.end = pattern(m.endRe)
    row.beginScopes = scopes(m.beginScope)
    row.endScopes = scopes(m.endScope)
    row.relevance = m.relevance
    for (const key of ['skip','excludeBegin','excludeEnd','returnBegin','returnEnd','endsParent','endsWithParent'])
      if (m[key]) row[key] = true
    if (typeof m.subLanguage === 'string') row.sub = m.subLanguage
    else if (m.subLanguage) row.auto = m.subLanguage
    // Search individual alternatives in declaration order. ICU backtracking with
    // hundreds of captures in one expression is substantially more expensive.
    row.rules = m.matcher.rules.map(([regex, info], i) => ({
      pattern: pattern(typeof regex === 'string' ? {source:regex} : regex),
      mode: visit(info.rule),
      kind: info.type,
      retry: info.type === 'begin' && i + 1 < m.matcher.count &&
        (info.rule.__beforeBegin || info.rule['on:begin']) ? i + 1 : undefined
    }))
    row.starts = visit(m.starts)
    return index
  }
  visit(lang)
  // A common prose detector contributes only to language relevance. Its
  // words cannot overlap uppercase TODO tags, @ annotations or block markers.
  // Still run it for embedded language scoring and custom comment grammars.
  for (const mode of modes) {
    if (lang.case_insensitive || mode.scope !== 'comment' || mode.keywords || mode.sub || mode.auto ||
        !['$', '\\*\\/'].includes(patterns[mode.end])) continue
    const prose = mode.rules.find(rule => patterns[rule.pattern].startsWith('[ ]+((?:I|a|is|so|us|to|at|if|in|it|on|'))
    if (!prose || modes[prose.mode]?.scope) continue
    const safe = mode.rules.every(rule => {
      const pattern = patterns[rule.pattern]
      return rule === prose || (rule.kind === 'end' && rule.pattern === mode.end) ||
        pattern === '[ ]*(?=(TODO|FIXME|NOTE|BUG|OPTIMIZE|HACK|XXX):)' ||
        pattern.startsWith('@') || pattern.startsWith('(?=@') || pattern === '/\\*'
    })
    if (safe) prose.relevanceOnly = true
  }
  const grammar = { call, parameter, requirements, insensitive:!!lang.case_insensitive, patterns, keywordSets, modes, superset:lang.supersetOf }
  if (id === 'mathematica') {
    const source = fs.readFileSync(require.resolve('highlight.js').replace(/index\.js$/, 'languages/mathematica.js'), 'utf8')
    grammar.symbols = JSON.parse(source.match(/const SYSTEM_SYMBOLS = (\[[\s\S]*?\]);/)[1])
  }
  grammar.resume = resume(id, grammar)
  return grammar
}
const aliases = {}
for (const id of languages) {
  const result = hljs.highlight('', {language:id})
  if (result.errorRaised) throw result.errorRaised
  for (const alias of hljs.getLanguage(id).aliases || []) {
    aliases[alias.toLowerCase()] = languages.find(k => hljs.getLanguage(k) === hljs.getLanguage(alias))
  }
}
function write(name, value) {
  const data = zlib.deflateRawSync(Buffer.from(JSON.stringify(value)), {level:9})
  fs.writeFileSync(path.join(out, name+'.nh'), data)
  return data.length
}
const registry = {version:hljs.versionString, languages, aliases,
  detectable:languages.filter(id => !hljs.getLanguage(id).disableAutodetect)}
let size = write('registry',registry)
for (const id of languages) size += write(id,pack(id))
console.log(languages.length,'languages,',size,'bytes')
