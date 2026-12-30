import SwiftUI
import SwiftData

@main
struct InwentaryzatorApp: App {
    var body: some Scene {
        WindowGroup {
            ProjectListView()
        }
        .modelContainer(for: ProjectRecord.self)
    }
}
