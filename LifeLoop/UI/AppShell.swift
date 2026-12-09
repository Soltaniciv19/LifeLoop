import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case today = "Today", focus = "Focus", routines = "Routines", health = "Health"
    case learning = "Learning", goals = "Goals", statistics = "Statistics", settings = "Settings"

    var id: Self { self }
    var icon: String {
        switch self {
        case .today: "sun.max"
        case .focus: "timer"
        case .routines: "point.topleft.down.to.point.bottomright.curvepath"
        case .health: "heart"
        case .learning: "book"
        case .goals: "target"
        case .statistics: "chart.bar.xaxis"
        case .settings: "gearshape"
        }
    }
}

struct AppShell: View {
    @Environment(LifeLoopStore.self) private var store
    @Binding var page: Page

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Palette.border).frame(width: 1).accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    switch page {
                    case .today: TodayView(page: $page)
                    case .focus: FocusPage()
                    case .routines: RoutinesPage()
                    case .health: HealthPage()
                    case .learning: LearningPage()
                    case .goals: GoalsPage(page: $page)
                    case .statistics: StatisticsPage()
                    case .settings: SettingsPage()
                    }
                }
                .frame(maxWidth: 1050)
                .padding(.horizontal, 29)
                .padding(.top, 25)
                .padding(.bottom, 26)
                .frame(maxWidth: .infinity)
            }
            .id(page)
            .background(Palette.canvas)
            .accessibilityIdentifier("page-\(page.rawValue)")
        }
        .background(Palette.canvas)
        .tint(Palette.accent)
        .frame(minWidth: 870, minHeight: 600)
        .alert("LifeLoop", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK") { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "infinity").font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Palette.heroForeground)
                    .frame(width: 36, height: 36)
                    .background(Color(hex: 0x30614C), in: .rect(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text("LifeLoop").font(.system(size: 23, weight: .medium, design: .serif))
                    .tracking(-0.65).foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, 7)
            .padding(.bottom, 28)
            ForEach(Page.allCases.filter { $0 != .settings }) { destination in navigation(destination) }
            Spacer()
            navigation(.settings)
            Divider().overlay(Palette.border).padding(.vertical, 14)
            HStack(spacing: 8) {
                IconTile(icon: store.preferences.sound.icon, size: 28)
                Button { page = .focus } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.preferences.sound.rawValue)
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                        Text(store.audio.isPlaying ? "Playing" : "Ambient audio")
                            .font(.system(size: 9)).foregroundStyle(Palette.muted)
                    }
                }
                .buttonStyle(.plain)
                .help("Open soundscapes")
                Spacer(minLength: 0)
                Button { store.audio.toggle(store.preferences) } label: {
                    Image(systemName: store.audio.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(width: 24, height: 27)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(store.audio.isPlaying ? "Pause ambient audio" : "Play ambient audio")
                .accessibilityLabel(store.audio.isPlaying ? "Pause ambient audio" : "Play ambient audio")
            }
            .padding(.horizontal, 2)
        }
        .padding(.horizontal, 14)
        .padding(.top, 22)
        .padding(.bottom, 16)
        .frame(width: 183)
        .background(Palette.sidebar)
    }

    private func navigation(_ destination: Page) -> some View {
        let active = destination == page
        return Button { page = destination } label: {
            HStack(spacing: 10) {
                Image(systemName: destination.icon)
                    .font(.system(size: 14, weight: .medium)).frame(width: 18)
                Text(destination.rawValue).font(.system(size: 13, weight: active ? .semibold : .medium))
                Spacer()
            }
            .foregroundStyle(active ? Palette.accent : Palette.muted)
            .padding(.horizontal, 9)
            .frame(height: 36)
            .background(active ? Palette.soft : .clear, in: .rect(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .padding(.bottom, 3)
    }
}
