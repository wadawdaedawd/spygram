import Foundation
import GGCore

/// Guest mode filtering for the settings menu.
///
/// In guest mode only Ghostgram's own sections survive: rows whose id starts with a guest
/// prefix (`ghostMode.`, `antiDelete.`, `sendDelay.`, `bookmarks.`) plus the tabs listed below.
/// Everything else (language, backup, account, appearance, Telegram settings…) is hidden.

func ggMenuGuestModeEnabled() -> Bool {
    return GGMenuMode.guestMode.value
}

private let ggGuestRowPrefixes: [String] = ["ghostMode.", "antiDelete.", "sendDelay.", "bookmarks."]
private let ggGuestTabPrefixes: [String] = ["ghostMode.", "antiDelete.", "bookmarks."]
private let ggGuestSectionPrefixes: [String] = ["ghostMode.", "antiDelete.", "bookmarks."]
private let ggGuestRowIDs: Set<String> = ["root.ghostMode", "root.ghostConfigure", "root.ghostScope"]

/// Tabs whose rows are Ghostgram features but whose ids do not follow the row prefixes.
private let ggGuestTabIDs: Set<String> = [
    "privacy.ghostExceptions",
    "privacy.sendDelay",
    "privacy.spoofing",
    "privacy.anonymousMode",
    "messages.antiDelete"
]

/// Sections (`.main(of:)` / `.preview(of:)` / feature sections) that live inside guest tabs.
private let ggGuestSectionIDs: Set<String> = [
    "privacy.ghostExceptions.main",
    "privacy.sendDelay.main",
    "privacy.spoofing.main",
    "privacy.anonymousMode.main",
    "messages.antiDelete.main",
    "messages.antiDelete.preview",
    "messages.antiDelete.edits",
    "messages.antiDelete.storage"
]

func ggMenuGuestAllowsTab(_ tabId: GGMenuTabID) -> Bool {
    let raw = tabId.rawValue
    if ggGuestTabIDs.contains(raw) {
        return true
    }
    return ggGuestTabPrefixes.contains(where: { raw.hasPrefix($0) })
}

func ggMenuGuestAllowsSection(_ section: GGMenuSectionID) -> Bool {
    let raw = section.rawValue
    if ggGuestSectionIDs.contains(raw) {
        return true
    }
    if ggGuestSectionPrefixes.contains(where: { raw.hasPrefix($0) }) {
        return true
    }
    // `<tab>.main` / `<tab>.preview` / `<tab>.<anything>` of a guest tab.
    if let dot = raw.lastIndex(of: ".") {
        let tabRaw = String(raw[raw.startIndex..<dot])
        if ggGuestTabIDs.contains(tabRaw) || ggGuestTabPrefixes.contains(where: { tabRaw.hasPrefix($0) }) {
            return true
        }
    }
    return false
}

func ggMenuGuestAllowsRow(_ row: GGMenuRow) -> Bool {
    if !ggMenuGuestModeEnabled() {
        return true
    }
    switch row.kind {
    case let .tab(tabId):
        return ggMenuGuestAllowsTab(tabId)
    default:
        break
    }
    let id = row.id
    if ggGuestRowIDs.contains(id) {
        return true
    }
    if id.hasPrefix("menu.link.") {
        // Link rows are hidden for tabs that are not part of guest mode.
        return false
    }
    return ggGuestRowPrefixes.contains(where: { id.hasPrefix($0) })
}
