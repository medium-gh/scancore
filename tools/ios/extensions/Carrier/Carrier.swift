// SPDX-License-Identifier: GPL-3.0-or-later
// Only there to be built: declares SCANCORE's extension point, for which the
// build writes the file iOS reads it from, and carries the helper. Both are
// then put into the real app (assemble.sh). In the simulator it runs the
// checks (Check.swift).
import ExtensionFoundation
import SwiftUI

extension AppExtensionPoint {
    @Definition
    static var javaHelper: AppExtensionPoint {
        Name("java-helper")
        UserInterface(false)
    }
}

@main
struct Carrier: App {
    var body: some Scene {
        WindowGroup {
            Text("SCANCORE's extension helper")
                .task { await Check().run() }
        }
    }
}
