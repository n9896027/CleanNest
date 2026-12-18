import Foundation

/// Decides when the cluster-frequency probe is allowed to run.
///
/// Sampling stays on only while the main window or the menu-bar popover is
/// actually visible. Sleep must clear a visible popover through the same
/// rule, so closing the popover cannot leave the probe running.
public enum ThermalDetailSamplingGate {
    public static func enabled(mainWindowVisible: Bool, menuBarPopoverVisible: Bool) -> Bool {
        mainWindowVisible || menuBarPopoverVisible
    }
}
