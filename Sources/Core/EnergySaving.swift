import Combine
import Foundation

/// Whether the clock faces should save energy: while macOS Low Power Mode is on or the Mac runs hot
/// (thermal state serious or critical). It is automatic and never changes the user's options: live
/// faces read it as `ticMacEnergySaving` and then do less work (shorter flips, no decorative
/// animation, minute ticks where no seconds are shown).
@MainActor
public final class EnergySaving: ObservableObject {
    public static let shared = EnergySaving()

    @Published public private(set) var isActive: Bool

    /// Replaces the system's state while set, so that tests and reviews can see the energy-saving
    /// faces without changing the Mac's settings. nil follows the system again.
    public var simulatedState: Bool? {
        didSet { update() }
    }

    private var subscription: AnyCancellable?

    private init() {
        isActive = Self.systemNeedsSaving
        let center = NotificationCenter.default
        // ProcessInfo posts these on any thread.
        subscription = center.publisher(for: .NSProcessInfoPowerStateDidChange)
            .merge(with: center.publisher(for: ProcessInfo.thermalStateDidChangeNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
    }

    private func update() {
        let active = simulatedState ?? Self.systemNeedsSaving
        if active != isActive { isActive = active }
    }

    private static var systemNeedsSaving: Bool {
        let info = ProcessInfo.processInfo
        let isHot = info.thermalState == .serious || info.thermalState == .critical
        return info.isLowPowerModeEnabled || isHot
    }
}
