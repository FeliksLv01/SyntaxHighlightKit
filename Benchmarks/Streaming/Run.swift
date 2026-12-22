import Darwin
import class Highlighter.Highlighter
import SyntaxHighlightKit
import TreeSitterHighlighting
import UIKit

struct Scenario: Decodable {
    let key, language: String
    let chunks: [String]
}

func load<T: Decodable>(_ name: String) -> T {
    let url = Bundle.main.url(forResource: name, withExtension: "json")!
    return try! JSONDecoder().decode(T.self, from: Data(contentsOf: url))
}

func record(_ value: [String: Any]) {
    let json = try! JSONSerialization.data(withJSONObject: value, options: .sortedKeys)
    print("STREAM " + String(decoding: json, as: UTF8.self))
    fflush(stdout)
}

func signature(_ tokens: [HighlightToken]) -> String {
    tokens.map { "\($0.scope)@\($0.range.location)+\($0.range.length)" }.joined(separator: ",")
}

func check(_ item: Scenario) throws {
    let expected: [String] = load(item.key)
    precondition(expected.count == item.chunks.count)
    let lang = item.language
    let native = try NativeHighlighter()
    let stream = HighlightStream(engine: native, language: lang)
    let styled = HighlightStream(engine: native, language: lang)
    let tree = SyntaxHighlighter(maximumCachedCodeBlocks: 1)
    let fresh = SyntaxHighlighter(maximumCachedCodeBlocks: 1)
    var code = ""
    var mismatches = [String: Int]()
    var first = [String: Int]()
    var treeColorOffset = -1
    for (i, chunk) in item.chunks.enumerated() {
        code += chunk
        func compare(_ name: String, _ ok: Bool) {
            guard !ok else { return }
            mismatches[name, default: 0] += 1
            if first[name] == nil { first[name] = i + 1 }
        }
        try autoreleasepool {
            let tokens = try stream.append(chunk)
            let complete = try native.tokens(for: code, language: lang)
            compare("tokens", tokens == complete)
            compare("js", signature(tokens) == expected[i])
            compare("fullJS", signature(complete) == expected[i])
            let text = try styled.appendAttributedString(chunk)
            let full = try native.attributedString(for: code, language: lang)
            compare("style", text.isEqual(to: full))
            compare("nativeSource", text.string.utf8.elementsEqual(code.utf8))
            let incremental = tree.highlight(code: code, language: lang, nodeID: item.key, theme: .highlightJS)
            let reference = fresh.highlight(code: code, language: lang, theme: .highlightJS)
            if let a = incremental, let b = reference {
                compare("treeStyle", a.isEqual(to: b))
                if treeColorOffset == -1 && !a.isEqual(to: b) && a.length == b.length {
                    let light = UITraitCollection(userInterfaceStyle: .light)
                    for offset in 0 ..< a.length {
                        let left = (a.attribute(.foregroundColor, at: offset, effectiveRange: nil) as? UIColor)?.resolvedColor(with: light)
                        let right = (b.attribute(.foregroundColor, at: offset, effectiveRange: nil) as? UIColor)?.resolvedColor(with: light)
                        if left != right { treeColorOffset = offset; break }
                    }
                }
                compare("treeFullSource", b.string.utf8.elementsEqual(code.utf8))
                compare("treeSource", a.string.utf8.elementsEqual(code.utf8))
            } else {
                compare("treeMissing", false)
            }
        }
    }
    let last = try stream.finish()
    record(["key": item.key, "n": expected.count, "diff": mismatches,
            "first": first, "treeColorOffset": treeColorOffset, "finishJS": signature(last) == expected.last])
}

func makeJS(legacy: Bool) -> Highlighter {
    let js = Highlighter()!
    let bundle = Bundle.main.paths(forResourcesOfType: "bundle", inDirectory: nil)
        .compactMap { Bundle(path: $0) }.first { $0.url(forResource: "highlight.min", withExtension: "js") != nil }!
    let file = try! FileHandle(forReadingFrom: bundle.url(forResource: "highlight.min", withExtension: "js")!)
    let header = String(decoding: file.readData(ofLength: 100), as: UTF8.self)
    file.closeFile()
    precondition(header.contains(legacy ? "v11.11.1 " : "v11.13.0 "))
    js.ignoreIllegals = true
    precondition(js.setTheme("default-light", withFont: "Courier", ofSize: 15))
    return js
}

func compareJS(_ samples: [Scenario], legacy: Bool) throws {
    let native = try NativeHighlighter()
    let js = makeJS(legacy: legacy)
    for item in samples {
        var code = ""
        var changed = 0, color = 0, missing = 0
        var finalEqual = false
        for chunk in item.chunks {
            code += chunk
            try autoreleasepool {
                finalEqual = false
                guard let result = js.highlight(code, as: item.language) else { missing += 1; return }
                guard result.string.utf8.elementsEqual(code.utf8) else { changed += 1; return }
                let expected = try native.attributedString(for: code, language: item.language)
                let mismatch = (0 ..< result.length).contains { index in
                    let left = result.attribute(.foregroundColor, at: index, effectiveRange: nil) as? UIColor
                    let right = expected.attribute(.foregroundColor, at: index, effectiveRange: nil) as? UIColor
                    return left != right
                }
                if mismatch { color += 1 }
                finalEqual = !mismatch
            }
        }
        record(["key": item.key, "n": item.chunks.count, "changed": changed, "missing": missing,
                "color": color, "finalEqual": finalEqual, "legacy": legacy])
    }
}

