// SPDX-License-Identifier: GPL-3.0-or-later
// The helper as SCANCORE uses it (src/extensions/AppleHost.cpp), in the
// simulator: through the link framework's three functions, with the test
// extensions and the calls of check/calls.json. Prints what it saw as
// "RESULT {json}" lines and ends the app.
import Foundation

private typealias Said = @convention(c) (UnsafePointer<CChar>, UnsafeMutableRawPointer?) -> Void

private func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }

private func jsonText(_ value: Any?) -> String {
    guard let value, let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]) else { return "null" }
    return String(decoding: data, as: UTF8.self)
}

private struct Answer: @unchecked Sendable {
    let values: [String: Any]
    let ms: Double
    var result: Any? { values["result"] }
    var fields: [String: Any] { result as? [String: Any] ?? [:] }
    var error: String? { (values["error"] as? [String: Any]).map { $0["message"] as? String ?? "error" } }
}

// One helper process.
private final class Helper: @unchecked Sendable {
    private typealias Open = @convention(c) (Said, Said, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer
    private typealias Send = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>) -> Void
    private typealias Close = @convention(c) (UnsafeMutableRawPointer) -> Void

    private static let library = dlopen(Bundle.main.bundlePath + "/Frameworks/ExtensionLink.framework/ExtensionLink", RTLD_NOW | RTLD_LOCAL)
    private static func function<F>(_ name: String, _ type: F.Type) -> F {
        guard let library, let address = dlsym(library, name) else { fatalError("no \(name): \(String(cString: dlerror()))") }
        return unsafeBitCast(address, to: type)
    }

    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<[String: Any], Never>] = [:]
    private var nextId = 1
    private var why: String?
    private var link: UnsafeMutableRawPointer?

    init() {
        link = Helper.function("scancore_helper_open", Open.self)(
            { text, context in Unmanaged<Helper>.fromOpaque(context!).takeUnretainedValue().said(String(cString: text)) },
            { text, context in Unmanaged<Helper>.fromOpaque(context!).takeUnretainedValue().lost(String(cString: text)) },
            Unmanaged.passUnretained(self).toOpaque())
    }

    // Why it is gone, once it is.
    var gone: String? { lock.withLock { why } }

    func close() {
        if let link { Helper.function("scancore_helper_close", Close.self)(link) }
        link = nil
        lost("closed")
    }

    private func lost(_ text: String) {
        let left = lock.withLock { () -> [CheckedContinuation<[String: Any], Never>] in
            if why == nil { why = text }
            defer { waiting = [:] }
            return Array(waiting.values)
        }
        left.forEach { $0.resume(returning: ["error": ["message": text]]) }
    }

    private func said(_ text: String) {
        guard let values = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], values["ask"] == nil, let id = values["id"] as? Int else { return }
        lock.withLock { waiting.removeValue(forKey: id) }?.resume(returning: values)
    }

    func call(_ method: String, _ params: [String: Any] = [:], seconds: Double = 120) async -> Answer {
        let begun = now()
        let values = await withCheckedContinuation { (continuation: CheckedContinuation<[String: Any], Never>) in
            let id = lock.withLock { () -> Int in
                defer { nextId += 1 }
                if why == nil { waiting[nextId] = continuation }
                return nextId
            }
            if let gone { return continuation.resume(returning: ["error": ["message": gone]]) }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [weak self] in
                self?.lock.withLock { self?.waiting.removeValue(forKey: id) }?.resume(returning: ["error": ["message": "no answer in \(Int(seconds)) s"]])
            }
            Helper.function("scancore_helper_send", Send.self)(link!, jsonText(["id": id, "method": method, "params": params]))
        }
        return Answer(values: values, ms: now() - begun)
    }
}

final class Check: @unchecked Sendable {
    private let base: String
    private let extensions = Bundle.main.bundleURL.appending(path: "extensions")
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

