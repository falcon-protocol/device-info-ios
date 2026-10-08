import DeviceInfoKit
import os
import UIKit

/**
 * Shows the latest device snapshot. Collection runs in the background through the library's
 * `DeviceInfoCollector`, exactly as an app should use it before ad requests; "Refresh"
 * starts a new collection and the screen updates when it completes.
 */
final class ViewController: UIViewController {
    private let collector = SharedCollector.instance
    private let textView = UITextView()
    private let logger = Logger(subsystem: "com.falconlabs.deviceinfo.sample", category: "DeviceInfoSample")
    private var lastJSON = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Device Info"
        view.backgroundColor = .systemBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Copy JSON", style: .plain, target: self, action: #selector(copyJSON)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Refresh", style: .plain, target: self, action: #selector(refresh)
        )

        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.adjustsFontForContentSizeCategory = true
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
        ])

        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: UIApplication.didBecomeActiveNotification, object: nil
        )
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        collector.latest().map(show)
        refresh()
    }

    /// A refresh already in progress makes this a no-op; its result is shown when it lands.
    @objc private func refresh() {
        collector.refresh(callbackQueue: .main) { [weak self] snapshot in
            self?.show(snapshot)
        }
    }

    @objc private func copyJSON() {
        UIPasteboard.general.string = lastJSON
    }

    private func show(_ snapshot: DeviceInfoCollector.Snapshot) {
        let text = line("collectedAtMillis", snapshot.collectedAtMillis) + "\n" +
            line("durationMillis", snapshot.durationMillis) + "\n" +
            format(snapshot.info)
        textView.text = text
        lastJSON = json(snapshot.info)
        // Also logged publicly, so values can be read from Console.app or `log stream` without looking at the
        // screen. Debugging aid of this sample only: production apps should not log device data publicly.
        for row in text.split(separator: "\n").map(String.init) {
            logger.notice("\(row, privacy: .public)")
        }
    }

    /// Labels come from the struct's own property names, so they always match the names in the code.
    private func format(_ info: DeviceInfo) -> String {
        Mirror(reflecting: info).children
            .map { line($0.label ?? "?", $0.value) }
            .joined(separator: "\n")
    }

    private func line(_ name: String, _ value: Any) -> String {
        name.padding(toLength: 20, withPad: " ", startingAt: 0) + " = " + describe(value)
    }

    /// The value without "Optional(...)"; nil is shown as "unknown".
    private func describe(_ value: Any) -> String {
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle == .optional else { return String(describing: value) }
        return mirror.children.first.map { describe($0.value) } ?? "unknown"
    }

    private func json(_ info: DeviceInfo) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(info)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
