import AppKit
import SwiftUI

struct SidebarView: View {

    @EnvironmentObject private var library: ChartLibrary
    @EnvironmentObject private var browser: BrowserState
    @EnvironmentObject private var flight: FlightPlanStore
    @EnvironmentObject private var importer: ImportController

    private var trimmedQuery: String {
        browser.airportQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredAirports: [Airport] {
        guard !trimmedQuery.isEmpty else { return library.airports }
        // Folded once here rather than per airport.
        let query = SearchKey.fold(trimmedQuery)
        return library.airports.filter { $0.matches(foldedQuery: query) }
    }

    /// The airports this flight needs, straight from the SimBrief plan. A section rather than
    /// a folder on disk: Chartdesk never writes to your chart library, and copying files about
    /// would mean cleaning them up again every time the flight changed.
    @ViewBuilder
    private var flightSection: some View {
        Section {
            if let problem = flight.problem {
                Text(problem)
                    .font(.ngSmall)
                    .foregroundStyle(Color.ngCaution)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let plan = flight.plan {
                ForEach(plan.airfields) { field in
                    flightRow(field)
                }
            }
        } header: {
            // Two points between the words and the first target, whose glyph sits a few points
            // inside it: a spacer cost twelve, and with the 20-point targets that cut the
            // aircraft type short.
            HStack(spacing: 2) {
                HStack(spacing: 6) {
                    Text(flight.plan?.title ?? "Flight")
                        .lineLimit(1)
                    if let subtitle = flight.plan?.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .ngTypeface(.subheadline, weight: .semibold)
                .frame(maxWidth: .infinity, alignment: .leading)

                // Each a 20-point target round its glyph, side by side with no gap between the
                // targets, so the glyphs sit about as close as they did before they had them.
                HStack(spacing: 0) {
                    // Next to the section it removes, rather than only in Settings: this is
                    // where you are when you decide you are done with a flight.
                    Button {
                        flight.clear()
                    } label: {
                        Image(systemName: "xmark")
                            .frame(minWidth: 20, minHeight: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Clear Flight")
                    .help("Clear this flight and remove the section")

                    if flight.isFetching {
                        // The same width as the button it stands in for, so nothing shifts.
                        ProgressView().progressViewStyle(.circular).controlSize(.mini)
                            .frame(minWidth: 20, minHeight: 20)
                    } else {
                        Button {
                            flight.refresh()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .frame(minWidth: 20, minHeight: 20)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.ngAccentText)
                        .accessibilityLabel("Load SimBrief Flight")
                        .help("Fetch the latest flight from SimBrief")
                    }
                }
            }
            // Eight points, measured: a section header sits on the list's own inset while the
            // footer is a plain row, so this button and the rescan below it were not in the
            // same column. Both are 20-point targets with the glyph centred, so they still are.
            .padding(.trailing, 8)
        }
    }

    /// Where the flight section was, once it has been cleared. Without this, getting a flight
    /// back means remembering that ⇧⌘B exists. Only shown when there is an account to fetch
    /// from, so it costs nothing to anyone who does not use SimBrief.
    private var loadFlightSection: some View {
        Section {
            Button {
                flight.refresh()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "airplane.departure")
                        .foregroundStyle(Color.ngAccentText)
                    Text(flight.isFetching ? "Loading Flight…" : "Load SimBrief Flight")
                        .ngTypeface()
                    Spacer(minLength: 0)
                    if flight.isFetching {
                        ProgressView().progressViewStyle(.circular).controlSize(.mini)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(flight.isFetching)
            .help("Fetch your latest flight from SimBrief")
        }
    }

    /// Airports you don't have charts for are listed but not selectable. Finding that out on
    /// the ground is the point — it is the same check you would otherwise do from memory.
    @ViewBuilder
    private func flightRow(_ field: FlightPlan.Airfield) -> some View {
        if let airport = library.airport(code: field.icao) {
            // Only worth saying for an airport you actually hold charts for: one that is
            // missing entirely says so already, and both at once is just noise.
            let planned = field.runway ?? ""
            FlightAirportRow(field: field,
                             chartCount: airport.charts.count,
                             name: airport.name,
                             hasRunwayChart: library.hasChart(serving: planned, at: field.icao))
                .tag(SidebarItem.airport(field.icao))
        } else {
            FlightAirportRow(field: field, chartCount: nil, name: field.name)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            MacSearchField(text: $browser.airportQuery,
                           placeholder: "Search airports",
                           focusNotification: .focusAirportSearch,
                           onSubmit: selectFirstMatch)
                .frame(height: 24)
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 6)

            List(selection: $browser.sidebarSelection) {
                if trimmedQuery.isEmpty {
                    if flight.plan != nil || flight.problem != nil {
                        flightSection
                    } else if flight.hasAccount {
                        loadFlightSection
                    }
                }

                Section {
                    if !library.pinnedCharts.isEmpty {
                        pinnedRow
                            .tag(SidebarItem.pinned)
                    }
                    if flight.plan != nil {
                        briefingRow
                            .tag(SidebarItem.briefing)
                    }
                    mapRow
                        .tag(SidebarItem.map)
                }

                Section {
                    ForEach(filteredAirports) { airport in
                        AirportRow(airport: airport, planned: flight.name(at: airport.code))
                            .tag(SidebarItem.airport(airport.code))
                    }
                } header: {
                    Text("Airports")
                        .ngTypeface(.subheadline, weight: .semibold)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .overlay {
                if library.airports.isEmpty && !library.isScanning {
                    EmptyLibraryNotice()
                } else if filteredAirports.isEmpty && !trimmedQuery.isEmpty {
                    Text("No matching airports")
                        .font(.ng(.callout))
                        .foregroundStyle(.secondary)
                        .padding()
                }
            }

            Divider()
                .overlay(Color.ngSeparator)
            footer
            Divider()
                .overlay(Color.ngSeparator)
            versionBar
        }
        .frame(minWidth: 200)
        .background(Color.ngWindow)
    }

    // MARK: - Pieces

    /// The map is a place in the app rather than a window of its own: one selection, one
    /// window, and it keeps the flight's airports a click away in the same sidebar.
    /// SimBrief's own briefing for the loaded flight, above the map of it: the OFP, read the
    /// way it was written, without leaving for a browser.
    private var briefingRow: some View {
        Label("Briefing", systemImage: "doc.plaintext")
            .ngTypeface()
            .help(flight.plan?.briefing == nil
                  ? "Fetch the flight again to read its SimBrief briefing here"
                  : "The loaded flight's SimBrief briefing")
    }

    private var mapRow: some View {
        HStack(spacing: 8) {
            Label("Route Map", systemImage: "map")
                .ngTypeface()
            Spacer(minLength: 4)
            if let count = flight.plan?.waypoints.count, count > 0 {
                Text("\(count)")
                    .font(.ngSmall)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .help(flight.plan == nil
              ? "The world, and the airports you hold charts for"
              : "The loaded flight drawn on the map")
    }

    private var pinnedRow: some View {
        HStack(spacing: 8) {
            Label("Pinned Charts", systemImage: "star.fill")
                .ngTypeface()
            Spacer(minLength: 4)
            Text("\(library.pinnedCharts.count)")
                .font(.ngSmall)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    /// The version this copy is, always on show.
    ///
    /// A candidate is called out in orange, which is what this row was first for: a pre-release
    /// that looks exactly like the real thing is how you end up reporting a bug from the wrong
    /// one. A final release says which one it is and otherwise keeps quiet. Either is pressed
    /// to check for an update.
    private var versionBar: some View {
        HStack(spacing: 8) {
            if Bundle.main.isTestCopy {
                TestCopyBadge()
            } else if Bundle.main.isCandidateBuild {
                ChecksForUpdates(tip: "Chartdesk \(version), a release candidate rather than a "
                                      + "final release.") {
                    Text(version)
                        .font(.ngSmallBold)
                        .monospacedDigit()
                        .foregroundStyle(Color.ngCaution)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.ngCaution.opacity(0.14), in: Capsule(style: .continuous))
                }
            } else {
                ChecksForUpdates(tip: "Chartdesk \(version).") {
                    Text(version)
                        .font(.ngSmall)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var version: String { Bundle.main.appVersion }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder")
            Text(library.folderName)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(library.folderPath)
            Spacer(minLength: 0)

            // Flying a stale chart set is the kind of mistake you only notice afterwards, so
            // the age sits next to the folder rather than behind a menu.
            if library.chartsAreStale, let days = library.chartAgeInDays {
                HStack(spacing: 3) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text("\(days) days old")
                }
                .foregroundStyle(Color.ngCaution)
                .help("The newest file in your chart library is \(days) days old. "
                      + "A LIDO cycle is 28 days, so this set is likely out of date.")
            }

            // Each a 20-point target round its glyph, with no gap between the targets, as in
            // the flight's header above.
            HStack(spacing: 0) {
                // Beside the rescan rather than only in the Chart menu: this is where you are
                // when you have just saved a plate and want it filed.
                Button {
                    guard let root = library.rootURL else { return }
                    importer.checkNow(libraryRoot: root) { library.rescan() }
                } label: {
                    Image(systemName: "tray.and.arrow.down")
                        .frame(minWidth: 20, minHeight: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(!library.hasLibrary)
                .accessibilityLabel("File Downloaded Charts")
                .help("Look in \(ChartImporter.downloadsFolder.lastPathComponent) for charts to file")

                if library.isScanning {
                    // The same width as the button it stands in for, so nothing shifts.
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                        .frame(minWidth: 20, minHeight: 20)
                } else {
                    Button {
                        library.rescan()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(minWidth: 20, minHeight: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Rescan Library")
                    .help("Rescan the chart folder")
                }
            }
        }
        .font(.ngSmall)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        // Three and a half rather than seven: the buttons' 20-point targets are the tallest
        // thing in the strip now, and this keeps it the height it was round a line of text.
        .padding(.vertical, 3.5)
    }

    /// Return in the search field. With the map open it shows the airport on the map and
    /// stays there — the first one listed if you have charts for it, and otherwise any
    /// airport the map knows. Anywhere else it opens the first one listed.
    private func selectFirstMatch() {
        if browser.sidebarSelection == .map {
            // Nothing typed is nothing to find, rather than the first airport in the library.
            guard !trimmedQuery.isEmpty else { return }
            let listed = filteredAirports.lazy.compactMap { WorldData.airport($0.code) }.first
            let exact = WorldData.airport(trimmedQuery)
            if let airport = exact ?? listed ?? WorldData.airport(searchingFor: trimmedQuery) {
                browser.showOnMap(airport)
            } else {
                NSSound.beep()
            }
            return
        }
        guard let first = filteredAirports.first else { return }
        browser.sidebarSelection = .airport(first.code)
    }
}

// MARK: - Rows

/// An orange clock for an airport whose newest plate is more than a cycle old: at the right of
/// its row in the sidebar, and before its code in the chart list's header. Saying how old is
/// the Info tab's job; this only says it is worth looking.
///
/// In the header it is also the way to newer charts: pressing it opens the MSFS planner, where
/// they are downloaded. Not in a sidebar row, where a click is for choosing the airport.
struct OutOfDateClock: View {
    let airport: Airport
    var opensPlanner = false

    var body: some View {
        if opensPlanner {
            Button(action: MSFSPlanner.open) {
                glyph
                    // A 20-point target round the glyph, the smallest a Mac control should be.
                    .frame(minWidth: 20, minHeight: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // A link's pointer, since what it opens is a web page.
            .pointerStyle(.link)
            .accessibilityHint("Opens the MSFS flight planner")
            .help("Newest chart is \(days) days old — open the MSFS planner for newer ones")
        } else {
            // Without the airport's code, which is beside the clock wherever it is shown.
            glyph.help("Newest chart is \(days) days old, older than a "
                       + "\(Airport.outOfDateAfterDays)-day cycle")
        }
    }

    private var glyph: some View {
        Image(systemName: "clock.badge.exclamationmark")
            .foregroundStyle(Color.ngCaution)
            .accessibilityLabel("Charts out of date")
            .accessibilityValue("\(days) days old")
    }

    private var days: Int {
        airport.chartAgeInDays ?? Airport.outOfDateAfterDays
    }
}

/// The MSFS flight planner, where charts are downloaded: its address exactly, with nothing
/// after it.
enum MSFSPlanner {
    static func open() {
        guard let url = URL(string: "https://planner.flightsimulator.com") else { return }
        NSWorkspace.shared.open(url)
    }
}

private struct AirportRow: View {
    let airport: Airport
    /// SimBrief's name for it, when it is in the loaded flight: the last place to look, for
    /// a field neither its folder nor the bundled list names.
    var planned: String? = nil

    private var subtitle: String? {
        if let named = airport.displaySubtitle, !named.isEmpty { return named }
        return planned
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(airport.displayTitle)
                    .font(.ng(.body, weight: .medium, design: .monospaced))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.ngSmall)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            // At the right, by the count, where the flight's rows put their warning: a column
            // of them down the list is the stale airports, read at a glance.
            if airport.chartsAreOutOfDate {
                OutOfDateClock(airport: airport)
                    .font(.ngSmall)
            }
            Text("\(airport.charts.count)")
                .font(.ngSmall)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 1)
        .accessibilityElement(children: .combine)
    }
}

private struct EmptyLibraryNotice: View {
    @EnvironmentObject private var library: ChartLibrary

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text("No charts found")
                .font(.ng(.callout))
            Text("Pick a folder that contains chart images.")
                .font(.ngSmall)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Choose Folder…") {
                library.chooseFolder()
            }
            .controlSize(.small)
            // Its title is drawn in the tint here, and the navy fails as a foreground.
            .tint(Color.ngAccentText)
        }
        .padding(20)
    }
}

// MARK: - Flight row

private struct FlightAirportRow: View {

    let field: FlightPlan.Airfield
    /// nil when the airport isn't in the library at all.
    let chartCount: Int?
    let name: String?
    /// Whether a plate covers the runway the flight plans. True when it plans none.
    var hasRunwayChart = true

    /// The runway this flight plans here, when there is one.
    private var planned: String? {
        let runway = field.runway ?? ""
        return runway.isEmpty ? nil : runway
    }

    private var isMissingChart: Bool { chartCount != nil && planned != nil && !hasRunwayChart }

    var body: some View {
        if chartCount == nil {
            // Nothing to select, so the row does the next most useful thing instead.
            Button(action: MSFSPlanner.open) { row }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .help("\(field.icao) isn't in your library — open the MSFS flight planner")
        } else if isMissingChart, let planned = planned {
            row.help("No plate at \(field.icao) serves RWY \(planned). "
                     + "You have charts for this airport, but none for the planned runway.")
        } else {
            row.help(name ?? field.icao)
        }
    }

    private var row: some View {
        HStack(spacing: 8) {
            Text(field.role.badge)
                .font(.ngSmallBold)
                .frame(width: 36)
                .padding(.vertical, 2)
                .background(Color.ngAccent.opacity(chartCount == nil ? 0.25 : 1),
                            in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                .foregroundStyle(chartCount == nil ? Color.secondary : Color.ngOnAccent)

            VStack(alignment: .leading, spacing: 1) {
                Text(field.icao)
                    .font(.ng(.callout))
                    .foregroundStyle(chartCount == nil ? Color.secondary : Color.primary)
                if let detail = detail {
                    Text(detail)
                        .font(.ngSmall)
                        .foregroundStyle(chartCount == nil || isMissingChart
                                         ? Color.ngCaution : Color.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if let count = chartCount {
                if isMissingChart {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.ngSmall)
                        .foregroundStyle(Color.ngCaution)
                }
                Text("\(count)")
                    .font(.ngSmall)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "arrow.up.forward.square")
                    .font(.ngSmall)
                    .foregroundStyle(Color.ngCaution)
            }
        }
        .contentShape(Rectangle())
    }

    private var detail: String? {
        guard chartCount != nil else { return "not in your library" }
        if let planned = planned {
            return isMissingChart ? "RWY \(planned) — no chart" : "RWY \(planned)"
        }
        return name
    }
}