    private func start(_ helper: Helper, _ more: [String: Any] = [:]) async -> Answer {
        await helper.call("helper.start", [
            "userAgent": "check", "appVersion": "check", "options": ["-Dscancore.testext.base=" + base], "environment": ["SCANCORE_HOST_TEST_LOOPBACK": "1"],
        ].merging(more) { $1 })
    }

    func run() async {
        do {
            await pictures()
            try await host()
        } catch {
            report("end", good: false, ["reason": "\(error)"])
        }
        print("RESULT " + jsonText(["step": "end", "ok": failed == 0, "failed": failed]))
        fflush(stdout)
        exit(failed == 0 ? 0 : 1)
    }

    // The system's picture and text functions behind Java's classes
    // (host/PicturesCheck.java), which writes what it saw to the log and ends.
    private func pictures() async {
        let helper = Helper()
        report("helper", await helper.call("helper.info"), expected: "\"writableCodeMb\":0")
        report("pictures.start", await start(helper, ["main": "PicturesCheck"]))
        for _ in 0..<240 where helper.gone == nil { try? await Task.sleep(for: .milliseconds(500)) }
        let gone = helper.gone
        helper.close()
        let next = Helper()
        let log = await next.call("helper.log")
        let text = log.fields["text"] as? String ?? log.error ?? ""
        report("pictures", good: gone != nil && text.contains("pictures: all right"), ["gone": gone ?? "still there", "log": text])
        next.close()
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
        let helper = Helper()
        let begun = now()
        let started = await start(helper)
        report("host.start", started)
        report("host.hello", await helper.call("hello"), expected: "version")
        report("host.ready", good: true, ["ms": (now() - begun).rounded()])
        let target = (started.fields["pictures"] as? String ?? "") + "/picture"

        var comics: [String: Any] = [:]
        let lists = try JSONSerialization.jsonObject(with: Data(contentsOf: extensions.appending(path: "calls.json"))) as? [[String: Any]] ?? []
        for list in lists {
            guard let file = list["file"] as? String, let pkg = list["pkg"] as? String, let calls = list["calls"] as? [[Any]] else { continue }
            let kind = file + "."
            let kept = await helper.call("helper.keep", ["name": pkg + "@1." + (file as NSString).pathExtension, "base64": try Data(contentsOf: extensions.appending(path: file)).base64EncodedString()])
            report(kind + "keep", kept, expected: pkg)
            var params: [String: Any] = ["pkg": pkg, "apk": kept.fields["path"] ?? ""]
            if let signer = list["signer"] as? String {
                params["signer"] = try String(contentsOf: extensions.appending(path: signer), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let load = await helper.call("load", params)
            report(kind + "load", load, expected: "\"id\"")
            params["source"] = (load.result as? [[String: Any]])?.first?["id"] ?? ""
            if comics.isEmpty { comics = params }
            var last: Any?
            for call in calls {
                guard call.count == 3, let method = call[0] as? String, let given = filled(call[1], target, last) as? [String: Any], let expected = call[2] as? String else { continue }
                let answer = await helper.call(method, params.merging(given) { $1 })
                report(kind + method, answer, expected: expected)
                last = answer.result
            }
            report(kind + "memory", await helper.call("helper.info"))
        }
        let picture = await helper.call("helper.take", ["name": "picture"])
        report("picture", good: (picture.fields["base64"] as? String ?? "").count > 40, ["ms": picture.ms.rounded(), "error": picture.error ?? ""])

        // Ended in the middle of a call, as the system does when it needs the
        // memory: the call fails, the app stays, and the next helper works.
        let request = comics.merging(["page": 1, "query": "slow"]) { $1 }
        async let slow = helper.call("search", request)
        try await Task.sleep(for: .milliseconds(500))
        _ = await helper.call("helper.end", seconds: 10)
        let answer = await slow
        report("ended", good: helper.gone != nil && answer.error != nil, ["gone": helper.gone ?? "still there", "ms": answer.ms.rounded()])
        helper.close()
        let second = Helper()
        let again = now()
        _ = await start(second)
        report("again", await second.call("hello"), expected: "version")
        report("again.ready", good: true, ["ms": (now() - again).rounded()])
        second.close()
    }
}
