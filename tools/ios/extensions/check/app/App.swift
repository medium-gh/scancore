// SPDX-License-Identifier: GPL-3.0-or-later
// An app that only checks what runs SCANCORE's extensions (Check.swift), in
// the simulator.
import SwiftUI

@main
struct CheckApp: App {
    var body: some Scene {
        WindowGroup {
            Text("SCANCORE's extensions")
                .task { await Check().run() }
        }
    }
}
