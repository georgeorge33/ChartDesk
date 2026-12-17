import Combine
import Foundation

/// Offers to file charts waiting in the download folder, and does it unless told not to.
///
/// The offer stands for ten seconds. That is the shape you asked for, and what an unattended
/// countdown can do is bounded: it moves charts into the library a moment before you would
/// have clicked, and a chart you already have is replaced with the old copy going to the Trash
/// rather than deleted, so nothing is lost that cannot be put back. It still shows what it is
/// about to do, and "Not Now" stops it for the rest of the launch.
@MainActor
final class ImportController: ObservableObject {

    /// Seconds the offer stands before it goes ahead on its own.
    static let grace = 10

    @Published private(set) var waiting: [WaitingChart] = []
    @Published private(set) var secondsLeft = ImportController.grace
    @Published private(set) var report: String?
    @Published private(set) var trouble: ChartImporter.Trouble?

    @Published var importOnLaunch: Bool {
        didSet { UserDefaults.standard.set(importOnLaunch, forKey: DefaultsKey.importOnLaunch) }
    }

    private var libraryRoot: URL?
    private var onFinish: (() -> Void)?
    private var ticker: AnyCancellable?
    private var didCheckThisLaunch = false

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [DefaultsKey.importOnLaunch: true])
        importOnLaunch = defaults.bool(forKey: DefaultsKey.importOnLaunch)
    }

    /// Called once the app is actually on screen, so the ten seconds are ten seconds you can
    /// see rather than part of them passing behind the startup screen.
    func checkOnLaunch(libraryRoot root: URL, onFinish finish: @escaping () -> Void) {
        guard importOnLaunch, !didCheckThisLaunch else { return }
        didCheckThisLaunch = true
        look(libraryRoot: root, onFinish: finish)
    }

    /// The same check, asked for from the sidebar or the menu. It answers even when there is
    /// nothing to do, and when there is, it makes the same ten-second offer as a launch does —
    /// the banner counts down either way, so the countdown it shows is never a fiction.
    func checkNow(libraryRoot root: URL, onFinish finish: @escaping () -> Void) {
        look(libraryRoot: root, onFinish: finish) { [weak self] charts, trouble in
            guard let self = self, charts.isEmpty, trouble == nil else { return }
            self.report = "No charts are waiting in "
                + "\(ChartImporter.downloadsFolder.lastPathComponent)."
        }
    }

    /// Reads the folder off the main thread, which is not an optimisation.
    ///
    /// The first read of `~/Downloads` is what makes macOS put its permission dialog up, and
    /// that call does not return until the dialog is answered. On the main thread that freezes
    /// the window behind it: splash, spinner and all, until you notice the dialog and click.
    private func look(libraryRoot root: URL,
                      onFinish finish: @escaping () -> Void,
                      then report: (([WaitingChart], ChartImporter.Trouble?) -> Void)? = nil) {
        libraryRoot = root
        onFinish = finish
        let folder = ChartImporter.downloadsFolder

        DispatchQueue.global(qos: .utility).async { [weak self] in
            var found: ChartImporter.Trouble?
            let charts = ChartImporter.waiting(in: folder, trouble: &found)

            DispatchQueue.main.async {
                guard let self = self else { return }
                self.trouble = found
                self.waiting = charts
                report?(charts, found)

                guard !charts.isEmpty else { return }
                self.secondsLeft = Self.grace
                self.ticker = Timer.publish(every: 1, on: .main, in: .common)
                    .autoconnect()
                    .sink { [weak self] _ in self?.tick() }
            }
        }
    }

    private func tick() {
        guard secondsLeft > 0 else { return }
        secondsLeft -= 1
        if secondsLeft == 0 { performImport() }
    }

    func performImport() {
        stopCounting()
        guard let root = libraryRoot, !waiting.isEmpty else { return }

        // Off the main thread for the same reason as the read, and because a library in
        // iCloud can make a move wait on the network.
        let charts = waiting
        waiting = []
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = ChartImporter.move(charts, into: root)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.report = self.describe(outcome)
                if !outcome.imported.isEmpty || !outcome.replaced.isEmpty { self.onFinish?() }
            }
        }
    }

    /// Left alone for this launch. Deliberately not remembered: the charts are still there next
    /// time, and a decision to skip them once is not a decision to skip them for ever.
    func dismiss() {
        stopCounting()
        waiting = []
    }

    func clearReport() {
        report = nil
        trouble = nil
    }

    private func stopCounting() {
        ticker?.cancel()
        ticker = nil
    }

    private func describe(_ outcome: ChartImporter.Outcome) -> String {
        var parts: [String] = []
        let filed = outcome.imported.count + outcome.replaced.count
        if filed > 0 {
            let where_ = outcome.airports.joined(separator: ", ")
            parts.append("Imported \(filed) " + (filed == 1 ? "chart" : "charts") + " into \(where_)")
        }
        if !outcome.replaced.isEmpty {
            parts.append("replacing \(outcome.replaced.count) you already had")
        }
        if !outcome.kept.isEmpty {
            parts.append("left \(outcome.kept.count) downloaded twice")
        }
        if !outcome.failed.isEmpty {
            parts.append("could not move \(outcome.failed.count)")
        }
        var text = parts.isEmpty ? "Nothing to import." : parts.joined(separator: ", ") + "."
        if !outcome.replaced.isEmpty {
            text += outcome.replaced.count == 1 ? " The one it replaced is in the Trash."
                                                : " The ones it replaced are in the Trash."
        }
        return text
    }
}
