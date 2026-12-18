import CleanNestThermalContract

enum ThermalHelperPeerTrust {
    static func clientRequirement() -> String? {
        ThermalHelperTrust.productionRequirement(bundleID: ThermalHelperTrust.clientBundleID)
    }

    static let helperBundleID = ThermalHelperTrust.helperBundleID
}
