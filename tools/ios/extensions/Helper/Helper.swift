// SPDX-License-Identifier: GPL-2.0-or-later
// SCANCORE's extension helper: an app extension that iOS runs as a process of
// its own. Java lives here and never in the app; the two share nothing but
// lines of JSON. Lines named "helper.…" are answered here, all others go to
// Java's standard input, and what Java writes to its standard output goes
// back.
import ExtensionFoundation
import Foundation

@objc(ScancoreLines)
protocol ScancoreLines {
    func line(_ text: String)
}

@main
final class ExtensionHelper: AppExtension {
    required init() {}

    @AppExtensionPoint.Bind
    var extensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "com.mediumdev.scancore", name: "java-helper")
    }

    var configuration: some AppExtensionConfiguration {
        ConnectionHandler { connection in Lines.shared.accept(connection) }
    }
}

private func jsonText(_ value: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.withoutEscapingSlashes]) else { return "{}" }
    return String(decoding: data, as: UTF8.self)
}

private let javaMade: @convention(c) () -> Void = { Lines.shared.started() }

final class Lines: NSObject, ScancoreLines, @unchecked Sendable {
    static let shared = Lines()

    // What the host keeps (cookies, settings, converted extensions), and what
    // can be had again: the extensions' files and pictures on their way.
    private let data = URL.applicationSupportDirectory.appending(path: "host")
    private let files = URL.cachesDirectory.appending(path: "extensions")
    private let pictures = URL.temporaryDirectory.appending(path: "pictures")
    private var log: URL { files.appending(path: "java.log") }

    private var app: ScancoreLines?
    private var toJava: FileHandle?
    private var startId: Any?

