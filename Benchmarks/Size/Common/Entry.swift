import UIKit
#if LEGACY
    import Highlighter
#elseif NATIVE
    import NativeHighlight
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
        #elseif NATIVE
            text = try? NativeHighlighter().attributedString(for: source, language: lang)
        #else
            text = NSAttributedString(string: source)
        #endif
        print(lang, text as Any)
        return true
    }
}
