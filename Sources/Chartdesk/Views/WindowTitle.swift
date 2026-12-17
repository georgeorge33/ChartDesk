import SwiftUI

/// The main window's title and subtitle, which macOS draws at the leading end of the toolbar.
///
/// It goes on the split view itself. In a three-column `NavigationSplitView` a title set inside
/// the detail column never reaches the window, which went on calling itself Chartdesk whatever
/// was open.
///
/// It names what the detail pane shows: the open chart, with its airport, kind, runway, any turn
/// and its marks beneath it, or the route map or the briefing over the flight's number. With no
/// chart open it is left empty rather than repeat the airport or Pinned Charts, which the list
/// heads just below it. Never the app's own name, which says nothing about the window.
struct WindowTitle: ViewModifier {

    @EnvironmentObject private var library: ChartLibrary
    @EnvironmentObject private var browser: BrowserState
    @EnvironmentObject private var annotations: AnnotationStore
    @EnvironmentObject private var flight: FlightPlanStore

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationSubtitle(subtitle)
    }

    private var chart: Chart? {
        library.chart(id: browser.selectedChartID)
    }

    private var title: String {
        switch browser.sidebarSelection {
        case .map:
            return "Route Map"
        case .briefing:
            return "Briefing"
        default:
            return chart?.title ?? ""
        }
    }

    private var subtitle: String {
        switch browser.sidebarSelection {
        case .map, .briefing:
            return flightSubtitle
        default:
            return chart.map(chartSubtitle) ?? ""
        }
    }

    /// The flight's number, "BAW117". Not the city pair, which heads the column just below, so
    /// nothing for a plan with no number.
    private var flightSubtitle: String {
        guard let plan = flight.plan, plan.title != plan.pair else { return "" }
        return plan.title
    }

    /// "KBOS · Approach · RWY 22L · 90° · 2 marks", leaving out whatever the chart doesn't have.
    private func chartSubtitle(_ chart: Chart) -> String {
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
}
