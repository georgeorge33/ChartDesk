import AppKit
import SwiftUI

/// The Navigraph-style palette. The app is pinned to dark, so these are fixed values
/// rather than dynamic system colours — but for the separator, which gives way to Increase
/// Contrast, and the selected chart, which is the accent colour you have chosen.
enum Theme {

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green:   CGFloat((hex >> 8) & 0xFF) / 255,
                blue:    CGFloat(hex & 0xFF) / 255,
                alpha:   1)
    }

    /// Window, sidebar and detail background.
    static let windowBackground = rgb(0x000810)
    /// The middle chart-list column.
    static let panel            = rgb(0x101828)
    /// Overlays that float above the canvas.
    static let panelRaised      = rgb(0x081020)
    /// Dividers and hairlines. With Increase Contrast on, the stronger line the system's own
    /// controls get then: it is the only edge round the custom strips, chips and overlays,
    /// and at 1.3:1 on the navy it is hardly an edge at all to someone who needs more.
    static let separator = NSColor(name: "Chartdesk.separator") { appearance in
        let increased = appearance.bestMatch(from: [.darkAqua, .accessibilityHighContrastDarkAqua])
            == .accessibilityHighContrastDarkAqua
            || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        return Theme.rgb(increased ? 0x50708F : 0x182838)
    }
    /// Filled controls, selection, window tint.
    static let accent           = rgb(0x185890)
    /// Accent-coloured *text and glyphs*. `accent` is only 2.7:1 against the shell, so it
    /// fails as a foreground colour; this is 8.6:1.
    static let accentText       = rgb(0x30B8F0)
    /// The open chart's row in the chart list: what macOS fills a selected row with, which is
    /// the accent colour chosen in System Settings — green, with a green accent. Not fixed:
    /// the Human Interface Guidelines have every app's selection follow that choice.
    static let chartSelection   = NSColor.selectedContentBackgroundColor
    /// Backdrop behind a chart, and the sea on the map.
    static let canvas           = rgb(0x000810)
    /// Altitude and speed restrictions, which on an Airbus display are magenta and nothing
    /// else is: on an F-PLN page only the constrained fix's figures are magenta, and that is
    /// exactly what makes the colour worth reading.
    static let constraint       = rgb(0xFF00FF)
    /// What the aeroplane is predicted to do, which on the same page is green. Both are
    /// eyeballed from a real F-PLN rather than taken from a specification.
    static let prediction       = rgb(0x24E024)
    /// Map country borders. Drawn dashed as well as lighter: at the same weight as a coast a
    /// border reads as one, and the St Lawrence and the 49th parallel are not the same thing.
    static let border           = rgb(0x44607F)
    /// Runway tarmac, drawn once the zoom is close enough for a runway to be longer than a
    /// few points. Pale, because at that zoom it is the brightest thing on the sheet.
    static let runway           = rgb(0x8EA6BE)
    /// Controlled airspace, in the colours a VFR chart uses: Class B solid blue, Class C
    /// magenta, Class D blue and dashed. Not ForeFlight's own greys — these are the ones a
    /// pilot already reads without having to learn them.
    static let airspaceB        = rgb(0x4A9BE8)
    static let airspaceC        = rgb(0xC85AA8)
    static let airspaceD        = rgb(0x6FA8DC)
    /// The two openAIP brings that the FAA's table has no equivalent of. Class A is the
    /// airspace above a European TMA and is drawn as the blues are; Class E is the faded
    /// magenta a sectional uses for it.
    static let airspaceA        = rgb(0x3D7FC0)
    static let airspaceE        = rgb(0xA06A92)
    /// Prohibited, restricted and danger areas: red, because they are the one thing on this
    /// layer that is about staying out rather than talking to someone.
    static let airspaceDanger   = rgb(0xD9534F)
    /// The lines painted on the airport's own ground, at the closest zoom there is. The
    /// tarmac under them is Apple's photograph, so the only colours left here are paint:
    /// taxiway centrelines are yellow on every airfield on earth.
    /// The runway itself: near-black, the full width of the concrete. A ground chart
    /// draws a runway as a solid band so that it reads as a runway before any of the paint
    /// on it does, and a photograph of one, grey among grey taxiways, does not.
    static let runwaySurface   = rgb(0x26282C)
    static let runwayMarking   = rgb(0xF2F4F7)
    static let taxiLine        = rgb(0xE8C33A)
    /// The bar you hold short at, and its name. Red, the way a ground chart draws a
    /// holding position: it is the one line on the airport you must not cross without
    /// being told to, and red is the colour that says so.
    static let holdShort       = rgb(0xE5383B)
    /// The orange some airports paint on their aprons, in X-Plane's paint.
    static let paintOrange     = rgb(0xE8873A)
    static let stand           = rgb(0xBFD0E0)

    /// The colour a kind of airspace is drawn in, so the map and the Layers panel cannot
    /// disagree about what a chip means.
    static func airspace(_ klass: AirspaceClass) -> NSColor {
        switch klass {
        case .a: return airspaceA
        case .b: return airspaceB
        case .c: return airspaceC
        case .d: return airspaceD
        case .e: return airspaceE
        case .prohibited, .restricted, .danger: return airspaceDanger
        }
    }

    /// Internal borders — states, provinces — fainter than a frontier between countries.
    static let stateBorder      = rgb(0x35506B)
    /// The names of towns.
    static let place            = rgb(0x9FB3C8)

    /// The "not for real-world navigation" red. Brighter than the system red, which goes
    /// muddy at caption sizes against this navy.
    static let warning          = rgb(0xFF5A5A)

    /// The loaded flight: its legs, its fixes and the fields at either end.
    ///
    /// Magenta because that is what a flight-planned track is on every navigation display
    /// and every chart that draws one — the accent blue it used to be is the colour of the
    /// app's own furniture, and a route is not furniture.
    static let route            = rgb(0xE04FD4)
    /// The SID and STAR legs of the route, in the orange the map's own caption promises.
    static let procedure        = rgb(0xFF9F0A)
    /// Names and markers that are not the flight's own. A fixed light grey rather than the
    /// system's secondary label colour, because it is drawn off the main thread, where a
    /// colour that depends on the appearance has no appearance to depend on.
    static let mapSecondary     = NSColor(white: 0.86, alpha: 0.72)

    /// The four flight categories. Not a palette anyone gets to choose: green, blue, red and
    /// magenta are what every briefing map has meant by them for decades, and a chart using
    /// its own would be worse than one using none.
    static let categoryVFR      = rgb(0x3FBF57)
    static let categoryMVFR     = rgb(0x4A9BE8)
    static let categoryIFR      = rgb(0xE04A4A)
    static let categoryLIFR     = rgb(0xD44ED4)

    static func flight(_ category: FlightCategory) -> NSColor {
        switch category {
        case .vfr: return categoryVFR
        case .mvfr: return categoryMVFR
        case .ifr: return categoryIFR
        case .lifr: return categoryLIFR
        }
    }

    /// A tint per chart category, matching the colour coding Navigraph Charts uses on its own
    /// tab strip. Bright enough to read as a label on the navy, and dark text sits on top of
    /// them when a tab is selected.
    static func category(_ category: ChartCategory) -> NSColor {
        switch category {
        case .arrival:   return rgb(0x5BD98A)
        case .approach:  return rgb(0xF5A33C)
        case .airport:   return rgb(0x30B8F0)
        case .departure: return rgb(0xB98BF5)
        case .reference: return rgb(0xC2D0DE)
        }
    }
}

