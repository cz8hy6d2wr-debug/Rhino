import Foundation
import StrandAnalytics
#if os(iOS)
import UIKit
#endif

@MainActor
final class DisplayPerformanceMonitor {

    static let shared = DisplayPerformanceMonitor()
    private init() {}

    static let hitchThresholdMs: Double = 33

    static let windowFrames = 60

    var emit: ((String) -> Void)?

    var dataVolumeProvider: (() async -> DataVolume?)?

    private var running = false

    private var lastFrameTimestamp: CFTimeInterval = 0
    private var windowDurationsMs: [Double] = []
    private var windowHitches = 0
    private var windowWorstMs: Double = 0

    private var memoryPeakMB: Double = 0

    #if os(iOS)
    private var displayLink: CADisplayLink?
    #endif

    var isRunning: Bool { running }

    func start() {
        guard !running else { return }
        running = true
        resetWindow()
        lastFrameTimestamp = 0
        memoryPeakMB = 0
        sampleMemory()
        emitDeviceMetrics()
        emitDataVolume()
        observeAppLifecycle()
        attachLink()
    }

    private func attachLink() {
        #if os(iOS)
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(onFrame(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        #endif
    }

    private func detachLink() {
        #if os(iOS)
        displayLink?.invalidate()
        displayLink = nil
        #endif
    }

    func stop() {
        guard running else { return }
        running = false
        detachLink()
        stopObservingAppLifecycle()

        flushWindow()
        emit?(DisplayTrace.memoryHighWaterLine(peakMB: memoryPeakMB))
    }

    private var lifecycleObservers: [NSObjectProtocol] = []

    private func observeAppLifecycle() {
        #if os(iOS)
        guard lifecycleObservers.isEmpty else { return }
        let center = NotificationCenter.default
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { DisplayPerformanceMonitor.shared.handleDidEnterBackground() }
            })
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { DisplayPerformanceMonitor.shared.handleWillEnterForeground() }
            })
        #endif
    }

    private func stopObservingAppLifecycle() {
        for o in lifecycleObservers { NotificationCenter.default.removeObserver(o) }
        lifecycleObservers.removeAll()
    }

    func handleDidEnterBackground() {
        guard running else { return }
        detachLink()
        flushWindow()
        lastFrameTimestamp = 0
    }

    func handleWillEnterForeground() {
        guard running else { return }
        lastFrameTimestamp = 0
        attachLink()
    }

    #if os(iOS)
    @objc private func onFrame(_ link: CADisplayLink) {
        foldFrame(timestamp: link.timestamp)
    }
    #endif

    private func foldFrame(timestamp: CFTimeInterval) {
        guard running else { return }
        defer { lastFrameTimestamp = timestamp }
        guard lastFrameTimestamp > 0 else { return }
        let durationMs = (timestamp - lastFrameTimestamp) * 1000.0
        guard durationMs > 0, durationMs < 5_000 else { return }
        windowDurationsMs.append(durationMs)
        if durationMs > Self.hitchThresholdMs { windowHitches += 1 }
        if durationMs > windowWorstMs { windowWorstMs = durationMs }
        if windowDurationsMs.count >= Self.windowFrames {
            sampleMemory()
            flushWindow()
        }
    }

    private func flushWindow() {
        guard !windowDurationsMs.isEmpty else { return }
        let stats = DisplayPerformanceMonitor.windowStats(durationsMs: windowDurationsMs)
        emit?(DisplayTrace.frameSummaryLine(
            frames: windowDurationsMs.count,
            meanMs: stats.mean, p95Ms: stats.p95,
            hitches: windowHitches, worstMs: windowWorstMs,
            hitchThresholdMs: Self.hitchThresholdMs))
        resetWindow()
    }

    private func resetWindow() {
        windowDurationsMs.removeAll(keepingCapacity: true)
        windowHitches = 0
        windowWorstMs = 0
    }

    static func windowStats(durationsMs: [Double]) -> (mean: Double, p95: Double) {
        guard !durationsMs.isEmpty else { return (0, 0) }
        let mean = durationsMs.reduce(0, +) / Double(durationsMs.count)
        let sorted = durationsMs.sorted()

        let idx = Int((0.95 * Double(sorted.count)).rounded(.up))
        let p95 = sorted[min(idx, sorted.count - 1)]
        return (mean, p95)
    }

    private func sampleMemory() {
        if let mb = Self.residentFootprintMB(), mb > memoryPeakMB { memoryPeakMB = mb }
    }

    static func residentFootprintMB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }

    func emitDeviceMetrics() {
        emit?(DisplayTrace.deviceMetricsLine(Self.readMetrics()))
    }

    private func emitDataVolume() {
        guard let dataVolumeProvider, emit != nil else { return }
        Task { [weak self] in
            let volume = await dataVolumeProvider()
            await MainActor.run {
                guard let self, let volume else { return }
                self.emit?(DisplayTrace.dataVolumeLine(volume))
            }
        }
    }

    static func readMetrics() -> DisplayMetrics {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene?.keyWindow ?? scene?.windows.first
        let traits = window?.traitCollection ?? UITraitCollection.current
        let insets = window?.safeAreaInsets ?? .zero
        let bounds = window?.bounds.size ?? scene?.screen.bounds.size ?? .zero
        let scale = scene?.screen.scale ?? UIScreen.main.scale
        let portrait = (scene?.interfaceOrientation.isPortrait) ?? (bounds.height >= bounds.width)
        return DisplayMetrics(
            horizontalSizeClass: sizeClassName(traits.horizontalSizeClass),
            verticalSizeClass: sizeClassName(traits.verticalSizeClass),
            widthPt: Double(bounds.width), heightPt: Double(bounds.height), scale: Double(scale),
            safeTop: Double(insets.top), safeBottom: Double(insets.bottom),
            safeLeading: Double(insets.left), safeTrailing: Double(insets.right),
            dynamicType: contentSizeName(traits.preferredContentSizeCategory),
            orientation: portrait ? "portrait" : "landscape",
            theme: traits.userInterfaceStyle == .dark ? "dark" : "light")
    }

    #if os(iOS)
    private static func sizeClassName(_ c: UIUserInterfaceSizeClass) -> String? {
        switch c {
        case .compact: return "compact"
        case .regular: return "regular"
        default: return nil
        }
    }

    private static func contentSizeName(_ c: UIContentSizeCategory) -> String {
        switch c {
        case .extraSmall: return "XS"
        case .small: return "S"
        case .medium: return "M"
        case .large: return "L"
        case .extraLarge: return "XL"
        case .extraExtraLarge: return "XXL"
        case .extraExtraExtraLarge: return "XXXL"
        case .accessibilityMedium: return "AX1"
        case .accessibilityLarge: return "AX2"
        case .accessibilityExtraLarge: return "AX3"
        case .accessibilityExtraExtraLarge: return "AX4"
        case .accessibilityExtraExtraExtraLarge: return "AX5"
        default: return "L"
        }
    }
    #endif
}

