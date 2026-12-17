import AppKit
import SwiftUI

/// Weather and ATIS, or the wind against your runways — the chart column's Weather and
/// Runways tabs, which are two faces of the same panel.
///
/// It lives beside the charts rather than in a window of its own: the airport you want weather
/// for is almost always the one whose charts you are reading, and a second window would mean
/// keeping two selections in step.
///
/// Another tab being on top counts as collapsed. That no longer stops the fetch — picking
/// the airport starts it, so the report is there when you turn to it — and switching the
/// weather off is what stops the traffic.
struct WeatherPanel: View {

    @EnvironmentObject private var weather: WeatherStore
    @EnvironmentObject private var library: ChartLibrary
    /// Differentiate Without Colour, in System Settings: the reports' cautions are underlined
    /// as well as orange, since orange against the blue of the key values is all that tells
    /// the two apart otherwise.
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    /// Which half of the panel to show. Both keep the same header — which airport, how old,
    /// and fetch again — because wind an hour stale is worth knowing about on either.
    enum Face {
        /// METAR, TAF and ATIS as issued.
        case reports
        /// The wind resolved against each runway, under the METAR it was read from.
        case runways
    }

    /// The airport the chart list is showing. The panel follows it unless you type another.
    let icao: String?
    var face: Face = .reports

    @State private var query = ""
    @State private var picked: String?

    private var code: String? { weather.icao }

    /// Everything the panel needs to draw itself, worked out once.
    ///
    /// These used to be computed properties, and SwiftUI evaluates one of those every time it
    /// is read: the runway list came out of the library three times per redraw, the METAR was
    /// parsed four times, and the wind resolved three. Same answers each time. On a large
    /// library the runway derivation alone was 60 microseconds a go.
    private struct Resolved {
        let report: AirportWeather?
        let wind: WindObservation?
        /// What the airport is known to have, independent of what is picked.
        let known: [String]
        /// What the wind is resolved against: the known runways, plus a pick from the full list.
        let runways: [String]
        let winds: [RunwayWind]
        let selected: RunwayWind?
        let best: String?
        /// What the wind was turned by, west positive: the airport's variation from the World
        /// Magnetic Model, or nil where the airport cannot be placed.
        let variation: Double?

        /// What the menu offers: every designator only when nothing knows anything about the
        /// airport — not in the runway table, no plate naming a runway, nothing remembered.
        ///
        /// Deliberately not derived from `runways` — that includes whatever is picked, so
        /// choosing 18 at an unknown airport would leave 18 as the only thing in the menu.
        var choices: [String] { known.isEmpty ? WindMath.allDesignators : known }
    }

    private func resolve() -> Resolved {
        let report = weather.weather(for: code)
        let wind = report?.metar.flatMap(WindMath.parse)

        let fromCharts = library.airport(code: code)?.charts.compactMap(\.runway) ?? []
        let remembered = weather.runwayList(for: code)
        let published = RunwayDatabase.runways(at: code)
        let known = WindMath.candidates(fromCharts: fromCharts,
                                        remembered: remembered,
                                        database: published)
        // With nothing picked the two lists are the same, so the expensive derivation runs
        // once rather than twice.
        let runways = picked == nil
            ? known
            : WindMath.candidates(fromCharts: fromCharts,
                                  remembered: remembered,
                                  database: published,
                                  including: picked)

        let variation = MagneticVariation.west(at: code)
        var winds: [RunwayWind] = []
        if let wind = wind {
            winds = WindMath.components(wind: wind,
                                        variationWest: variation ?? 0,
                                        runways: runways)
        }
        let best = WindMath.best(winds)
        let selected = winds.first { $0.runway == picked } ?? best

        return Resolved(report: report, wind: wind, known: known, runways: runways,
                        winds: winds, selected: selected, best: best?.runway,
                        variation: variation)
    }

