import SwiftUI

@main
struct MCNotesApp: App {
    @State private var store = TakeStore()

    var body: some Scene {
        WindowGroup {
            ContentView().environment(store)
        }
    }
}
