import Foundation

/// Ghostgram settings menu display mode.
///
/// Full mode shows every section of the settings menu. Guest mode ("Гост") leaves only
/// Ghostgram's own features: ghost mode, anti-delete, delayed sending and bookmarks.
public enum GGMenuMode {
    public static let guestMode = GGSetting<Bool>("menu.guestMode", default: false, flags: [.noExport])
}
