import UIKit
import class Highlighter.Highlighter
import SyntaxHighlightKit
import Darwin

struct Footprint {
    var current: UInt64
    var peak: Int64

    init() {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let code = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        precondition(code == KERN_SUCCESS)
        current = info.phys_footprint
        peak = info.ledger_phys_footprint_peak
    }
}

let fixtures: [(String, String)] = [
    ("swift", "func price_IDX(_ x: Int) -> Int {\n    // 订单\n    let tax = x * 2\n    return tax + 1\n}"),
    ("python", "def price_IDX(x):\n    # 订单\n    tax = x * 2\n    code = 'USD'\n    return tax + 1"),
    ("javascript", "function price_IDX(x) {\n    // 订单\n    const tax = x * 2;\n    return tax + 1;\n}"),
    ("typescript", "function price_IDX(x: number): number {\n    // 订单\n    const tax = x * 2;\n    return tax + 1;\n}"),
    ("json", "{\n    \"key\": \"订单_IDX\",\n    \"price\": 42,\n    \"active\": true\n}"),
    ("java", "class Price_IDX {\n    int compute(int x) {\n        return x * 2 + 1;\n    }\n}"),
    ("kotlin", "fun price_IDX(x: Int): Int {\n    // 订单\n    val tax = x * 2\n    return tax + 1\n}"),
    ("go", "func price_IDX(x int) int {\n    // 订单\n    tax := x * 2\n    return tax + 1\n}"),
    ("sql", "SELECT id, price * 2 AS tax\nFROM orders_IDX\nWHERE price > 0\nORDER BY price DESC\nLIMIT 5;"),
    ("bash", "price_IDX() {\n    # 订单\n    local amount=42\n    echo \"$amount\"\n}")
]

func sample(_ language: String, _ lines: Int, _ index: Int) -> String {
    let template = fixtures.first { $0.0 == language }!.1
    let rows = (0 ..< (lines / 5)).map { i in
        template.replacingOccurrences(of: "IDX", with: "\(index)_\(i)")
    }
    return language == "json" ? "[" + rows.joined(separator: ",\n") + "]" : rows.joined(separator: "\n")
}

func run(_ engine: String, mode: String) {
    let thermal = ProcessInfo.processInfo.thermalState.rawValue
    let startSource = sample("swift", 20, 500)
    let baseline = Footprint()
    typealias Render = (String, String) -> NSAttributedString?
    let begin = DispatchTime.now().uptimeNanoseconds
    var native: NativeHighlighter?
    var js: Highlighter?
    let render: Render
    if engine == "js" {
        let h = Highlighter()!
        js = h
        precondition(h.setTheme("default-light", withFont: "Courier", ofSize: 15))
        render = { code, lang in h.highlight(code, as: lang) }
    } else {
        let h = try! NativeHighlighter()
        native = h
        let font = UIFont(name: "Courier", size: 15)!
        render = { code, lang in try? h.attributedString(for: code, language: lang, ignoreIllegals: false, font: font) }
    }
    let initEnd = DispatchTime.now().uptimeNanoseconds
    let first = render(startSource, "swift")
    let firstEnd = DispatchTime.now().uptimeNanoseconds
    precondition(first?.string == startSource)
    let cold = Footprint()
    var failures = 0
    var bytes = 0
    func measure(_ source: String, _ language: String) -> Double {
        return autoreleasepool {
            let start = DispatchTime.now().uptimeNanoseconds
            let text = render(source, language)
            let end = DispatchTime.now().uptimeNanoseconds
            if text?.string.utf8.elementsEqual(source.utf8) != true { failures += 1 }
            bytes += source.utf8.count
            return Double(end - start) / 1e6
        }
    }
    func record(_ scenario: String, _ lang: String, _ times: [Double]) {
        let m = Footprint()
        let row: [String: Any] = [
            "engine": engine, "mode": mode, "test": scenario, "lang": lang, "ms": times,
            "base": baseline.current, "basePeak": baseline.peak, "current": m.current, "peak": m.peak,
            "cold": cold.current, "initMS": Double(initEnd - begin) / 1e6, "firstMS": Double(firstEnd - begin) / 1e6,
            "errors": failures, "thermalStart": thermal, "thermal": ProcessInfo.processInfo.thermalState.rawValue,
            "bytes": bytes
        ]
        let data = try! JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
        print("BENCH " + String(decoding: data, as: UTF8.self))
        fflush(stdout)
    }
    if mode == "scan" {
        let h = native!
        for (lang, _) in fixtures {
            let text = sample(lang, 20, 1000)
            _ = try! h.tokens(for: text, language: lang, ignoreIllegals: false)
        }
        for lines in [20, 200, 1000] {
            for (lang, _) in fixtures where lines < 1000 || lang == "swift" {
                var totals = [Double](), scans = [Double]()
                for i in 1 ... 10 {
                    autoreleasepool {
                        let text = sample(lang, lines, i)
                        let start = DispatchTime.now().uptimeNanoseconds
                        let tokens = try! h.tokens(for: text, language: lang, ignoreIllegals: false)
                        let end = DispatchTime.now().uptimeNanoseconds
                        precondition(!tokens.isEmpty)
                        scans.append(Double(end - start) / 1e6)
                        totals.append(measure(text, lang))
                    }
                }
                record("scanOnly\(lines)", lang, scans)
                record("styled\(lines)", lang, totals)
            }
        }
    } else if mode == "languages" {
        record("firstSwift", "swift", [])
        for (lang, _) in fixtures.dropFirst() {
            record("firstLanguage", lang, [measure(sample(lang, 20, 500), lang)])
        }
        Thread.sleep(forTimeInterval: 1)
        record("settled", "all", [])
    } else if mode == "stream" {
        for k in 1 ... 3 {
            let times = (1 ... 40).map { measure(sample("swift", $0 * 5, k), "swift") }
            record("append", "swift", times)
        }
    } else {
        for (lang, _) in fixtures {
            _ = measure(sample(lang, 20, 1000), lang)
        }
        record("warmup", "all", [])
        for lines in [20, 200] {
            for (lang, _) in fixtures {
                let times = (1 ... 10).map { measure(sample(lang, lines, $0), lang) }
                record("unique\(lines)", lang, times)
            }
        }
        let same = sample("swift", 200, 999)
        _ = measure(same, "swift")
        record("repeat200", "swift", (0 ..< 20).map { _ in measure(same, "swift") })
        record("unique1000", "swift", (1 ... 5).map { measure(sample("swift", 1000, $0), "swift") })
    }
    withExtendedLifetime((native, js, render)) {
        record("end", "all", [])
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Bench", sessionRole: session.role)
        config.delegateClass = BenchScene.self
        return config
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let engine = ProcessInfo.processInfo.environment["BENCH_ENGINE"] ?? "native"
        let mode = ProcessInfo.processInfo.environment["BENCH_MODE"] ?? "blocks"
        application.isIdleTimerDisabled = true
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.4) {
            if mode == "compat" { compatibility() } else { run(engine, mode: mode) }
            exit(0)
        }
        return true
    }
}

final class BenchScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: scene)
        window?.rootViewController = UIViewController()
        window?.makeKeyAndVisible()
    }
}
