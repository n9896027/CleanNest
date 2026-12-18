import CleanNestCore
import CleanNestThermalContract

enum ThermalCurveChoice: String, CaseIterable, Identifiable {
    case quiet
    case balanced
    case strong
    case custom

    var id: String { rawValue }

    var curve: ThermalControlCurve {
        switch self {
        case .quiet: return .quiet
        case .balanced, .custom: return .balanced
        case .strong: return .strongCooling
        }
    }

    var titleKey: String {
        switch self {
        case .quiet: return "安静"
        case .balanced: return "均衡"
        case .strong: return "强冷"
        case .custom: return "自定义"
        }
    }
}
