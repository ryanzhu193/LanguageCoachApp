import SwiftUI

struct RootTabView: View {
    var body: some View {
        TabView {
            PracticeHomeView()
                .tabItem {
                    Label("Practice", systemImage: "waveform.and.mic")
                }

            ProgressDashboardView()
                .tabItem {
                    Label("Progress", systemImage: "chart.bar.xaxis")
                }

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
        }
    }
}
