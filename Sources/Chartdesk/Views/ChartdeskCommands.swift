import AppKit
import SwiftUI

/// Opens AppKit's own toolbar customisation sheet for the chart window. SwiftUI builds the
/// palette from the identified items in `ChartDetailView`; there is no API to present it, so
/// the window is asked directly.
///
/// For Settings' own Customize button. The View menu has the system's Customize Toolbar…, which
/// `ToolbarCommands` puts there.
enum ToolbarCustomization {
    static func present() {
        let candidates = [NSApp.keyWindow, NSApp.mainWindow].compactMap { $0 } + NSApp.windows
        for window in candidates {
            guard let toolbar = window.toolbar, toolbar.allowsUserCustomization else { continue }
            window.makeKeyAndOrderFront(nil)
            toolbar.runCustomizationPalette(nil)
            return
        }
        NSSound.beep()
    }
}

struct ChartdeskCommands: Commands {

    @ObservedObject var library: ChartLibrary
    @ObservedObject var browser: BrowserState
    @ObservedObject var viewer: ChartViewerController
    @ObservedObject var updater: UpdateController
    @ObservedObject var marks: AnnotationStore
    @ObservedObject var flight: FlightPlanStore
    @ObservedObject var importer: ImportController

    /// The chart on screen, if there is one. The list keeps its selection while the route map or
    /// the briefing fills the window, and a command that acted on it then would be acting on a
    /// chart you cannot see — so as far as the menus are concerned there is none.
    private var chart: Chart? {
        guard browser.showsChart else { return nil }
        return library.chart(id: browser.selectedChartID)
    }

    /// The route map takes Zoom In, Zoom Out and Zoom to Fit while it is the one showing.
    private var mapIsShowing: Bool {
        browser.sidebarSelection == .map
    }

    /// Something on screen to zoom: a chart, or the map. Not the briefing.
    private var canZoom: Bool {
        chart != nil || mapIsShowing
    }

    /// What the chart list shows, in its order.
    private var currentList: [Chart] {
        ChartListing.charts(library: library, browser: browser, flight: flight)
    }

