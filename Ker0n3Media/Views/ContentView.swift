import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: AppStore
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack { HomeView() }
                .tabItem { Label("Inicio", systemImage: selection == 0 ? "house.fill" : "house") }.tag(0)
            NavigationStack { CatalogListView(kind: "movie") }
                .tabItem { Label("Películas", systemImage: selection == 1 ? "film.fill" : "film") }.tag(1)
            NavigationStack { CatalogListView(kind: "tv") }
                .tabItem { Label("Series", systemImage: selection == 2 ? "tv.fill" : "tv") }.tag(2)
            NavigationStack { FavoritesView() }
                .tabItem { Label("Mi lista", systemImage: selection == 3 ? "heart.fill" : "heart") }.tag(3)
            NavigationStack { SettingsView() }
                .tabItem { Label("Ajustes", systemImage: selection == 4 ? "gearshape.fill" : "gearshape") }.tag(4)
        }
        .tint(.white)
    }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0; Scanner(string: s).scanHexInt64(&int)
        let r,g,b: UInt64
        switch s.count { case 6: (r,g,b) = ((int>>16)&0xff,(int>>8)&0xff,int&0xff); default: (r,g,b) = (14,15,19) }
        self.init(.sRGB, red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255, opacity: 1)
    }
}
