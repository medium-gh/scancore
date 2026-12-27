// SPDX-License-Identifier: GPL-3.0-or-later
// Java and the extension host inside an app, as SCANCORE has them
// (src/extensions/AppleHost.cpp), in the simulator: through the framework's
// functions, with the test extensions and the calls of check/calls.json.
// Prints what it saw as "RESULT {json}" lines and ends the app.
// "--phone" runs host/PhoneCheck.java in place of the host.
import Foundation

private typealias Said = @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
private typealias Strings = UnsafePointer<UnsafePointer<CChar>?>
private typealias Start = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>, Strings, Int32, Strings, Int32, Said, UnsafeMutableRawPointer?) -> UnsafePointer<CChar>?
private typealias Send = @convention(c) (UnsafePointer<CChar>) -> Void
private typealias Memory = @convention(c) (UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>) -> Void

private func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }

private func jsonText(_ value: Any?) -> String {
    guard let value, let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]) else { return "null" }
    return String(decoding: data, as: UTF8.self)
}

private struct Answer: @unchecked Sendable {
    let values: [String: Any]
    let ms: Double
    var result: Any? { values["result"] }
    var error: String? { (values["error"] as? [String: Any]).map { $0["message"] as? String ?? "error" } }
}

// The one Java of this process.
private final class Java: @unchecked Sendable {
    static let shared = Java()

    private let bundle = Bundle.main.bundleURL
    private let library: UnsafeMutableRawPointer?
    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<[String: Any], Never>] = [:]
    private var nextId = 1

    private init() { library = dlopen(bundle.path + "/Frameworks/ExtensionRunner.framework/ExtensionRunner", RTLD_NOW | RTLD_LOCAL) }

    private func function<F>(_ name: String, _ type: F.Type) -> F {
        guard let library, let address = dlsym(library, name) else { fatalError("no \(name): \(String(cString: dlerror()))") }
        return unsafeBitCast(address, to: type)
    }

    // Null, or why it did not start.
    func start(_ main: String, _ more: [String], _ root: URL) -> String? {
        let jars = ((try? FileManager.default.contentsOfDirectory(atPath: bundle.path + "/ExtensionHost/jars")) ?? []).filter { $0.hasSuffix(".jar") }.sorted()
        // (As AppleHost.cpp has them.)
        let options = [
            "-Xmx256m", "-Xss16m", "-Xrs", "-XX:+UseSerialGC", "-XX:MinHeapFreeRatio=10", "-XX:MaxHeapFreeRatio=25", "-XX:CompressedClassSpaceSize=64m",
            "-XX:+DisplayVMOutputToStderr", "-Dfile.encoding=UTF-8", "--sun-misc-unsafe-memory-access=allow",
            "-Dcom.dokar.quickjs.library.path=\(bundle.path)/Frameworks/QuickJS.framework", "-Dcom.dokar.quickjs.library.name=QuickJS",
            "-Dorg.sqlite.lib.path=\(bundle.path)/Frameworks/SQLite.framework", "-Dorg.sqlite.lib.name=SQLite",
            "-Djava.io.tmpdir=" + NSTemporaryDirectory(), "-Duser.home=" + NSHomeDirectory(),
            "-Djava.class.path=" + jars.map { "\(bundle.path)/ExtensionHost/jars/\($0)" }.joined(separator: ":"),
        ] + more
        let arguments = ["--root", root.path, "--app-version", "check", "--user-agent", "check"]
        return withStrings(options) { options in
            withStrings(arguments) { arguments in
                function("scancore_java_start", Start.self)(
                    bundle.path + "/Frameworks/Java.framework/Java", main, options.baseAddress!, Int32(options.count), arguments.baseAddress!, Int32(arguments.count),
                    { text, _ in Java.shared.said(text.map { String(cString: $0) }) }, nil
                ).map { String(cString: $0) }
            }
        }
    }

    // {used, left} in MB.
    func memory() -> [String: Any] {
        var used: UInt64 = 0, left: UInt64 = 0
        function("scancore_java_memory", Memory.self)(&used, &left)
        return ["usedMb": used >> 20, "leftMb": left >> 20]
    }

    private func said(_ text: String?) {
        guard let text else { return print("RESULT {\"step\":\"over\",\"good\":false}") }
        guard let values = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], values["ask"] == nil, let id = values["id"] as? Int else { return }
        lock.withLock { waiting.removeValue(forKey: id) }?.resume(returning: values)
    }

    func call(_ method: String, _ params: [String: Any] = [:], seconds: Double = 120) async -> Answer {
        let begun = now()
        let values = await withCheckedContinuation { (continuation: CheckedContinuation<[String: Any], Never>) in
            let id = lock.withLock { () -> Int in
                defer { nextId += 1 }
                waiting[nextId] = continuation
                return nextId
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [weak self] in
                self?.lock.withLock { self?.waiting.removeValue(forKey: id) }?.resume(returning: ["error": ["message": "no answer in \(Int(seconds)) s"]])
            }
            function("scancore_java_send", Send.self)(jsonText(["id": id, "method": method, "params": params]))
        }
        return Answer(values: values, ms: now() - begun)
    }
}