    /// Optional, so an airport we know no runways for shows a placeholder rather than
    /// volunteering 01 as though it were a real answer.
    private func runwayChoice(_ resolved: Resolved) -> Binding<String?> {
        Binding(get: { picked ?? resolved.selected?.runway ?? resolved.known.first },
                set: { picked = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(Color.ngSeparator)
            // Worked out once here and handed down, rather than each reader triggering its
            // own evaluation.
            content(resolve())
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { query = code ?? icao ?? "" }
        .onChange(of: weather.icao) { _, newValue in
            query = newValue ?? ""
            // A runway chosen at the last airport means nothing at this one.
            picked = nil
        }
    }

    // MARK: Header

    /// No title and no disclosure arrow: the tab above says what this is. What is left is the
    /// part that does something — which airport, how old, and fetch again.
    private var header: some View {
        HStack(spacing: 6) {
            // Typed rather than fixed to the selection, so weather for a destination you hold
            // no charts for is still one field away.
            TextField("ICAO", text: $query)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .font(.ngSmall)
                .frame(width: 66)
                .onSubmit(lookUp)
                .help("Weather for another airport, by ICAO code")

            Spacer(minLength: 0)

            if let age = weather.age(for: code) {
                Text(age).font(.ngSmall).foregroundStyle(.secondary)
            }

            // The spinner stands in the button's frame, the same size, so that nothing in the
            // header moves when a fetch starts or ends.
            if weather.isFetching {
                ProgressView().progressViewStyle(.circular).controlSize(.mini)
                    .frame(minWidth: 20, minHeight: 20)
            } else {
                // Grey like the sidebar's own refresh: the accent blue here is for the reports'
                // titles, and this is a thing to press rather than a thing to read.
                Button {
                    weather.refresh(code)
                } label: {
                    Label("Refresh Weather", systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 20, minHeight: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Fetch the latest weather and ATIS")
            }
        }
        .font(.ngSmall)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    /// Return in the ICAO field. Anything but four characters is a mistype: it beeps, as the
    /// sidebar's search does, and stays in the field to be put right rather than vanishing. A
    /// field emptied is nothing typed, and goes back to the airport the panel is showing.
    private func lookUp() {
        let wanted = query.trimmingCharacters(in: .whitespaces).uppercased()
        guard !wanted.isEmpty else { query = code ?? ""; return }
        guard wanted.count == 4 else { NSSound.beep(); return }
        picked = nil
        weather.show(icao: wanted)
    }

    // MARK: Content

    private func content(_ resolved: Resolved) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 10) {
                if let problem = weather.problem {
                    Text(problem)
                        .font(.ngSmall)
                        .foregroundStyle(Color.ngCaution)
                        .textSelection(.enabled)
                } else if resolved.report == nil {
                    Text(weather.isFetching ? "Fetching…" : "No weather loaded.")
                        .font(.ngSmall)
                        .foregroundStyle(.secondary)
                }

                if face == .runways {
                    // The report the wind below is read from, above it: the wind is one group
                    // of it, and the rest — gusts, visibility, cloud — is what says whether the
                    // runway being picked is any use.
                    if let metar = resolved.report?.metar {
                        reportBlock("METAR", metar, mono: true,
                                    category: FlightCategory.read(metar))
                    }
                    // Not gated on there being a report: with no weather at all the picker is
                    // still the list of this airport's runways, and the section says why
                    // nothing resolved.
                    windSection(resolved)
                } else if let report = resolved.report {
                    // METAR and TAF above ATIS: a full ATIS runs to ten lines of hold-short
                    // and crane advisories and would push them out of view.
                    if let metar = report.metar {
                        reportBlock("METAR", metar, mono: true,
                                    category: FlightCategory.read(metar))
                    }
                    if let taf = report.taf { reportBlock("TAF", taf, mono: true) }
                    ForEach(report.realAtis) {
                        reportBlock($0.label, $0.text, mono: false, showsAge: true)
                    }
                    // In the accent blue like every other report's title: green in this column
                    // already means arrivals, and VFR.
                    ForEach(report.vatsimAtis) {
                        reportBlock("VATSIM \($0.label)", $0.text, mono: false, showsAge: true)
                    }
                    ForEach(report.notes, id: \.self) { note in
                        Text(note)
                            .font(.ngSmall)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Wind

    @ViewBuilder
    private func windSection(_ resolved: Resolved) -> some View {
        // No wind of its own above the picker: the METAR above this says it, and the variation
        // is worked out rather than typed, so the line that held both has gone.
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                // What is seen; VoiceOver hears the picker's own name instead.
                Text("RWY")
                    .font(.ngSmall)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Picker("Runway", selection: runwayChoice(resolved)) {
                    if runwayChoice(resolved).wrappedValue == nil {
                        Text("—").tag(String?.none)
                    }
                    ForEach(resolved.choices, id: \.self) { runway in
                        Text(runway).tag(String?.some(runway))
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .font(.ngSmall)
                .frame(width: 84)
                Spacer(minLength: 0)
            }

            // Between the field and the rows: the two settings sit together at the top, and
            // the picture sits directly above the list that picks what it draws.
            if let selected = resolved.selected {
                RunwayWindDiagram(selected: selected)
                    .frame(height: 162)
                    .frame(maxWidth: .infinity)
            }

            if resolved.winds.isEmpty {
                Text(resolved.runways.isEmpty
                     ? "Pick a runway and the wind will be resolved against it."
                     : (resolved.wind == nil
                        ? "No wind in the report — nothing to resolve."
                        : (resolved.wind?.isCalm == true
                           ? "Wind is calm — nothing to resolve."
                           : "Wind is variable — no steady direction to resolve.")))
                    .font(.ngSmall)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(resolved.winds) { entry in
                    row(entry, isBest: entry.runway == resolved.best,
                        selected: resolved.selected?.runway)
                }
                // METAR wind is true north, runway numbers are magnetic. Without the variation
                // the components are quietly wrong by exactly that much, so say which was used.
                Text(variationNote(resolved.variation)
                     + " The star is the most headwind of these, not what ATC will give you.")
                    .font(.ngSmall)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ entry: RunwayWind, isBest: Bool, selected: String?) -> some View {
        // Compare against the resolved selection, not `picked`, so the highlighted row is
        // always the runway the diagram is drawing.
        let chosen = selected == entry.runway
        // "Runway 25L: 12 knots headwind, 5 knots crosswind from the right" rather than the
        // row's "12 kt head 5 kt R", which read aloud is letters.
        let spoken: String = "\(entry.spokenAlong), \(entry.spokenAcross)"
            + (isBest ? ", most headwind" : "")
        return Button {
            picked = chosen ? nil : entry.runway
        } label: {
            HStack(spacing: 7) {
                Text(entry.runway)
                    .font(.ngSmallMono)
                    .frame(width: 30, alignment: .leading)
                Text(entry.shortHeadwind)
                    .foregroundStyle(entry.isTailwind ? Color.ngCaution : Color.secondary)
                    .frame(width: 62, alignment: .leading)
                Text(entry.shortCrosswind)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if isBest {
                    // Said in words in the row's value instead.
                    Image(systemName: "star.fill")
                        .font(.ngSmall)
                        .foregroundStyle(Color.ngAccentText)
                        .accessibilityHidden(true)
                }
            }
            .font(.ngSmall)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(chosen ? Color.ngAccent.opacity(0.5) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Runway \(entry.runway)")
        .accessibilityValue(spoken)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .help(entry.gustCrosswind.map { "\(entry.crosswindLabel), gusting to \(Int($0.rounded())) kt across" }
              ?? entry.crosswindLabel)
    }

    private func variationNote(_ variation: Double?) -> String {
        guard let variation else {
            return "This airport's variation is not known here, so the METAR's wind is used as "
                + "reported, from true north rather than magnetic."
        }
        return "METAR wind is from true north, so it is turned by the variation here, "
            + "\(MagneticVariation.text(variation)), from NOAA's World Magnetic Model."
    }

    /// A report with its key values coloured. `showsAge` puts the "+n mins" beside the title,
    /// which only an ATIS carries a time group for.
    private func reportBlock(_ title: String,
                             _ text: String,
                             accent: Color = Color.ngAccentText,
                             mono: Bool,
                             showsAge: Bool = false,
                             category: FlightCategory? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.ngSmallBold)
                    .foregroundStyle(accent)
                    .accessibilityAddTraits(.isHeader)
                if let category { CategoryBadge(category: category) }
                if showsAge { AtisAge(text: text) }
            }
            Text(WeatherPanel.marked(text, differentiateWithoutColor: differentiateWithoutColor))
                .font(mono ? .ngSmallMono : .ngSmall)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            // Under the ATIS rather than instead of it. The advisories above are half of
            // what an ATIS is for, and nothing here summarises those.
            if showsAge { DecodedAtis(text: text) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A report with its key values coloured, built by appending runs so the index arithmetic
    /// stays in one place. Every run is given a colour explicitly, including the plain ones: a
    /// `foregroundStyle` on the `Text` would otherwise decide which of the two wins.
    ///
    /// `differentiateWithoutColor` underlines the cautions too, for anyone who has asked not to
    /// be told things by colour alone. The colours stay as they are.
    static func marked(_ text: String, differentiateWithoutColor: Bool) -> AttributedString {
        var result = AttributedString()
        var cursor = text.startIndex

        func plain(_ slice: Substring) {
            var run = AttributedString(slice)
            run.foregroundColor = .secondary
            result += run
        }

        for span in AtisMarkup.spans(in: text) {
            if cursor < span.range.lowerBound {
                plain(text[cursor..<span.range.lowerBound])
            }
            var run = AttributedString(text[span.range])
            run.foregroundColor = span.kind == .key ? Color.ngAccentText : Color.ngCaution
            if differentiateWithoutColor && span.kind == .caution {
                run.underlineStyle = Text.LineStyle.single
            }
            result += run
            cursor = span.range.upperBound
        }
        plain(text[cursor...])
        return result
    }
}

// MARK: - Flight category

/// The dot and the letters beside METAR.
///
/// The colours are the ones every briefing map has used for these four for decades, so this
/// is not decoration: a green dot means the field is VFR at a glance, from across the room,
/// before you have read a single group.
private struct CategoryBadge: View {

    let category: FlightCategory

    var body: some View {
        let colour = Color(nsColor: Theme.flight(category))
        HStack(spacing: 3) {
            Circle()
                .fill(colour)
                .frame(width: 7, height: 7)
            Text(category.rawValue)
                .font(.ngSmallBold)
                .foregroundStyle(colour)
        }
        .help(help)
    }

    /// The rule, because four thresholds in two units is more than anyone holds in their head.
    private var help: String {
        switch category {
        case .vfr: return "VFR — ceiling above 3,000 ft and visibility over 5 SM."
        case .mvfr: return "Marginal VFR — ceiling 1,000 to 3,000 ft, or visibility 3 to 5 SM."
        case .ifr: return "IFR — ceiling 500 to below 1,000 ft, or visibility 1 to below 3 SM."
        case .lifr: return "Low IFR — ceiling below 500 ft, or visibility below 1 SM."
        }
    }
}

// MARK: - Decoded

/// The eight figures an ATIS is tuned in for, read out of it and set down in a column.
///
/// The point is not that the raw text is unreadable — it is that it is read aloud in one
/// long breath, and the value you want is somewhere in the middle of a sentence about
/// cranes. Anything the decoder could not read with confidence is simply absent: a missing
/// row is honest, and a wrong one is worse than the text it was meant to save you reading.
private struct DecodedAtis: View {

    let text: String

    var body: some View {
        let decoded = AtisMarkup.decode(text)
        if !decoded.isEmpty {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10,
                 verticalSpacing: 2) {
                ForEach(decoded.fields) { field in
                    GridRow {
                        Text(field.label)
                            .font(.ngSmall)
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.leading)
                        Text(field.value)
                            .font(.ngSmallMedium)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.top, 5)
            .padding(.leading, 2)
        }
    }
}

// MARK: - ATIS age

/// How long ago the report in front of you was issued, from the time group it carries.
///
/// A new ATIS goes out at least hourly and immediately on a significant change, so the number
/// is how much confidence to place in what you are reading. Past an hour it turns orange: at
/// that point a newer letter almost certainly exists.
private struct AtisAge: View {

    let text: String

    var body: some View {
        if let issued = AtisMarkup.issueTime(in: text, now: Date()) {
            // Anchored to the issue time, so the count changes on the minute it actually
            // changes rather than a minute after the view happened to appear.
            TimelineView(.periodic(from: issued, by: 60)) { context in
                let minutes = max(Int(context.date.timeIntervalSince(issued) / 60), 0)
                Text("+\(minutes) min\(minutes == 1 ? "" : "s")")
                    .font(.ngSmall)
                    .monospacedDigit()
                    .foregroundStyle(minutes > 60 ? Color.ngCaution : Color.secondary)
                    .help(minutes > 60
                          ? "Issued \(minutes) minutes ago; a newer letter is likely"
                          : "Issued \(minutes) minutes ago")
            }
        }
    }
}

// MARK: - The runway diagram

/// The runway on the left, always pointing up the page, and the wind beside it as the only two
/// numbers that matter: the component along the runway and the component across it.
///
/// The runway is drawn vertically whatever its heading, because on approach the only thing that
/// matters is the wind *relative* to it and a compass rose makes you do that rotation in your
/// head. The two arrows are the decomposition of one wind vector, drawn to a single scale, so
/// their lengths are comparable: a long one down the page and a stub across it is a wind on the
/// nose, and the reverse is the one to think about.
///
/// Each arrow points the way the air moves, which is also the way it pushes you — a headwind
/// arrow runs back towards the threshold, and a wind off the right blows you left.
private struct RunwayWindDiagram: View {

    let selected: RunwayWind

    /// Half the drawn pavement width.
    private let halfWidth: CGFloat = 17

    var body: some View {
        Canvas { context, size in
            let pad: CGFloat = 10

            // MARK: The runway

            let strip = CGRect(x: 18, y: pad,
                               width: halfWidth * 2, height: size.height - pad * 2)
            let pavement = Path(roundedRect: strip, cornerRadius: 2)
            context.fill(pavement, with: .color(Color.secondary.opacity(0.22)))
            context.stroke(pavement, with: .color(Color.secondary.opacity(0.5)), lineWidth: 1)

            var centreline = Path()
            centreline.move(to: CGPoint(x: strip.midX, y: strip.minY + 8))
            centreline.addLine(to: CGPoint(x: strip.midX, y: strip.maxY - 36))
            context.stroke(centreline, with: .color(.white.opacity(0.3)),
                           style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))

            // Threshold bars and the designator at the near end, where they are painted. The
            // runway points up, so the threshold you cross is the bottom one.
            var bars = Path()
            for offset in [-11.0, -4.0, 4.0, 11.0] {
                bars.move(to: CGPoint(x: strip.midX + offset, y: strip.maxY - 4))
                bars.addLine(to: CGPoint(x: strip.midX + offset, y: strip.maxY - 15))
            }
            context.stroke(bars, with: .color(.white.opacity(0.4)), lineWidth: 2)

            context.draw(Text(selected.runway)
                .font(.ng(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ngAccentText),
                         at: CGPoint(x: strip.midX, y: strip.maxY - 27))

            // MARK: The wind, as its two components

            let left = strip.maxX + 20
            let middle = CGPoint(x: (left + size.width - 12) / 2, y: size.height / 2)
            // The scale a full-strength wind would draw at. Each arrow is that times its own
            // share, so the two are to scale against each other.
            let full = min(size.height / 2 - 14, middle.x - left - 12)
            let knots = max(selected.speed, 1)

            let along = full * selected.headwind / knots
            let across = full * selected.crosswind / knots * (selected.fromRight ? -1 : 1)
            // Both arrows leave one point, since between them they are one vector. That corner
            // is placed so each arrow straddles the middle rather than hanging off it, which
            // keeps the pair centred however the wind swings round.
            let origin = CGPoint(x: middle.x - across / 2, y: middle.y - along / 2)

            func arrow(to tip: CGPoint, from start: CGPoint, colour: Color) {
                var shaft = Path()
                shaft.move(to: start)
                shaft.addLine(to: tip)
                context.stroke(shaft, with: .color(colour),
                               style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

                let heading = atan2(tip.x - start.x, start.y - tip.y)
                var barbs = Path()
                for spread in [-0.45, 0.45] {
                    barbs.move(to: tip)
                    barbs.addLine(to: CGPoint(x: tip.x - sin(heading + spread) * 8,
                                              y: tip.y + cos(heading + spread) * 8))
                }
                context.stroke(barbs, with: .color(colour),
                               style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }

            // Along the runway. A headwind blows from the far end back towards the threshold,
            // so it points down the page; a tailwind points up it.
            if abs(along) >= 1 {
                let tip = CGPoint(x: origin.x, y: origin.y + along)
                let colour = selected.isTailwind ? Color.ngCaution : Color.ngAccentText
                arrow(to: tip, from: origin, colour: colour)
                // Beyond the arrowhead rather than beside the shaft. A strong crosswind pushes
                // the corner of the pair out to the edge, and a label set beside the shaft
                // there had to be clamped back on top of it — which cut the first character
                // off against the arrow.
                let head = along > 0
                context.draw(Text(selected.shortHeadwind)
                    .font(.ngSmallMedium)
                    .foregroundStyle(colour),
                             at: CGPoint(x: min(max(origin.x, 34), size.width - 34),
                                         y: tip.y + (head ? 11 : -11)),
                             anchor: head ? .top : .bottom)
            }

            // Across it, blowing towards the side it pushes you.
            if abs(across) >= 1 {
                let tip = CGPoint(x: origin.x + across, y: origin.y)
                arrow(to: tip, from: origin, colour: Color.ngAccentText)
                // Clear of the along arrow by sitting on the other side of the line from it.
                let below = along < 0
                context.draw(Text(selected.crosswindTag)
                    .font(.ngSmallMedium)
                    .foregroundStyle(Color.ngAccentText),
                             at: CGPoint(x: (origin.x + tip.x) / 2,
                                         y: origin.y + (below ? 9 : -9)),
                             anchor: below ? .top : .bottom)

                if let gust = selected.gustCrosswind, gust >= selected.crosswind + 1 {
                    context.draw(Text("gust \(Int(gust.rounded()))")
                        .font(.ngSmall)
                        .foregroundStyle(Color.ngCaution),
                                 at: CGPoint(x: (origin.x + tip.x) / 2,
                                             y: origin.y + (below ? 22 : -22)),
                                 anchor: below ? .top : .bottom)
                }
            }
        }
        // A picture VoiceOver cannot look at, so it is told what the arrows say.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wind on runway \(selected.runway)")
        .accessibilityValue(spokenWind)
    }

    /// The arrows' figures in words: "12 knots headwind, 5 knots crosswind from the right,
    /// gusting 9". The gust on the same terms as the picture draws it, a knot over the steady
    /// crosswind or more.
    private var spokenWind: String {
        var parts = [selected.spokenAlong, selected.spokenAcross]
        if let gust = selected.gustCrosswind, gust >= selected.crosswind + 1 {
            parts.append("gusting \(Int(gust.rounded()))")
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Said aloud

/// A runway's wind in words, for VoiceOver, which reads the screen's "kt" as two letters.
/// Rounded as the figures on the screen are, so what is heard is what is drawn.
private extension RunwayWind {

    /// "12 knots headwind", "3 knots tailwind", or "no headwind".
    var spokenAlong: String {
        let knots = Int(abs(headwind).rounded())
        guard knots > 0 else { return "no headwind" }
        return "\(Self.spoken(knots: knots)) \(isTailwind ? "tailwind" : "headwind")"
    }

    /// "5 knots crosswind from the right", or "no crosswind" rather than a side picked for a
    /// wind straight down the runway.
    var spokenAcross: String {
        let knots = Int(crosswind.rounded())
        guard knots > 0 else { return "no crosswind" }
        return "\(Self.spoken(knots: knots)) crosswind from the \(fromRight ? "right" : "left")"
    }

    static func spoken(knots: Int) -> String {
        knots == 1 ? "1 knot" : "\(knots) knots"
    }
}
