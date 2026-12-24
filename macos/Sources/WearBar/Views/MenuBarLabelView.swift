import SwiftUI

struct MenuBarLabelView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var config: AppConfig

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: iconName)
            if let text = statusText {
                Text(text)
                    .monospacedDigit()
            }
        }
    }

    private var iconName: String {
        switch store.authState {
        case .restoring:
            return "clock.arrow.circlepath"
        case .missingCredentials, .expired401, .keychainUnavailable:
            return "exclamationmark.triangle"
        case .authenticated:
            return "heart.text.square"
        }
    }

    private var statusText: String? {
        guard store.authState == .authenticated else { return nil }
        guard let snap = store.snapshot else { return store.isLoading ? "…" : nil }

        let night = snap.sleepRecord(forDay: HealthFormat.dayKey(Date()))
        switch config.menuBarDisplayMode {
        case .compact:
            if let score = night?.sleepScore {
                return "\(score)"
            }
            return nil
        case .sleepScore:
            let score = night?.sleepScore.map(String.init) ?? "--"
            let dur = HealthFormat.sleepDuration(night?.totalSleepMinutes)
            return "\(score) · \(dur)"
        case .rhrAndHrv:
            let rhr = snap.latestRHR?.avg.map { "\(Int($0.rounded()))" } ?? "--"
            let hrv = snap.latestHRV?.avg.map { "\(Int($0.rounded()))" } ?? "--"
            return "♥\(rhr) H\(hrv)"
        }
    }
}
