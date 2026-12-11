import SwiftUI

/// App entry point: one full-screen view showing the Backstreet web app.
@main
struct BackstreetApp: App {
    var body: some Scene {
        WindowGroup {
            WebView()
                .ignoresSafeArea() // the web app handles the notch and home bar itself
        }
    }
}
