#if canImport(Vision)
import Foundation
import SkydiveCore

public enum ScreenDiffEngine {
    /// Compares two observations by element label. Position changes are ignored on purpose: pages
    /// scroll and animations move pixels without changing what the user can act on.
    public static func diff(before: Observation, after: Observation) -> ScreenDiff {
        let beforeLabels = Set(before.elements.map { $0.label.lowercased() })
        let afterLabels = Set(after.elements.map { $0.label.lowercased() })
        let appearedLabels = afterLabels.subtracting(beforeLabels)
        let disappearedLabels = beforeLabels.subtracting(afterLabels)
        let appeared = after.elements.filter { appearedLabels.contains($0.label.lowercased()) }
        let disappeared = before.elements.filter { disappearedLabels.contains($0.label.lowercased()) }
        return ScreenDiff(
            appeared: appeared,
            disappeared: disappeared,
            unchangedCount: beforeLabels.intersection(afterLabels).count
        )
    }

    public static func signature(_ observation: Observation) -> String {
        observation.elements.map { "\($0.label.lowercased())@\(Int($0.frame.y * 100))" }.joined(separator: "|")
    }
}
#endif
