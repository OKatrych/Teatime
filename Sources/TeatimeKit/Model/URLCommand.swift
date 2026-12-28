import Foundation

/// `teatime:///activate?minutes=5&mode=strong`, `teatime:///deactivate`, `teatime:///toggle`
package nonisolated enum URLCommand: Equatable {
    /// Nil values mean "use what is selected in the panel".
    case activate(Steep?, Brew?)
    case deactivate
    case toggle

    private static let longestSession: TimeInterval = 365 * 24 * 60 * 60

    package init?(_ url: URL) {
        guard url.scheme?.lowercased() == "teatime",
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        // Accept both teatime:///toggle and teatime://toggle.
        let host = parts.host ?? ""
        let action = host.isEmpty ? parts.path.trimmingCharacters(in: ["/"]) : host

        switch action.lowercased() {
        case "deactivate": self = .deactivate
        case "toggle": self = .toggle
        case "activate":
            var steep: Steep?
            var brew: Brew?
            for item in parts.queryItems ?? [] {
                let value = item.value ?? ""
                switch item.name.lowercased() {
                case "seconds", "minutes", "hours":
                    let unit = ["seconds": 1.0, "minutes": 60, "hours": 3600][item.name.lowercased()]!
                    guard let amount = Double(value), amount > 0,
                        amount * unit <= Self.longestSession
                    else { return nil }
                    steep = .seconds((amount * unit).rounded(.up))
                case "mode":
                    guard let mode = Brew(rawValue: value.lowercased()) else { return nil }
                    brew = mode
                default: break
                }
            }
            self = .activate(steep, brew)
        default: return nil
        }
    }
}
