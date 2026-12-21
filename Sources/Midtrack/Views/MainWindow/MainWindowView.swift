import AppKit
import MidtrackKit
import SwiftUI

/// Primary macOS window using native `NavigationSplitView`, unified toolbar,
/// Midtrack Studio palette, and a persistent bottom Now Playing dock.
struct MainWindowView: View {
    @Bindable var model: AppModel
    var nowPlaying: NowPlayingState
    var suppressWelcome = false
    /// Used by off-screen renders to display a specific section without mutating user state.
    var initialSection: MainSection? = nil

    @State private var sectionOverride: MainSection?
    @State private var isSurfaceVisible = false

    private var activeSection: MainSection {
        sectionOverride ?? model.selectedSection
    }

    private var sectionBinding: Binding<MainSection?> {
        Binding(
            get: { activeSection },
            set: { newValue in
                guard let newValue else { return }
                if sectionOverride != nil {
                    sectionOverride = newValue
                } else {
                    model.selectedSection = newValue
                }
            }
        )
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(MidtrackTheme.canvas)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    NowPlayingDockView(model: model, nowPlaying: nowPlaying)
                }
                .navigationTitle(activeSection.title)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 700, minHeight: 560)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.toggleGlobalActive()
                } label: {
                    StatusPillView(
                        text: model.isServiceActive ? "Active" : "Paused",
                        tint: model.isServiceActive ? MidtrackTheme.statusOn : MidtrackTheme.statusOff,
                        background: model.isServiceActive ? MidtrackTheme.statusOnContainer : MidtrackTheme.surfaceHigh,
                        showDot: true
                    )
                }
                .buttonStyle(.plain)
                .help(model.isServiceActive
                      ? "Midtrack is active. Click to pause globally (⌘P)."
                      : "Midtrack is paused. Click to resume (⌘P).")
                .accessibilityLabel(model.isServiceActive ? "Pause Midtrack" : "Resume Midtrack")

                Button {
                    model.openNewLoopEditor()
                } label: {
                    Label("Add Loop", systemImage: "plus.circle")
                }
                .help("Create a new A-B loop rule (⌘L)")

                Button {
                    model.jumpNow()
                } label: {
                    Label(
                        nowPlaying.isLoopingNow ? "Jump to A" : "Jump Now",
                        systemImage: "forward.end.fill"
                    )
                    .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
                .tint(nowPlaying.isLoopingNow ? MidtrackTheme.amber : MidtrackTheme.primary)
                .disabled(!nowPlaying.eligibility.isReady)
                .help(nowPlaying.eligibility.helpText)
            }
        }
        .onAppear {
            if let initialSection, sectionOverride == nil {
                sectionOverride = initialSection
            }
            if !isSurfaceVisible {
                isSurfaceVisible = true
                DockVisibility.showForWindow()
                model.uiAppeared()
            }
            NSApp.activate(ignoringOtherApps: true)
            model.refreshPlayers()
            if !suppressWelcome && !model.hasCompletedOnboarding {
                model.showWelcomeSheet = true
            }
        }
        .onDisappear {
            handleSurfaceClosed()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            guard isSurfaceVisible,
                  let window = notification.object as? NSWindow,
                  window.identifier?.rawValue == DockVisibility.mainWindowID else { return }
            handleSurfaceClosed()
        }
        .sheet(isPresented: $model.showWelcomeSheet) {
            OnboardingView(model: model)
        }
        .sheet(item: $model.editingLoopSheet) { context in
            LoopRuleEditorSheet(model: model, nowPlaying: nowPlaying, context: context)
        }
        .sheet(item: $model.editingPlayerRuleSheet) { item in
            PlayerRuleEditorSheet(model: model, player: item.player)
        }
    }

    private var sidebar: some View {
        List(selection: sectionBinding) {
            ForEach(MainSection.allCases) { section in
                HStack(spacing: 8) {
                    Image(systemName: section.systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(activeSection == section ? MidtrackTheme.primary : MidtrackTheme.onSurfaceVariant)
                        .frame(width: 18, alignment: .center)
                    Text(section.title)
                        .font(.body)
                }
                .badge(badgeCount(for: section))
                .tag(section)
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 175, ideal: 190, max: 225)
    }

    private func badgeCount(for section: MainSection) -> Int {
        switch section {
        case .loops: return model.enabledLoopCount
        default: return 0
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch activeSection {
        case .jump:
            JumpView(model: model)
        case .loops:
            LoopsView(model: model, nowPlaying: nowPlaying)
        case .players:
            PlayersView(model: model)
        case .activity:
            ActivityView(model: model)
        }
    }

    private func handleSurfaceClosed() {
        guard isSurfaceVisible else { return }
        isSurfaceVisible = false
        DockVisibility.hideAfterWindow()
        model.uiDisappeared()
    }
}