func runStreaming(_ mode: String) throws {
    let samples: [Scenario] = load("samples")
    if mode == "check" {
        for item in samples { try autoreleasepool { try check(item) } }
        return
    }
    let legacy = mode.hasPrefix("legacy-")
    let usesJS = legacy || mode.hasPrefix("js-")
    if usesJS && mode.hasSuffix("-check") {
        try compareJS(samples, legacy: legacy)
        return
    }
    let once = mode.hasSuffix("-once")
    let usesTree = mode == "tree" || mode == "tree-full" || mode == "tree-once"
    precondition(usesJS || usesTree || once || mode == "append" || mode == "full")
    let base = Footprint()
    let js = usesJS ? makeJS(legacy: legacy) : nil
    let engine = usesTree || usesJS ? nil : try NativeHighlighter()
    let tree = usesTree ? SyntaxHighlighter(maximumCachedCodeBlocks: 1) : nil
    let font = UIFont(name: "Courier", size: 15)!
    if once {
        // 1, 3 and 7-character Swift streams all end in the same 40-line block.
        let blocks = samples.filter { $0.key.hasSuffix("-3") }.map {
            (key: $0.key, language: $0.language, code: $0.chunks.joined())
        }
        precondition(blocks.count == 12 && Set(blocks.map { $0.code }).count == blocks.count)
        var times = Array(repeating: [Int](), count: blocks.count)
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        // Cycle through distinct inputs to evict the previous result from the one-entry cache.
        for iteration in 0 ... 30 {
            for (i, block) in blocks.enumerated() {
                try autoreleasepool {
                    let start = DispatchTime.now().uptimeNanoseconds
                    let text: NSAttributedString
                    if let js {
                        text = js.highlight(block.code, as: block.language)!
                    } else if let tree {
                        text = tree.highlight(code: block.code, language: block.language, theme: .highlightJS)!
                    } else {
                        text = try engine!.attributedString(for: block.code, language: block.language, font: font)
                    }
                    let elapsed = DispatchTime.now().uptimeNanoseconds - start
                    precondition(text.string.utf8.elementsEqual(block.code.utf8))
                    if iteration > 0 { times[i].append(Int((elapsed + 500) / 1000)) }
                }
            }
        }
        let mem = Footprint()
        let endThermal = ProcessInfo.processInfo.thermalState.rawValue
        for (i, block) in blocks.enumerated() {
            record(["mode": mode, "key": block.key, "us": times[i], "bytes": block.code.utf8.count,
                    "base": base.current, "peak": mem.peak, "thermalStart": thermal, "thermal": endThermal])
        }
        return
    }
    // Prime the same code paths before the timed series on every fresh launch.
    let first = samples[0]
    let prime = mode == "append" ? HighlightStream(engine: engine!, language: first.language) : nil
    var warm = ""
    for chunk in first.chunks {
        try autoreleasepool {
            warm += chunk
            if let js {
                _ = js.highlight(warm, as: first.language)
            } else if let tree {
                _ = tree.highlight(code: warm, language: first.language, nodeID: mode == "tree" ? "warm" : nil, theme: .highlightJS)
            } else if let prime {
                _ = try prime.appendAttributedString(chunk, font: font)
            } else {
                _ = try engine!.attributedString(for: warm, language: first.language, font: font)
            }
        }
    }
    if mode == "tree" { tree?.releaseIncrementalState(for: "warm") }
    _ = try prime?.finish()
    for item in samples where !item.key.contains("-edge-") {
        let lang = item.language
        let warmup = "let x = 42"
        if let js {
            _ = js.highlight(warmup, as: lang)
        } else if let tree {
            _ = tree.highlight(code: warmup, language: lang, theme: .highlightJS)
        } else {
            _ = try engine!.attributedString(for: warmup, language: lang, font: font)
        }
        let stream = mode == "append" ? HighlightStream(engine: engine!, language: lang) : nil
        var code = ""
        var times = [UInt64]()
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        for chunk in item.chunks {
            try autoreleasepool {
                code += chunk
                let start = DispatchTime.now().uptimeNanoseconds
                let text: NSAttributedString
                if let js {
                    text = js.highlight(code, as: lang)!
                } else if let tree {
                    text = tree.highlight(code: code, language: lang, nodeID: mode == "tree" ? item.key : nil, theme: .highlightJS)!
                } else if let stream {
                    text = try stream.appendAttributedString(chunk, font: font)
                } else {
                    text = try engine!.attributedString(for: code, language: lang, font: font)
                }
                times.append(DispatchTime.now().uptimeNanoseconds - start)
                precondition(text.string.utf8.elementsEqual(code.utf8))
            }
        }
        let start = DispatchTime.now().uptimeNanoseconds
        if let stream { _ = try stream.finish() }
        if mode == "tree" { tree?.releaseIncrementalState(for: item.key) }
        let finish = DispatchTime.now().uptimeNanoseconds - start
        let mem = Footprint()
        record(["mode": mode, "key": item.key, "us": times.map { Int(($0 + 500) / 1000) },
                "finishUS": Int((finish + 500) / 1000), "base": base.current, "peak": mem.peak,
                "thermalStart": thermal, "thermal": ProcessInfo.processInfo.thermalState.rawValue])
    }
}
