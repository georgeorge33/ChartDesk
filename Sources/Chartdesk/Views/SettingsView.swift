import AppKit
import SwiftUI

struct SettingsView: View {

    /// The tab last looked at, so that Settings opens where it was left.
    @AppStorage("settingsTab") private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            // Each tab its own height, which the window takes on as the tab changes: General
            // has the most in it and scrolls, the other two fit what they hold.
            GeneralSettingsView()
                .frame(width: 540, height: 620)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag("general")
            ViewingSettingsView()
                .frame(width: 540, height: 400)
                .tabItem { Label("Viewing", systemImage: "eye") }
                .tag("viewing")
            MarkupSettingsView()
                .frame(width: 540, height: 500)
                .tabItem { Label("Markup", systemImage: "pencil.tip.crop.circle") }
                .tag("markup")
        }
        .onAppear {
            // In a debug build, the tab `CHARTDESK_SETTINGS_TAB` names, so that a test copy's
            // Settings can be looked at on any tab without a click.
            #if DEBUG
            if let named = ProcessInfo.processInfo.environment["CHARTDESK_SETTINGS_TAB"] {
                tab = named
            }
            #endif
        }
    }
}

private struct GeneralSettingsView: View {

    @EnvironmentObject private var library: ChartLibrary
    @EnvironmentObject private var browser: BrowserState
    @EnvironmentObject private var updater: UpdateController
    @EnvironmentObject private var importer: ImportController
    @EnvironmentObject private var navdata: NavDataStore
    @EnvironmentObject private var flight: FlightPlanStore

    /// The whole folder's size, as Finder would put it: nil while it is being counted.
    @State private var folderSize: String?
    @State private var confirmingResetCategories = false
    @State private var confirmingClearPins = false

