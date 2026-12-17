import AppKit
import Combine
import SwiftUI

// MARK: - Render model

/// Loads the image for whatever the viewer is showing, off the main thread.
final class ChartRenderModel: ObservableObject {

    @Published var image: NSImage?
    @Published var isLoading = false
    @Published var errorText: String?

    private var currentKey = ""
    private var generation = 0

    func request(chart: Chart?, key: String, rotation: Int) {
        guard key != currentKey else { return }
        currentKey = key
        generation += 1
        let token = generation

        guard let chart = chart else {
            image = nil
            errorText = nil
            isLoading = false
            return
        }

        // The previous image stays on screen until the new one is ready, which keeps
        // rotations from flashing.
        image = nil
        errorText = nil
        isLoading = true

        let url = chart.url
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = ChartImageStore.shared.image(url: url,
                                                      rotation: rotation)
            DispatchQueue.main.async {
                guard let self = self, token == self.generation else { return }
                self.isLoading = false
                switch result {
                case .success(let loaded):
                    self.image = loaded
                    self.errorText = nil
                case .failure(let error):
                    self.image = nil
                    self.errorText = error.message
                }
            }
        }
    }
}

// MARK: - Detail view

struct ChartDetailView: View {

    @EnvironmentObject private var library: ChartLibrary
    @EnvironmentObject private var browser: BrowserState
    @EnvironmentObject private var viewer: ChartViewerController
    @EnvironmentObject private var annotations: AnnotationStore
    @EnvironmentObject private var flight: FlightPlanStore
    @StateObject private var model = ChartRenderModel()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var chart: Chart? {
        library.chart(id: browser.selectedChartID)
    }

    /// The loaded flight, under the route map's and the briefing's title, the way the sidebar
    /// heads it: "BAW117 · EGLL → KJFK", or the city pair alone for a plan with no number.
    private var flightSubtitle: String {
        guard let plan = flight.plan else { return "" }
        if plan.pair.isEmpty || plan.title == plan.pair { return plan.title }
        return "\(plan.title) · \(plan.pair)"
    }

    /// The window's title with no chart open: the airport the list is showing, or Pinned Charts.
    /// Never the app's own name, which is not a window's title.
    private var placeholderTitle: String {
        if browser.sidebarSelection == .pinned { return "Pinned Charts" }
        guard let code = browser.sidebarSelection?.airportCode else { return "" }
        // As the sidebar names it, which is Unsorted rather than ZZZZ for the files with no code.
        return library.airport(code: code)?.displayTitle ?? code
    }

    /// The annotation palette rises from the bottom edge, or with Reduce Motion on, fades in.
    private var paletteTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    private var renderKey: String {
        browser.renderKey(for: chart)
    }

    private var subtitle: String {
        guard let chart = chart else { return "" }
        var parts: [String] = []
        if !chart.airportCode.isEmpty && chart.airportCode != Airport.unsortedCode {
            parts.append(chart.airportCode)
        }
        parts.append(chart.category.displayName)
        if let runway = chart.runway { parts.append("RWY \(runway)") }
        if browser.rotation != 0 { parts.append("\(browser.rotation)°") }

        let marks = annotations.count(for: chart.id)
        if marks > 0 { parts.append(marks == 1 ? "1 mark" : "\(marks) marks") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        // The map is a selection rather than a window, so this pane is where it draws.
        if browser.sidebarSelection == .map {
            RouteMapView()
                .navigationTitle("Route Map")
                .navigationSubtitle(flightSubtitle)
        } else if browser.sidebarSelection == .briefing {
            BriefingView()
                .navigationTitle("Briefing")
                .navigationSubtitle(flightSubtitle)
        } else {
            chartBody
        }
    }

    private var chartBody: some View {
        ZStack {
            if let chart = chart {
                ChartCanvas(image: model.image,
                            resetKey: browser.resetKey(for: chart),
                            background: browser.canvasColor,
                            fitOnOpen: browser.zoomToFitOnOpen,
                            controller: viewer,
                            annotations: annotations.visibleMarks(for: chart.id),
                            chartKey: chart.id,
                            rotation: browser.rotation,
                            isAnnotating: annotations.isAnnotating,
                            tool: annotations.tool,
                            color: annotations.color,
                            width: annotations.width,
                            onDraw: { mark in annotations.add(mark, to: chart.id) },
                            onErase: { identifier in annotations.remove(identifier, from: chart.id) })

                if let errorText = model.errorText {
                    errorOverlay(errorText)
                } else if model.isLoading {
                    loadingOverlay
                }
            } else {
                NoChartSelectedView(canvas: browser.canvasBackground)
            }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                if annotations.isAnnotating, chart != nil {
                    AnnotationPalette(chartID: chart?.id)
                        .transition(paletteTransition)
                }
            }
            .padding(.bottom, 20)
        }
        .animation(.easeOut(duration: 0.16), value: annotations.isAnnotating)
        .navigationTitle(chart?.title ?? placeholderTitle)
        .navigationSubtitle(subtitle)
        .toolbar(id: "chart", content: toolbarContent)
        .toolbarBackground(Color.ngWindow, for: .windowToolbar)
        .onAppear { refresh() }
        .onChange(of: renderKey) { refresh() }
    }

