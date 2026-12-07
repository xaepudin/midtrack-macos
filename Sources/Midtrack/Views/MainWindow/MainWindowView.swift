import AppKit
import MidtrackKit
import SwiftUI

/// Primary macOS window using native `NavigationSplitView` and a unified toolbar.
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
                .background(Color(nsColor: .windowBackgroundColor))
                .navigationTitle(activeSection.title)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 680, minHeight: 520)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.toggleEnabled()
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(model.enabled ? Color.green : Color.secondary.opacity(0.6))
                            .frame(width: 7, height: 7)
                        Text(model.enabled ? "Running" : "Paused")
                            .font(.callout.weight(.medium))
                    }
                    .padding(.horizontal, 4)
                }
                .help(model.enabled
                      ? "Midtrack is watching for track changes. Click to pause (⌘P)."
                      : "Midtrack is paused. Click to resume (⌘P).")
                .accessibilityLabel(model.enabled ? "Pause Midtrack" : "Resume Midtrack")

                Button {
                    model.jumpNow()
                } label: {
                    Label("Jump Now", systemImage: "forward.end.fill")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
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
    }

    private var sidebar: some View {
        List(selection: sectionBinding) {
            ForEach(MainSection.allCases) { section in
                HStack(spacing: 8) {
                    Image(systemName: section.systemImage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(activeSection == section ? Color.orange : Color.secondary)
                        .frame(width: 18, alignment: .center)
                    Text(section.title)
                        .font(.body)
                }
                .tag(section)
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 170, ideal: 185, max: 220)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch activeSection {
        case .overview:
            OverviewView(model: model, nowPlaying: nowPlaying)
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
