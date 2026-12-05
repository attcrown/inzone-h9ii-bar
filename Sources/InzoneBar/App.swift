import SwiftUI

@main
struct InzoneBarApp: App {
    @StateObject private var model = HeadsetModel()

    var body: some Scene {
        MenuBarExtra {
            MenuView(m: model)
        } label: {
            if let b = model.battery {
                Label("\(b)%", systemImage: "headphones")
                    .labelStyle(.titleAndIcon)
            } else {
                Image(systemName: "headphones")
            }
        }
        .menuBarExtraStyle(.window)
    }
}
