//
//  Filmstack
//

import SwiftUI
import SwiftData

/// Turns demo mode on (or, with `leaves`, off), reporting any failure.
struct DemoModeButton: View {

    /// Leave demo mode instead of trying it.
    var leaves = false
    /// Runs after the switch succeeded.
    var onChange: () -> Void = {}

    @Environment(\.modelContext) private var context
    @State private var error: String?

    var body: some View {
        Button(leaves ? "Leave Demo Mode" : "Try Demo Mode",
               systemImage: leaves ? "xmark.circle" : "play.circle",
               role: leaves ? .destructive : nil) {
            do {
                if leaves {
                    try DemoMode.end(in: context)
                } else {
                    try DemoMode.start(in: context)
                }
                onChange()
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
        .alert("Demo Mode", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: {
            Text(error ?? "")
        }
    }
}