    func accept(_ connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: ScancoreLines.self)
        connection.exportedObject = self
        connection.remoteObjectInterface = NSXPCInterface(with: ScancoreLines.self)
        // Without the app there is nothing left to do here.
        connection.invalidationHandler = { _exit(0) }
        app = connection.remoteObjectProxyWithErrorHandler { _ in } as? ScancoreLines
        connection.resume()
        return true
    }

    private func answer(_ id: Any, _ result: Any) { app?.line(jsonText(["id": id, "result": result])) }
    private func fail(_ id: Any, _ message: String) { app?.line(jsonText(["id": id, "error": ["message": message, "status": 503]])) }

    // One at a time, as the connection hands them over.
    func line(_ text: String) {
        // Nearly every line is Java's: only this process's own are read here.
        guard text.contains("\"helper."),
              let request = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], let id = request["id"],
              let method = request["method"] as? String, method.hasPrefix("helper.")
        else {
            do { try toJava?.write(contentsOf: Data((text.hasSuffix("\n") ? text : text + "\n").utf8)) } catch { _exit(1) }
            return
        }
        let params = request["params"] as? [String: Any] ?? [:]
        switch method {
        case "helper.start": start(id, params)
        case "helper.keep": keep(id, params)
        case "helper.take": take(id, params)
        case "helper.info": answer(id, info())
        case "helper.log": answer(id, ["text": String(tail(6000))])
        case "helper.end": kill(getpid(), SIGKILL)
        default: fail(id, "The helper does not know \(method).")
        }
    }

    private func info() -> [String: Any] {
        let mb = { (bytes: UInt64) in (Double(bytes) / 1_048_576 * 10).rounded() / 10 }
        return [
            "pid": getpid(), "bundle": Bundle.main.bundleIdentifier ?? "", "home": NSHomeDirectory(), "footprintMb": mb(scancore_footprint()),
            "peakMb": mb(scancore_footprint_peak()), "leftMb": mb(scancore_memory_left()), "writableCodeMb": mb(scancore_executable_memory()),
        ]
    }

    private func tail(_ count: Int) -> Substring { ((try? String(contentsOf: log, encoding: .utf8)) ?? "").suffix(count) }

    // An extension's file, which the helper could not open by itself. Without
    // its bytes: whether it is here already.
    private func keep(_ id: Any, _ params: [String: Any]) {
        guard let name = params["name"] as? String, !name.contains("/"), !name.hasPrefix(".") else { return fail(id, "That is no file name.") }
        let url = files.appending(path: name)
        guard let text = params["base64"] as? String else {
            return answer(id, FileManager.default.fileExists(atPath: url.path) ? ["path": url.path] : [:])
        }
        do {
            guard let bytes = Data(base64Encoded: text) else { return fail(id, "The file arrived damaged.") }
            try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
            // Its older versions go.
            let mine = String(name.prefix(while: { $0 != "@" })) + "@"
            for old in try FileManager.default.contentsOfDirectory(at: files, includingPropertiesForKeys: nil) where old.lastPathComponent.hasPrefix(mine) {
                try? FileManager.default.removeItem(at: old)
            }
            try bytes.write(to: url, options: .atomic)
            answer(id, ["path": url.path])
        } catch {
            fail(id, "The helper could not keep the file (\(error.localizedDescription)).")
        }
    }

    // A picture the host wrote, for the app; gone here afterwards.
    private func take(_ id: Any, _ params: [String: Any]) {
        let url = pictures.appending(path: ((params["name"] as? String ?? "") as NSString).lastPathComponent)
        guard let bytes = try? Data(contentsOf: url, options: .mappedIfSafe) else { return fail(id, "The picture is not there.") }
        answer(id, ["base64": bytes.base64EncodedString()])
        try? FileManager.default.removeItem(at: url)
    }

    // Java stands: what comes now is for the host.
    func started() {
        guard let id = startId else { return }
        startId = nil
        answer(id, ["pictures": pictures.path])
    }

    private func start(_ id: Any, _ params: [String: Any]) {
        guard toJava == nil else { return answer(id, ["pictures": pictures.path]) }
        let bundle = Bundle.main.bundleURL
        let library = bundle.appending(path: "Frameworks/Java.framework/Java").path
        let jars = ((try? FileManager.default.contentsOfDirectory(atPath: bundle.appending(path: "host/jars").path)) ?? []).filter { $0.hasSuffix(".jar") }.sorted()
        guard !jars.isEmpty, FileManager.default.fileExists(atPath: library) else { return fail(id, "This SCANCORE was packed without its extension runtime.") }
        do {
            try? FileManager.default.removeItem(at: pictures)
            for folder in [data, files, pictures] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        } catch {
            return fail(id, "The helper has no place for its files (\(error.localizedDescription)).")
        }
        for (name, value) in params["environment"] as? [String: String] ?? [:] { setenv(name, value, 1) }

        // As much for Java as a device can spare; the helper's own memory and
        // what Java takes beside its heap come on top.
        let left = Int(scancore_memory_left() / 1_048_576)
        let heap = left == 0 ? 256 : min(512, max(96, left / 2))
        let options = [
            "-Xmx\(heap)m", "-XX:+UseSerialGC", "-XX:CompressedClassSpaceSize=64m", "-XX:+DisplayVMOutputToStderr",
            // Large as on computers: Java's regular expressions recurse per
            // character, and some extensions run theirs over whole pages.
            "-Xss16m", "-Dfile.encoding=UTF-8", "--sun-misc-unsafe-memory-access=allow",
            "-Dcom.dokar.quickjs.library.path=" + bundle.appending(path: "Frameworks/QuickJS.framework").path, "-Dcom.dokar.quickjs.library.name=QuickJS",
            "-Djava.io.tmpdir=" + NSTemporaryDirectory(), "-Duser.home=" + NSHomeDirectory(),
            "-XX:ErrorFile=" + files.appending(path: "java-crash.log").path,
            "-Djava.class.path=" + jars.map { bundle.appending(path: "host/jars/" + $0).path }.joined(separator: ":"),
        ] + (params["options"] as? [String] ?? [])
        var arguments = ["--root", data.path]
        for (name, key) in [("--user-agent", "userAgent"), ("--app-version", "appVersion")] {
            if let value = params[key] as? String, !value.isEmpty { arguments += [name, value] }
        }

        // Java's standard streams: two pipes and a log.
        let input = Pipe(), output = Pipe()
        dup2(input.fileHandleForReading.fileDescriptor, 0)
        dup2(output.fileHandleForWriting.fileDescriptor, 1)
        let logFile = open(log.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        if logFile >= 0 { dup2(logFile, 2) }
        toJava = input.fileHandleForWriting
        startId = id

        Thread { self.read(output.fileHandleForReading) }.start()
        let java = Thread {
            // (Held: a pipe closes with its last holder.)
            _ = (input, output)
            // (Another class only in the checks, tools/ios/extensions/check.)
            let main = params["main"] as? String ?? "com/mediumdev/scancore/host/desktop/MainKt"
            let status = withStrings(options) { options in
                withStrings(arguments) { arguments in
                    scancore_run_java(library, main, options.baseAddress, Int32(options.count),
                                      arguments.baseAddress, Int32(arguments.count), javaMade)
                }
            }
            // Only a Java that did not start comes back here: the host ends
            // the process itself.
            if let id = self.startId {
                self.startId = nil
                self.fail(id, "The extension runtime did not start (\(status)): \(self.tail(600))")
                Thread.sleep(forTimeInterval: 1)
            }
            _exit(1)
        }
        java.stackSize = 16 << 20
        java.start()
    }

    // Java's answers, line by line. What is not JSON is the virtual machine
    // talking and goes to the log.
    private func read(_ handle: FileHandle) {
        var rest = Data()
        while true {
            let some = handle.availableData
            if some.isEmpty { return }
            var from = some.startIndex
            while let end = some[from...].firstIndex(of: 10) {
                rest.append(some[from..<end])
                from = some.index(after: end)
                if rest.first == UInt8(ascii: "{") { app?.line(String(decoding: rest, as: UTF8.self)) } else { FileHandle.standardError.write(rest + [10]) }
                rest = Data()
            }
            rest.append(some[from...])
        }
    }
}

private func withStrings<R>(_ strings: [String], _ body: (UnsafeBufferPointer<UnsafePointer<CChar>?>) -> R) -> R {
    let copies = strings.map { UnsafePointer(strdup($0)) }
    defer { copies.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
    return copies.withUnsafeBufferPointer(body)
}