    private func refresh() {
        model.request(chart: chart,
                      key: renderKey,
                      rotation: browser.rotation)
    }

    // MARK: Overlays

    private var loadingOverlay: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .controlSize(.small)
            .padding(10)
            .background(Color.ngPanelRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(radius: 6, y: 2)
    }

    private func errorOverlay(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(message)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            if let chart = chart {
                Button("Reveal in Finder") { ChartActions.reveal(chart) }
            }
        }
        .padding(24)
        .background(Color.ngPanelRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: Toolbar

    /// Every button is its own identified item, so the whole bar can be rearranged or pared
    /// back from View ▸ Customize Toolbar…. `showsByDefault: false` items start out in the
    /// customisation sheet rather than on the bar.
    ///
    /// Split across three builders because `ToolbarContentBuilder` takes at most ten children.
    ///
    /// macOS draws a run of items as one glass group, so a fixed space between the runs makes
    /// three of them: marking up, the view, and the file.
    @ToolbarContentBuilder
    private func toolbarContent() -> some CustomizableToolbarContent {
        markupItems()
        ToolbarSpacer(.fixed, placement: .primaryAction)
        viewItems()
        ToolbarSpacer(.fixed, placement: .primaryAction)
        fileItems()
    }

    /// Pinning and everything to do with marking a plate up.
    @ToolbarContentBuilder
    private func markupItems() -> some CustomizableToolbarContent {

        ToolbarItem(id: "pin", placement: .primaryAction) {
            Button {
                if let chart = chart { library.togglePin(chart) }
            } label: {
                Label(isPinned ? "Unpin Chart" : "Pin Chart",
                      systemImage: isPinned ? "star.fill" : "star")
            }
            .disabled(chart == nil)
            .help(isPinned ? "Remove from pinned charts" : "Pin this chart")
        }

        ToolbarItem(id: "annotate", placement: .primaryAction) {
            // The system's own on state says it is switched on, rather than a filled glyph.
            Toggle(isOn: $annotations.isAnnotating) {
                Label("Annotate", systemImage: "pencil.tip.crop.circle")
            }
            .toggleStyle(.button)
            // Switched on, the glyph is drawn in the tint, where the navy fails as a foreground.
            .tint(Color.ngAccentText)
            .disabled(chart == nil)
            .help(annotations.isAnnotating ? "Stop drawing on this chart" : "Draw on this chart")
        }

        ToolbarItem(id: "marks.visible", placement: .primaryAction, showsByDefault: false) {
            Button {
                annotations.showMarks.toggle()
            } label: {
                Label(annotations.showMarks ? "Hide Marks" : "Show Marks",
                      systemImage: annotations.showMarks ? "eye" : "eye.slash")
            }
            .help(annotations.showMarks ? "Hide every mark" : "Show marks again")
        }

        ToolbarItem(id: "marks.undo", placement: .primaryAction, showsByDefault: false) {
            Button {
                annotations.undo(chart?.id)
            } label: {
                Label("Undo Mark", systemImage: "arrow.uturn.backward")
            }
            .disabled(!annotations.canUndo(chart?.id))
            .help("Undo the last mark")
        }

        ToolbarItem(id: "marks.clear", placement: .primaryAction, showsByDefault: false) {
            Button {
                annotations.clear(chart?.id)
            } label: {
                Label("Clear Marks", systemImage: "trash")
            }
            .disabled(!annotations.hasMarks(for: chart?.id))
            .help("Remove every mark on this chart")
        }
    }

    /// Orientation and zoom.
    @ToolbarContentBuilder
    private func viewItems() -> some CustomizableToolbarContent {

        ToolbarItem(id: "rotate.right", placement: .primaryAction) {
            Button {
                browser.rotateRight()
            } label: {
                Label("Rotate Right", systemImage: "rotate.right")
            }
            .disabled(chart == nil)
            .help("Rotate 90° clockwise")
        }

        ToolbarItem(id: "rotate.left", placement: .primaryAction, showsByDefault: false) {
            Button {
                browser.rotateLeft()
            } label: {
                Label("Rotate Left", systemImage: "rotate.left")
            }
            .disabled(chart == nil)
            .help("Rotate 90° anticlockwise")
        }

        ToolbarItem(id: "rotate.reset", placement: .primaryAction, showsByDefault: false) {
            Button {
                browser.resetRotation()
            } label: {
                Label("Reset Rotation", systemImage: "arrow.counterclockwise")
            }
            .disabled(chart == nil || browser.rotation == 0)
            .help("Put the chart back upright")
        }

        ToolbarItem(id: "zoom.out", placement: .primaryAction) {
            Button {
                viewer.zoomOut()
            } label: {
                Label("Zoom Out", systemImage: "minus.magnifyingglass")
            }
            .disabled(chart == nil)
        }

        ToolbarItem(id: "zoom.level", placement: .primaryAction) {
            Text(viewer.zoomPercentText)
                .font(.ng(.body).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 48)
                .help("Current zoom level")
        }
        // A reading rather than a control, so without the glass a button sits on.
        .sharedBackgroundVisibility(.hidden)

        ToolbarItem(id: "zoom.in", placement: .primaryAction) {
            Button {
                viewer.zoomIn()
            } label: {
                Label("Zoom In", systemImage: "plus.magnifyingglass")
            }
            .disabled(chart == nil)
        }

        ToolbarItem(id: "zoom.fit", placement: .primaryAction) {
            Button {
                viewer.zoomToFit()
            } label: {
                Label("Zoom to Fit", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .disabled(chart == nil)
            .help("Fit the whole chart in the window")
        }

        ToolbarItem(id: "zoom.actual", placement: .primaryAction, showsByDefault: false) {
            Button {
                viewer.actualSize()
            } label: {
                Label("Actual Size", systemImage: "1.magnifyingglass")
            }
            .disabled(chart == nil)
            .help("One chart pixel per screen point")
        }
    }

    /// Getting the chart back out of Chartdesk.
    @ToolbarContentBuilder
    private func fileItems() -> some CustomizableToolbarContent {

        ToolbarItem(id: "reveal", placement: .primaryAction, showsByDefault: false) {
            Button {
                if let chart = chart { ChartActions.reveal(chart) }
            } label: {
                Label("Reveal in Finder", systemImage: "folder")
            }
            .disabled(chart == nil)
            .help("Show the file in Finder")
        }

        ToolbarItem(id: "copy", placement: .primaryAction, showsByDefault: false) {
            Button {
                if let chart = chart { ChartActions.copyToPasteboard(chart, state: browser, marks: annotations) }
            } label: {
                Label("Copy Image", systemImage: "document.on.document")
            }
            .disabled(chart == nil)
            .help("Copy the chart as it is shown")
        }

        ToolbarItem(id: "export", placement: .primaryAction, showsByDefault: false) {
            Button {
                if let chart = chart { ChartActions.exportPNG(chart, state: browser, marks: annotations) }
            } label: {
                Label("Export as PNG…", systemImage: "square.and.arrow.up")
            }
            .disabled(chart == nil)
            .help("Save a copy of the chart as it is shown")
        }

        ToolbarItem(id: "print", placement: .primaryAction, showsByDefault: false) {
            Button {
                if let chart = chart { ChartActions.printChart(chart, state: browser, marks: annotations) }
            } label: {
                Label("Print…", systemImage: "printer")
            }
            .disabled(chart == nil)
            .help("Print the chart as it is shown")
        }

        ToolbarItem(id: "actions", placement: .primaryAction) {
            Menu {
                if let chart = chart {
                    Button("Reveal in Finder") { ChartActions.reveal(chart) }
                    Button("Open in Preview") { ChartActions.openExternally(chart) }
                    Divider()
                    Button("Copy Image") { ChartActions.copyToPasteboard(chart, state: browser, marks: annotations) }
                    Button("Export as PNG…") { ChartActions.exportPNG(chart, state: browser, marks: annotations) }
                    Button("Print…") { ChartActions.printChart(chart, state: browser, marks: annotations) }
                    Divider()
                    // A submenu ticked at the category the chart is in now.
                    Picker("Move to Category", selection: Binding(
                        get: { chart.category },
                        set: { library.setCategory($0, for: chart) })) {
                        ForEach(ChartCategory.displayOrder) { category in
                            Text(category.displayName).tag(category)
                        }
                    }
                    .pickerStyle(.menu)
                }
            } label: {
                Label("Chart Actions", systemImage: "ellipsis")
            }
            .disabled(chart == nil)
            .help("More chart actions")
        }
    }

    private var isPinned: Bool {
        guard let chart = chart else { return false }
        return library.isPinned(chart)
    }
}

// MARK: - Placeholder

private struct NoChartSelectedView: View {

    let canvas: CanvasBackground

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No Chart Selected")
                .font(.ng(.title3))
            Text("Pick an airport, then choose a chart from the list.")
                .font(.ng(.callout))
                .foregroundStyle(.secondary)
        }
        // In the canvas's own appearance. The app's dark label colours measure about 1.1:1 on
        // the Light Grey canvas; drawn as light there, they read as they do on the other two.
        .environment(\.colorScheme, canvas == .light ? .light : .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: canvas.color))
    }
}
