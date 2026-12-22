import UIKit
#if LEGACY
    import Highlighter
#elseif TREE
    import TreeSitterHighlighting
#elseif NATIVE
    import SyntaxHighlightKit
#endif

@main
final class Entry: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let source = ProcessInfo.processInfo.environment["SOURCE"] ?? "let a = 1"
        let lang = ProcessInfo.processInfo.environment["LANGUAGE"] ?? "swift"
        let text: NSAttributedString?
        #if LEGACY
            let h = Highlighter()
            h?.setTheme("default-light", withFont: "Courier", ofSize: 15)
            text = h?.highlight(source, as: lang)
        #elseif TREE
            let engine = SyntaxHighlighter(maximumCachedCodeBlocks: 1)
            let id = ProcessInfo.processInfo.environment["STREAM"]
            text = engine.highlight(code: source, language: lang, nodeID: id, theme: .highlightJS)
            if let id { engine.releaseIncrementalState(for: id) }
        #elseif NATIVE
            #if STREAM
                let engine = try! NativeHighlighter()
                if ProcessInfo.processInfo.environment["STREAM"] != nil {
                    let stream = HighlightStream(engine: engine, language: lang)
                    text = try? stream.appendAttributedString(source)
                    print((try? stream.finish().count) as Any)
                } else {
                    text = try? engine.attributedString(for: source, language: lang)
                }
            #else
                text = try? NativeHighlighter().attributedString(for: source, language: lang)
            #endif
        #else
            text = NSAttributedString(string: source)
        #endif
        print(lang, text as Any)
        return true
    }
}
