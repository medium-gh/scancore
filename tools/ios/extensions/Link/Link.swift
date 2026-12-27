// SPDX-License-Identifier: GPL-3.0-or-later
// SCANCORE's side of the extension helper: finds it, starts it as a process of
// its own and passes lines of JSON both ways. A framework, because the app
// itself is built for older systems and without Swift; src/extensions/
// AppleHost.cpp opens it where the system is new enough and calls the three
// functions below.
import ExtensionFoundation
import Foundation

@objc(ScancoreLines)
protocol ScancoreLines {
    func line(_ text: String)
}

typealias Said = @convention(c) (UnsafePointer<CChar>, UnsafeMutableRawPointer?) -> Void

final class Link: NSObject, ScancoreLines, @unchecked Sendable {
    private let queue = DispatchQueue(label: "scancore.helper")
    private let said: Said
    private let gone: Said
    private let context: UnsafeMutableRawPointer?
    // All below on the queue only.
    private var waiting: [String] = []
    private var process: AppExtensionProcess?
    private var connection: NSXPCConnection?
    private var over = false

    init(said: @escaping Said, gone: @escaping Said, context: UnsafeMutableRawPointer?) {
        self.said = said
        self.gone = gone
        self.context = context
    }

    func open() {
        Task {
            do {
                let identity = try await Link.helper()
                let configuration = AppExtensionProcess.Configuration(appExtensionIdentity: identity) { [weak self] in
                    self?.end("The extension helper was ended by the system.")
                }
                let process = try await AppExtensionProcess(configuration: configuration)
                let connection = try process.makeXPCConnection()
                connection.remoteObjectInterface = NSXPCInterface(with: ScancoreLines.self)
                connection.exportedInterface = NSXPCInterface(with: ScancoreLines.self)
                connection.exportedObject = self
                connection.interruptionHandler = { [weak self] in self?.end("The extension helper stopped.") }
                connection.invalidationHandler = { [weak self] in self?.end("The extension helper stopped.") }
                queue.async {
                    guard !self.over else {
                        connection.invalidate()
                        return process.invalidate()
                    }
                    connection.resume()
                    self.process = process
                    self.connection = connection
                    let lines = self.waiting
                    self.waiting = []
                    lines.forEach(self.pass)
                }
            } catch {
                end("The extension helper could not start (\(error.localizedDescription)).")
            }
        }
    }

    // The system tells which helpers it has for the app's extension point,
    // right after an install a moment later. The point is named after the
    // app's id; a signing tool that changes the id renames both, or neither.
    private static func helper() async throws -> AppExtensionIdentity {
        var failure: Error = CocoaError(.fileNoSuchFile)
        for app in Set([Bundle.main.bundleIdentifier ?? "", "com.mediumdev.scancore"]).sorted(by: { $0.count > $1.count }) {
            do {
                let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: AppExtensionPoint(identifier: fixed(app + ".java-helper")))
                for _ in 0..<20 {
                    if let found = await monitor.state.identities.first { return found }
                    try await Task.sleep(for: .milliseconds(250))
                }
            } catch {
                failure = error
            }
        }
        throw failure
    }

    // Apple takes only a name written in the code. This one is known when
    // the app runs, so it is put into what Swift makes of such a name: where
    // the text is, how long it is, and that it is ASCII. (Never freed.)
    private static func fixed(_ name: String) -> StaticString {
        assert(MemoryLayout<StaticString>.size == MemoryLayout<(UInt, UInt, UInt8)>.size)
        let text = strdup(name)!
        return unsafeBitCast((UInt(bitPattern: text), UInt(strlen(text)), UInt8(0x2)), to: StaticString.self)
    }

    func send(_ text: String) {
        queue.async { self.connection == nil ? self.waiting.append(text) : self.pass(text) }
    }

    private func pass(_ text: String) {
        let remote = connection?.remoteObjectProxyWithErrorHandler { [weak self] _ in self?.end("The extension helper stopped.") }
        (remote as? ScancoreLines)?.line(text)
    }

    func line(_ text: String) {
        queue.async { if !self.over { text.withCString { self.said($0, self.context) } } }
    }

    private func end(_ why: String) {
        queue.async {
            guard !self.over else { return }
            self.finish()
            why.withCString { self.gone($0, self.context) }
        }
    }

    // Nothing is called any more once this returns.
    func close() { queue.sync { finish() } }

    private func finish() {
        over = true
        waiting = []
        connection?.invalidate()
        process?.invalidate()
        connection = nil
        process = nil
    }
}

// Starts the helper. `said` gets each line from it, `gone` once why it is no
// more; both on a thread of the link's, never after scancore_helper_close.
@_cdecl("scancore_helper_open")
public func scancoreHelperOpen(_ said: @escaping @convention(c) (UnsafePointer<CChar>, UnsafeMutableRawPointer?) -> Void,
                               _ gone: @escaping @convention(c) (UnsafePointer<CChar>, UnsafeMutableRawPointer?) -> Void,
                               _ context: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
    let link = Link(said: said, gone: gone, context: context)
    link.open()
    return Unmanaged.passRetained(link).toOpaque()
}

@_cdecl("scancore_helper_send")
public func scancoreHelperSend(_ link: UnsafeMutableRawPointer, _ line: UnsafePointer<CChar>) {
    Unmanaged<Link>.fromOpaque(link).takeUnretainedValue().send(String(cString: line))
}

@_cdecl("scancore_helper_close")
public func scancoreHelperClose(_ link: UnsafeMutableRawPointer) {
    Unmanaged<Link>.fromOpaque(link).takeRetainedValue().close()
}
