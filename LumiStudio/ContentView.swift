import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var library: PhotoLibraryStore
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            CaptureView()
                .tabItem { Label("相机", systemImage: "camera") }
                .tag(0)

            LibraryView()
                .tabItem { Label("观片台", systemImage: "rectangle.stack") }
                .tag(1)

            FilmEditorView()
                .tabItem { Label("显影", systemImage: "slider.horizontal.3") }
                .tag(2)
        }
        .tint(.orange)
    }
}