private func withStrings<R>(_ strings: [String], _ body: (UnsafeBufferPointer<UnsafePointer<CChar>?>) -> R) -> R {
    let copies = strings.map { UnsafePointer(strdup($0)) }
    defer { copies.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
    return copies.withUnsafeBufferPointer(body)
}

final class Check: @unchecked Sendable {
    private let base: String
    private let extensions = Bundle.main.bundleURL.appending(path: "extensions")
    private let root = URL.cachesDirectory.appending(path: "host")
    private var failed = 0

    init() {
        let arguments = CommandLine.arguments
        let port = arguments.firstIndex(of: "--port").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "8123"
        base = "http://fixture.test:" + port
    }

    private func report(_ step: String, good: Bool, _ values: [String: Any]) {
        if !good { failed += 1 }
        print("RESULT " + jsonText(values.merging(["step": step, "good": good]) { $1 }))
        fflush(stdout)
    }

    private func report(_ step: String, _ answer: Answer, expected: String = "") {
        let text = answer.error ?? jsonText(answer.result)
        let good = answer.error == nil && text.contains(expected)
        report(step, good: good, ["ms": answer.ms.rounded(), "answer": String(text.prefix(good ? 160 : 3000))])
    }

    func run() async {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if CommandLine.arguments.contains("--phone") {
            // Says its own RESULT and ends the app.
            let why = Java.shared.start("PhoneCheck", [], root)
            report("phone", good: false, ["reason": why ?? "it asked for a line"])
            exit(1)
        }
        do {
            try await host()
        } catch {
            report("end", good: false, ["reason": "\(error)"])
        }
        print("RESULT " + jsonText(["step": "end", "ok": failed == 0, "failed": failed]))
        fflush(stdout)
        exit(failed == 0 ? 0 : 1)
    }

    // Values that are only known now, in the calls' parameters.
    private func filled(_ value: Any, _ target: String, _ last: Any?) -> Any {
        switch value {
        case let text as String:
            if text == "{first}" { return (last as? [Any])?.first ?? NSNull() }
            return text.replacingOccurrences(of: "{base}", with: base).replacingOccurrences(of: "{target}", with: target)
        case let values as [String: Any]: return values.mapValues { filled($0, target, last) }
        default: return value
        }
    }

    private func host() async throws {
        let java = Java.shared
        setenv("SCANCORE_HOST_TEST_LOOPBACK", "1", 1)
        let before = java.memory(), begun = now()
        let why = java.start("com/mediumdev/scancore/host/desktop/Embedded", ["-Dscancore.testext.base=" + base], root)
        report("host.start", good: why == nil, ["ms": (now() - begun).rounded(), "why": why ?? "", "memoryBefore": before, "memory": java.memory()])
        if why != nil { return }
        report("host.hello", await java.call("hello"), expected: "version")
        // A second start answers as the first did.
        report("host.again", good: java.start("Nothing", [], root) == nil, [:])
        let target = root.path + "/picture"

        let lists = try JSONSerialization.jsonObject(with: Data(contentsOf: extensions.appending(path: "calls.json"))) as? [[String: Any]] ?? []
        for list in lists {
            guard let file = list["file"] as? String, let pkg = list["pkg"] as? String, let calls = list["calls"] as? [[Any]] else { continue }
            let kind = file + "."
            var params: [String: Any] = ["pkg": pkg, "apk": extensions.appending(path: file).path]
            if let signer = list["signer"] as? String {
                params["signer"] = try String(contentsOf: extensions.appending(path: signer), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let load = await java.call("load", params)
            report(kind + "load", load, expected: "\"id\"")
            params["source"] = (load.result as? [[String: Any]])?.first?["id"] ?? ""
            var last: Any?
            for call in calls {
                guard call.count == 3, let method = call[0] as? String, let given = filled(call[1], target, last) as? [String: Any], let expected = call[2] as? String else { continue }
                let answer = await java.call(method, params.merging(given) { $1 })
                report(kind + method, answer, expected: expected)
                last = answer.result
            }
            report(kind + "memory", good: true, java.memory())
        }
        report("picture", good: ((try? Data(contentsOf: URL(filePath: target)))?.count ?? 0) > 40, [:])
        // Once nothing is asked for a while, Java tidies up.
        try await Task.sleep(for: .seconds(20))
        report("idle", good: true, java.memory())
        report("host.later", await java.call("hello"), expected: "version")
    }
}
