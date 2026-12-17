import AppKit
import SwiftUI

/// What ground layouts are on this Mac.
///
/// A debugging window rather than a feature: the layouts arrive one at a time from a shared
/// service that is often busy, they are kept forever once they arrive, and until now the
/// only way to know which of them you had was to fly somewhere and see whether the taxiways
/// were drawn. This says so directly.
struct AirportLayoutsView: View {

    @ObservedObject private var ground = AirportLayoutStore.shared
    @EnvironmentObject private var library: ChartLibrary
    @EnvironmentObject private var flights: FlightPlanStore

    @State private var airports: [AirportLayoutSummary] = []
    @State private var reading = true
    @State private var filter = ""
    @State private var confirmingDelete = false
    /// The most taxiways first, the order the inventory comes in, until a column's header is
    /// clicked.
    @State private var order = [KeyPathComparator(\AirportLayoutSummary.taxiways, order: .reverse)]

    private var shown: [AirportLayoutSummary] {
        let wanted = filter.trimmingCharacters(in: .whitespaces).uppercased()
        let matching = wanted.isEmpty ? airports : airports.filter { summary in
            summary.icao.contains(wanted) || summary.name.uppercased().contains(wanted)
        }
        return matching.sorted(using: order)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            Divider().overlay(Color.ngSeparator)

            if reading {
                centred { ProgressView().controlSize(.small) }
            } else if airports.isEmpty {
                centred {
                    Text("No layouts on this Mac yet. They arrive as you zoom in on a field, "
                         + "or all at once with Fetch Your Airports.")
                        .font(.ngSmall)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }
            } else {
                Table(shown, sortOrder: $order) {
                    TableColumn("ICAO", value: \.icao) { row in
                        HStack(spacing: 5) {
                            // A filled dot for one the map is holding, hollow for one that
                            // is only on the disk.
                            Image(systemName: row.loaded ? "circle.fill" : "circle")
                                .font(.system(size: 6))
                                .foregroundStyle(row.loaded ? AnyShapeStyle(Color.ngAccentText)
                                                            : AnyShapeStyle(.tertiary))
                                .accessibilityLabel(row.loaded ? "Held by the map" : "On disk")
                            Text(row.icao).monospaced()
                        }
                        .ngTypeface()
                        .help(row.loaded ? "Held by the map" : "On disk")
                    }
                    .width(min: 60, ideal: 78)
                    TableColumn("Airport", value: \.name,
                                comparator: String.StandardComparator.localizedStandard) { row in
                        Text(row.name.isEmpty ? "—" : row.name)
                            .ngTypeface()
                            .foregroundStyle(row.name.isEmpty ? .tertiary : .primary)
                    }
                    .width(min: 160)
                    // A little wider than the figures need, for the arrow the header shows
                    // while the list is sorted by that column.
                    TableColumn("Taxiways", value: \.taxiways) { row in figure(row.taxiways) }
                        .width(min: 56, ideal: 76)
                    TableColumn("Runways", value: \.runways) { row in figure(row.runways) }
                        .width(min: 52, ideal: 70)
                    TableColumn("Stands", value: \.stands) { row in figure(row.stands) }
                        .width(min: 46, ideal: 62)
                    TableColumn("Holds", value: \.holds) { row in figure(row.holds) }
                        .width(min: 42, ideal: 58)
                    TableColumn("Pavement", value: \.outlines) { row in sparse(row.outlines) }
                        .width(min: 58, ideal: 78)
                    TableColumn("Paint", value: \.markings) { row in sparse(row.markings) }
                        .width(min: 44, ideal: 60)
                    TableColumn("Size", value: \.bytes) { row in
                        Text(Self.bytes(row.bytes))
                            .ngTypeface()
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(min: 54, ideal: 70)
                    TableColumn("Fetched", value: \.fetched) { row in
                        Text(row.fetched, format: .dateTime.year().month(.abbreviated).day())
                            .ngTypeface()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 74, ideal: 96)
                }
                .tableStyle(.inset)
                .alternatingRowBackgrounds()
            }
        }
        .background(Color.ngWindow)
        .frame(minWidth: 820, minHeight: 420)
        .navigationTitle("Airport Layouts")
        .onAppear(perform: read)
        // A layout that arrives while the window is open belongs in the list.
        .onChange(of: ground.layouts.count) { read() }
        // And everything a fetch of your airports brought, once it has finished: reading the
        // list after every airport of it would be reading the whole cache a hundred times.
        .onChange(of: ground.bulk?.isRunning ?? false) { _, running in
            if !running { read() }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary)
                    .font(.ngSmallMedium)
                Text("From the X-Plane Scenery Gateway, one airport at a time, and kept "
                     + "once fetched.")
                    .font(.ngSmall)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            MacSearchField(text: $filter, placeholder: "ICAO or Name")
                .frame(width: 150)
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([XPlaneGateway.directory])
            }
            .help("Show the cache folder in the Finder")
            Button("Reread", action: read)
            if let bulk = ground.bulk, bulk.isRunning {
                ProgressView(value: Double(bulk.done), total: Double(bulk.total))
                    .frame(width: 90)
                Text("\(bulk.done) of \(bulk.total)")
                    .font(.ngSmall)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button("Stop") { ground.stopFetchingLayouts() }
            } else {
                Button("Fetch Your Airports") { ground.fetchLayouts(for: yourAirports) }
                    .disabled(yourAirports.isEmpty)
                    .help("Every airport you have charts for, and your flight's, from the "
                          + "X-Plane Gateway")
            }
            Button("Delete All…", role: .destructive) { confirmingDelete = true }
                .disabled(airports.isEmpty)
                .help("Throw away every layout on this Mac")
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        // Hours of asking a shared service went into these, so the button says what it is
        // about to cost before it does it rather than after.
        .confirmationDialog("Delete every airport layout?",
                            isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete \(airports.count) Layouts", role: .destructive) {
                AirportLayoutStore.shared.deleteAll()
                read()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("\(airports.count) layouts and \(Self.bytes(totalBytes)) go from this Mac, "
                 + "and the map stops drawing their taxiways until they are fetched again, "
                 + "a second or two each, as you zoom in on a field.")
        }
    }

    private var totalBytes: Int { airports.reduce(0) { $0 + $1.bytes } }

    /// Every airport there are charts for, and the flight's own.
    private var yourAirports: [String] {
        library.airports.map(\.code).filter { $0 != Airport.unsortedCode }
            + (flights.plan?.airfields ?? []).map(\.icao)
    }

    private var summary: String {
        guard !airports.isEmpty else { return "Airport layouts" }
        let taxiways = airports.reduce(0) { $0 + $1.taxiways }
        let held = airports.filter(\.loaded).count
        return "\(airports.count) airports · \(taxiways) taxiways · \(Self.bytes(totalBytes))"
            + " · \(held) held by the map"
    }

    /// A count that is often nothing, shown as a dash when it is.
    private func sparse(_ value: Int) -> some View {
        Text(value == 0 ? "—" : "\(value)")
            .ngTypeface()
            .monospacedDigit()
            .foregroundStyle(value == 0 ? .tertiary : .primary)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func figure(_ value: Int) -> some View {
        Text("\(value)")
            .ngTypeface()
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func centred<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack { Spacer(); content(); Spacer() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Reads and counts the lot off the main thread: it is a few milliseconds an airport,
    /// which is nothing for a window and too much for the one drawing the map.
    private func read() {
        let held = ground.held
        reading = airports.isEmpty
        Task.detached(priority: .userInitiated) {
            let found = AirportLayoutStore.inventory(loaded: held)
            await MainActor.run {
                airports = found
                reading = false
            }
        }
    }

    static func bytes(_ count: Int) -> String {
        count >= 1_048_576 ? String(format: "%.1f MB", Double(count) / 1_048_576)
                           : "\(max(count / 1024, 1)) KB"
    }
}