    var body: some Commands {

        // In the sidebar's order, and each only when the sidebar has a row for it.
        CommandGroup(after: .sidebar) {
            Divider()

            Button("Pinned Charts") {
                browser.sidebarSelection = .pinned
            }
            .disabled(library.pinnedCharts.isEmpty)

            Button("Briefing") {
                browser.sidebarSelection = .briefing
            }
            .disabled(flight.plan == nil)

            Button("Route Map") {
                browser.sidebarSelection = .map
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
        }

        // With Settings rather than under About, which keeps a group to itself.
        CommandGroup(after: .appSettings) {
            Button("Check for Updates…") {
                updater.check(manual: true)
            }
            .disabled(updater.isWorking)
        }

        // File
        CommandGroup(replacing: .newItem) {
            Button("Open Charts Folder…") {
                library.chooseFolder()
            }
            .keyboardShortcut("o", modifiers: .command)

            Button("Rescan Library") {
                library.rescan()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!library.hasLibrary)

            Button("File Downloaded Charts…") {
                guard let root = library.rootURL else { return }
                importer.checkNow(libraryRoot: root) { library.rescan() }
            }
            .disabled(!library.hasLibrary)

            Divider()

            Button("Load SimBrief Flight") {
                flight.refresh()
            }
            .keyboardShortcut("b", modifiers: [.command, .shift])
            .disabled(flight.isFetching || !flight.hasAccount)

            Button("Clear Flight") {
                flight.clear()
            }
            .disabled(flight.plan == nil)
        }

        CommandGroup(after: .newItem) {
            Divider()

            Button("Reveal Chart in Finder") {
                if let chart = chart { ChartActions.reveal(chart) }
            }
            .disabled(chart == nil)

            Button("Open Chart in Preview") {
                if let chart = chart { ChartActions.openExternally(chart) }
            }
            .disabled(chart == nil)

            Button("Export Chart as PNG…") {
                if let chart = chart { ChartActions.exportPNG(chart, state: browser, marks: marks) }
            }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(chart == nil)
        }

        CommandGroup(replacing: .printItem) {
            Button {
                if let chart = chart { ChartActions.printChart(chart, state: browser, marks: marks) }
            } label: {
                Label("Print Chart…", systemImage: "printer")
            }
            .keyboardShortcut("p", modifiers: .command)
            .disabled(chart == nil)
        }

        // Edit. Typing comes first: a text field with something to take back gets it, which is
        // every field in the app and the one a text mark is typed into. Failing that, the marks
        // on the chart on screen, the only other undoable thing in Chartdesk. Never disabled,
        // because whether the field can undo is not something these menus are told; when
        // neither can, the command does nothing.
        CommandGroup(replacing: .undoRedo) {
            Button {
                undo()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
            .keyboardShortcut("z", modifiers: .command)

            Button {
                redo()
            } label: {
                Label("Redo", systemImage: "arrow.uturn.forward")
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }

        // View. The symbols are the toolbar's, so a command and its button look alike.
        CommandGroup(after: .toolbar) {
            Divider()

            Button {
                if mapIsShowing { browser.sendToMap(.zoomIn) } else { viewer.zoomIn() }
            } label: {
                Label("Zoom In", systemImage: "plus.magnifyingglass")
            }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(!canZoom)

            Button {
                if mapIsShowing { browser.sendToMap(.zoomOut) } else { viewer.zoomOut() }
            } label: {
                Label("Zoom Out", systemImage: "minus.magnifyingglass")
            }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(!canZoom)

            Button {
                if mapIsShowing { browser.sendToMap(.fit) } else { viewer.zoomToFit() }
            } label: {
                Label("Zoom to Fit", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(!canZoom)

            Button {
                viewer.actualSize()
            } label: {
                Label("Actual Size", systemImage: "1.magnifyingglass")
            }
            .keyboardShortcut("9", modifiers: .command)
            .disabled(chart == nil)

            Divider()

            Button {
                browser.rotateRight()
            } label: {
                Label("Rotate Right", systemImage: "rotate.right")
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(chart == nil)

            Button {
                browser.rotateLeft()
            } label: {
                Label("Rotate Left", systemImage: "rotate.left")
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            .disabled(chart == nil)

            Button {
                browser.resetRotation()
            } label: {
                Label("Reset Rotation", systemImage: "arrow.counterclockwise")
            }
            .disabled(chart == nil || browser.rotation == 0)
        }

        WindowCommands()

        // Chart
        CommandMenu("Chart") {
            Button("Previous Chart") { step(-1) }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(currentList.isEmpty)

            Button("Next Chart") { step(1) }
                .keyboardShortcut(.downArrow, modifiers: .command)
                .disabled(currentList.isEmpty)

            Divider()

            ForEach(ChartCategory.displayOrder) { category in
                Button("\(category.displayName) Charts") {
                    browser.category = category
                }
                .keyboardShortcut(shortcutKey(for: category), modifiers: .command)
                .disabled(browser.sidebarSelection?.airportCode == nil)
            }

            Divider()

            Button(isPinned ? "Unpin Chart" : "Pin Chart") {
                if let chart = chart { library.togglePin(chart) }
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(chart == nil)

            Button("Copy Chart Image") {
                if let chart = chart { ChartActions.copyToPasteboard(chart, state: browser, marks: marks) }
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(chart == nil)

            // A submenu ticked at the category the chart is in now.
            Picker("Move to Category", selection: Binding<ChartCategory?>(
                get: { chart?.category },
                set: { picked in
                    if let category = picked, let current = chart {
                        library.setCategory(category, for: current)
                    }
                })) {
                ForEach(ChartCategory.displayOrder) { category in
                    Text(category.displayName).tag(Optional(category))
                }
            }
            .pickerStyle(.menu)
            .disabled(chart == nil)

            Divider()

            Button("Search Airports") {
                NotificationCenter.default.post(name: .focusAirportSearch, object: nil)
            }
            .keyboardShortcut("f", modifiers: .command)

            Button("Filter Charts") {
                NotificationCenter.default.post(name: .focusChartSearch, object: nil)
            }
            .keyboardShortcut("f", modifiers: [.command, .option])
        }

        // Markup
        CommandMenu("Markup") {
            Button(marks.isAnnotating ? "Stop Annotating" : "Annotate Chart") {
                marks.isAnnotating.toggle()
            }
            .keyboardShortcut("a", modifiers: [.command, .shift])
            .disabled(chart == nil)

            Divider()

            // Ticked at the tool in hand. Choosing one, ticked or not, starts annotating with it.
            ForEach(Array(AnnotationTool.allCases.enumerated()), id: \.element) { index, tool in
                Toggle(tool.displayName, isOn: Binding(
                    get: { marks.tool == tool },
                    set: { _ in
                        marks.tool = tool
                        marks.isAnnotating = true
                    }))
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .control)
                .disabled(chart == nil)
            }

            Divider()

            // No Hide Marks here: it shared ⇧⌘M with Route Map, which comes first in the menu
            // bar and so always took the key. Settings and the toolbar's eye still hide them.
            Button("Clear Marks on This Chart") {
                marks.clear(chart?.id)
            }
            .disabled(!marks.hasMarks(for: chart?.id))
        }

    }

    // MARK: - Undo

    /// The field editor of the text field being typed in, if one is. Every text field in a
    /// window shares one, so this is the one place to ask about typing.
    private var fieldEditor: NSTextView? {
        NSApp.keyWindow?.firstResponder as? NSTextView
    }

    /// While a field is being typed in, ⌘Z is about the typing and nothing else: with nothing
    /// left to undo there it does nothing, rather than reaching past the field for a mark.
    private func undo() {
        if let editor = fieldEditor {
            if let typing = editor.undoManager, typing.canUndo { typing.undo() }
            return
        }
        marks.undo(chart?.id)
    }

    private func redo() {
        if let editor = fieldEditor {
            if let typing = editor.undoManager, typing.canRedo { typing.redo() }
            return
        }
        marks.redo(chart?.id)
    }

    // MARK: - Helpers

    private var isPinned: Bool {
        guard let chart = chart else { return false }
        return library.isPinned(chart)
    }

    private func shortcutKey(for category: ChartCategory) -> KeyEquivalent {
        KeyEquivalent(Character("\(category.sortIndex + 1)"))
    }

    private func step(_ delta: Int) {
        if let next = ChartListing.step(delta, in: currentList, from: browser.selectedChartID) {
            browser.selectedChartID = next
        }
    }
}


/// The Window menu's own additions, and the Help menu's removal.
///
/// Their own type rather than two more entries in `ChartdeskCommands`, which had eleven and
/// is allowed ten: a commands builder has the same arity limit a view builder does, and the
/// same fix. Nothing here needs any of the app's state — the Debug items post a
/// notification and the window opens itself — so this costs nothing to lift out.
private struct WindowCommands: Commands {

    var body: some Commands {
        // Both of these are for looking at the app rather than at a chart, which is what
        // makes them a submenu of their own rather than four more lines of the View menu.
        CommandGroup(after: .windowArrangement) {
            Menu("Debug") {
                Button("Performance") {
                    NotificationCenter.default.post(name: .showPerformance, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.command, .option])

                Button("Airport Layouts") {
                    NotificationCenter.default.post(name: .showAirportLayouts, object: nil)
                }
                .keyboardShortcut("l", modifiers: [.command, .option])
            }
        }

        CommandGroup(replacing: .help) { }
    }
}