    var body: some View {
        Form {
            Section("Chart Library") {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(library.hasLibrary ? library.folderPath : "No folder chosen yet")
                            .font(.ng(.callout))
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .foregroundStyle(library.hasLibrary ? Color.primary : Color.secondary)
                            .help(library.folderPath)
                            .textSelection(.enabled)
                        Text("\(library.chartCount) charts · \(library.airports.count) airports")
                            .font(.ngSmall)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                // Counted when Settings opens and again after every rescan, off the main
                // thread: a big library is tens of thousands of files.
                .task(id: library.scanID) {
                    guard let root = library.rootURL else { return }
                    folderSize = nil
                    let bytes = await Task.detached(priority: .utility) {
                        ChartLibrary.size(of: root)
                    }.value
                    folderSize = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                }

                if library.hasLibrary {
                    LabeledContent("Size on Disk") {
                        if let size = folderSize {
                            Text(size)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .help("Everything in the folder, as Finder counts it")
                }

                HStack {
                    Button("Choose Folder…") { library.chooseFolder() }
                    Spacer()
                    if library.isScanning {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Button("Rescan") { library.rescan() }
                        .disabled(!library.hasLibrary || library.isScanning)
                }
            }

            Section {
                HStack(spacing: 8) {
                    if let cycle = navdata.installed {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Cycle \(cycle.stamp)")
                                .font(.ng(.callout))
                            Text(cycle.span
                                 + (navdata.isCurrent ? " · current" : " · out of date"))
                                .font(.ngSmall)
                                .foregroundStyle(navdata.isCurrent ? .secondary : Color.ngCaution)
                        }
                    } else {
                        Text("Not installed")
                            .font(.ng(.callout))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    if navdata.isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Button(navdata.installed == nil ? "Download" : "Check Now") {
                        navdata.update()
                    }
                    .disabled(navdata.isWorking)
                }

                if let status = navdata.status {
                    Text(status)
                        .font(.ngSmall)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }

                Toggle("Fetch the current cycle on launch", isOn: $navdata.updateOnLaunch)
            } header: {
                Text("Navigation Data")
            } footer: {
                Text("Altitude restrictions for US SIDs and STARs, from the FAA's CIFP, "
                     + "reissued every 28 days.")
                    .font(.ngSmall)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("Startup") {
                Toggle("Reopen the last chart on launch", isOn: $browser.restoreLastChart)
                Toggle(isOn: $updater.checkOnLaunch) {
                    Text("Install updates on launch")
                    Text("Installs a newer release when Chartdesk opens, then reopens on it. "
                         + "Uses the GitHub CLI.")
                        .font(.ngSmall)
                }
                Toggle(isOn: $importer.importOnLaunch) {
                    Text("File charts waiting in Downloads")
                    Text("Charts saved as KMKE/AGC.png or KMKE AGC.png move into the matching "
                         + "airport folder. One you already have is replaced, and the old copy "
                         + "goes to the Trash.")
                        .font(.ngSmall)
                }
            }

            Section("SimBrief") {
                TextField("Username", text: $flight.account, prompt: Text("Username or pilot ID"))
                    .autocorrectionDisabled()
                    .onSubmit { if flight.hasAccount { flight.refresh() } }
                HStack {
                    Toggle("Load the latest flight on launch", isOn: $flight.fetchOnLaunch)
                    Spacer()
                    if flight.isFetching {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Button("Load Now") { flight.refresh() }
                        .disabled(!flight.hasAccount || flight.isFetching)
                }
                if let problem = flight.problem {
                    Text(problem)
                        .font(.ngSmall)
                        .foregroundStyle(Color.ngCaution)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                } else if let plan = flight.plan {
                    HStack {
                        Text("\(plan.title) · \(plan.airfields.count) airports")
                            .font(.ngSmall)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear Flight") { flight.clear() }
                    }
                } else {
                    Text("Your flight's airports appear at the top of the sidebar. Nothing is written to your chart folder.")
                        .font(.ngSmall)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Toolbar") {
                HStack {
                    Text("Add, remove or rearrange the buttons above the chart.")
                        .font(.ng(.callout))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Customize…") { ToolbarCustomization.present() }
                }
            }

            Section("Stored Corrections") {
                HStack {
                    Text("\(library.categoryOverrides.count) charts moved by hand · \(library.pinnedIDs.count) pinned")
                        .font(.ng(.callout))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                // Neither can be taken back from here, so each says what it is about to
                // throw away before it does.
                HStack {
                    Button("Reset Categories…") { confirmingResetCategories = true }
                        .disabled(library.categoryOverrides.isEmpty)
                        .confirmationDialog("Reset all categories?",
                                            isPresented: $confirmingResetCategories,
                                            titleVisibility: .visible) {
                            Button("Reset Categories", role: .destructive) {
                                library.clearCategoryOverrides()
                            }
                            Button("Cancel", role: .cancel) { }
                        } message: {
                            Text(resetCategoriesMessage)
                        }
                    Button("Clear Pins…") { confirmingClearPins = true }
                        .disabled(library.pinnedIDs.isEmpty)
                        .confirmationDialog("Clear all pins?",
                                            isPresented: $confirmingClearPins,
                                            titleVisibility: .visible) {
                            Button("Clear Pins", role: .destructive) { library.clearPins() }
                            Button("Cancel", role: .cancel) { }
                        } message: {
                            Text(clearPinsMessage)
                        }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var resetCategoriesMessage: String {
        let count = library.categoryOverrides.count
        let moved = count == 1
            ? "1 chart moved by hand will go back to the category Chartdesk put it in."
            : "\(count) charts moved by hand will go back to the categories Chartdesk put them in."
        return moved + " This can't be undone."
    }

    private var clearPinsMessage: String {
        let count = library.pinnedIDs.count
        return "\(count) \(count == 1 ? "chart" : "charts") will be unpinned. This can't be undone."
    }
}

private struct ViewingSettingsView: View {

    @EnvironmentObject private var browser: BrowserState
    @Bindable private var typeface = Typeface.shared

    var body: some View {
        Form {
            Section("Opening a Chart") {
                Toggle("Zoom to fit the window", isOn: $browser.zoomToFitOnOpen)
            }

            Section("Canvas") {
                Picker("Background behind charts", selection: $browser.canvasBackground) {
                    ForEach(CanvasBackground.allCases) { background in
                        Text(background.displayName).tag(background)
                    }
                }
                Text("Chart Navy matches the rest of the app.")
                    .font(.ngSmall)
                    .foregroundStyle(.secondary)
            }

            Section("Typeface") {
                Toggle(isOn: $typeface.usesB612Mono) {
                    Text("Use B612 Mono")
                    Text(Typeface.isInstalled
                         ? "Airbus's cockpit typeface, in its monospaced cut, so a briefing or "
                           + "a METAR keeps its columns. Menus and window titles stay in the "
                           + "system font."
                         : "B612 Mono is missing from this copy of Chartdesk.")
                        .font(.ngSmall)
                }
                .disabled(!Typeface.isInstalled)
                // In B612 Mono whichever is on, so it can be seen before it is chosen.
                Text("KBOS  ILS RWY 22L  110.30  FL370  M0.78")
                    .font(.custom(Typeface.regular, fixedSize: 13 * Typeface.scale))
                    .foregroundStyle(Color.ngAccentText)
            }
        }
        .formStyle(.grouped)
    }
}

private struct MarkupSettingsView: View {

    @EnvironmentObject private var annotations: AnnotationStore
    @State private var confirmingClearAll = false

    var body: some View {
        Form {
            Section("New Marks") {
                Picker("Tool", selection: $annotations.tool) {
                    ForEach(AnnotationTool.drawing) { tool in
                        Text(tool.displayName).tag(tool)
                    }
                }
                Picker("Colour", selection: $annotations.color) {
                    ForEach(AnnotationColor.allCases) { color in
                        Text(color.displayName).tag(color)
                    }
                }
                Picker("Weight", selection: $annotations.width) {
                    ForEach(AnnotationWidth.allCases) { width in
                        Text(width.displayName).tag(width)
                    }
                }
                Text("A weight is a share of the chart's width, so it looks the same on any plate.")
                    .font(.ngSmall)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Showing Marks") {
                Toggle(isOn: $annotations.showMarks) {
                    Text("Draw marks over charts")
                    Text("Also in copies, exports and printouts. Turning this off deletes nothing.")
                        .font(.ngSmall)
                }
            }

            Section("Stored Marks") {
                HStack {
                    Text(summary)
                        .font(.ng(.callout))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reveal in Finder", action: revealMarksFile)
                        .help("Show annotations.json, where your marks are kept, in Finder")
                }
                HStack {
                    // Every chart's marks at once, and nothing in Settings to bring them back.
                    Button("Clear All Marks…") { confirmingClearAll = true }
                        .disabled(annotations.totalCount == 0)
                        .confirmationDialog("Clear all marks?",
                                            isPresented: $confirmingClearAll,
                                            titleVisibility: .visible) {
                            Button("Clear All Marks", role: .destructive) { annotations.clearAll() }
                            Button("Cancel", role: .cancel) { }
                        } message: {
                            Text("\(counted) will be deleted. This can't be undone.")
                        }
                    Spacer()
                }
                Text("Your chart files are never written to.")
                    .font(.ngSmall)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }

    private var summary: String {
        annotations.totalCount > 0 ? counted : "No marks yet"
    }

    /// How many marks there are and on how many charts: "42 marks on 7 charts".
    private var counted: String {
        let total = annotations.totalCount
        let charts = annotations.chartCount
        return "\(total) \(total == 1 ? "mark" : "marks") on \(charts) \(charts == 1 ? "chart" : "charts")"
    }

    /// The file every mark is kept in, where `AnnotationFileStore` writes it — or, before the
    /// first mark has been saved, the folder it is going to be written to.
    private func revealMarksFile() {
        guard let folder = FileManager.default.urls(for: .applicationSupportDirectory,
                                                    in: .userDomainMask).first?
            .appendingPathComponent("Chartdesk", isDirectory: true) else { return }
        let file = folder.appendingPathComponent("annotations.json")
        let shown = FileManager.default.fileExists(atPath: file.path) ? file : folder
        NSWorkspace.shared.activateFileViewerSelecting([shown])
    }
}