extension ChartCategory {
    var tint: Color { Color(nsColor: Theme.category(self)) }
}

extension Font {
    /// The floor for type in the app: nothing is set smaller than this.
    ///
    /// 10.5 rather than `.caption`, which resolves to 10 on macOS and was the smallest thing
    /// here until a set of hand-picked 9-point labels made it smaller still. Named rather than
    /// written out at each site so the floor is one number to change and nothing can quietly
    /// slip under it.
    ///
    /// These are worked out each time they are asked for, not kept, because the face is a
    /// setting: see `Typeface`.
    static var ngSmall: Font { .ng(size: 10.5) }
    /// The credits in the corner of the map, and nothing else. Its own size so that making
    /// it smaller does not shrink every caption in the app with it.
    static var ngCredit: Font { .ng(size: 5) }
    static var ngSmallMedium: Font { .ng(size: 10.5, weight: .medium) }
    static var ngSmallBold: Font { .ng(size: 10.5, weight: .semibold) }
    static var ngSmallMono: Font { .ng(size: 10.5, design: .monospaced) }

    /// Writing at a size, in whichever face the app is set in. In B612 Mono the design asked
    /// for makes no difference: it is monospaced already.
    static func ng(size: CGFloat, weight: Weight = .regular, design: Design = .default) -> Font {
        guard Typeface.shared.isB612Mono else {
            return .system(size: size, weight: weight, design: design)
        }
        return .custom(Typeface.face(for: weight), fixedSize: size * Typeface.scale)
    }

    /// One of the system's text styles, in whichever face the app is set in: in B612 Mono at
    /// the size macOS gives the style, and bold for a headline, as macOS sets it.
    static func ng(_ style: TextStyle, weight: Weight? = nil, design: Design? = nil) -> Font {
        guard Typeface.shared.isB612Mono else {
            return .system(style, design: design, weight: weight)
        }
        let size = NSFont.preferredFont(forTextStyle: style.appKit).pointSize
        return .custom(Typeface.face(for: weight ?? (style == .headline ? .bold : .regular)),
                       fixedSize: size * Typeface.scale)
    }
}

private extension Font.TextStyle {
    var appKit: NSFont.TextStyle {
        switch self {
        case .largeTitle: return .largeTitle
        case .title: return .title1
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .subheadline: return .subheadline
        case .callout: return .callout
        case .footnote: return .footnote
        case .caption: return .caption1
        case .caption2: return .caption2
        default: return .body
        }
    }
}

extension Color {
    static let ngWindow      = Color(nsColor: Theme.windowBackground)
    static let ngPanel       = Color(nsColor: Theme.panel)
    static let ngPanelRaised = Color(nsColor: Theme.panelRaised)
    static let ngSeparator   = Color(nsColor: Theme.separator)
    static let ngAccent      = Color(nsColor: Theme.accent)
    static let ngAccentText  = Color(nsColor: Theme.accentText)
    static let ngChartSelection = Color(nsColor: Theme.chartSelection)
    static let ngWarning     = Color(nsColor: Theme.warning)
    /// Worth a second look: an old chart, an out-of-date cycle, a report gone quiet, a fetch
    /// that failed. The system's orange, the caution macOS itself uses; named so that what it
    /// means is said once rather than at every place it is used.
    static let ngCaution     = Color(nsColor: .systemOrange)
    /// Text and glyphs on a filled selection — the open chart's row, a chosen tab — which
    /// macOS sets in white.
    static let ngOnAccent    = Color(nsColor: .alternateSelectedControlTextColor)
}
