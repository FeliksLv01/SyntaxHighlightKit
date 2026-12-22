// Run only in the isolated candidate workspace. The JS reference produces
// scope and token expectations independently of the generated Swift package.
const fs = require('node:fs')
const path = require('node:path')
const zlib = require('node:zlib')
const { execFileSync } = require('node:child_process')
const baseline = path.resolve('../Tests/SyntaxHighlightKitTests/Baselines.json')
const versions = require(baseline)
const [version, sha256, probe] = process.argv.slice(2)
if (versions[version] && (!probe || versions[version].sha256 !== sha256 || versions[version].cases !== undefined)) {
  throw Error('Cannot replace a reviewed baseline')
}
if (!probe) {
  // Authorize only the explicitly selected, checksum-verified release for export.
  versions[version] = {sha256}
} else {
  const hljs = require('highlight.js')
  if (version !== hljs.versionString) throw Error('Unexpected reference version')
  const samples = require('./fixtures.json')
  const swift = hljs.highlight('foo(1)', {language: 'swift'})
  if (swift.errorRaised) throw swift.errorRaised
  const languages = hljs.listLanguages().map(id => {
    const file = path.resolve('../Sources/SyntaxHighlightKit/Grammars', id + '.nh')
    const {patterns, insensitive} = JSON.parse(zlib.inflateRawSync(fs.readFileSync(file)))
    return {patterns, insensitive}
  })
  const [fastPatterns, fastLanguages] = execFileSync(probe, [], {
    input: JSON.stringify(languages), encoding: 'utf8'
  }).trim().split(' ').map(Number)
  versions[version] = {
    sha256,
    swiftInvocationScope: swift._emitter.rootNode.children[0]?.scope === 'title.function.invoke',
    languages: languages.length,
    patterns: languages.reduce((n, lang) => n + lang.patterns.length, 0),
    fastPatterns, fastLanguages,
    cases: samples.length,
    illegal: samples.filter(x => x.illegal).length,
    tokens: samples.reduce((n, x) => n + x.tokens.length, 0)
  }
}
fs.writeFileSync(baseline, JSON.stringify(versions, null, 2) + '\n')
