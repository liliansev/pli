import PliKit
import SwiftUI

/// Les commandes suivent la fenêtre au premier plan, même quand le clavier est dans un champ.
struct ComposeActions {
    var id: UUID
    var focus: @MainActor (Destination) -> Void
    var attach: @MainActor () -> Void
    var close: @MainActor () -> Void
    var discard: @MainActor () -> Void
    enum Destination { case to, cc, bcc, subject, body }
}

extension AppModel {
    var canCycle: Bool {
        settingsInFront || (isFront && box != nil && !isCovered && !showsFilters && question == nil && box?.sorting == nil)
    }

    @discardableResult
    func cycle(_ step: Int) -> Bool {
        guard let window = NSApp.keyWindow, window.attachedSheet == nil, canCycle else { return false }
        if (window.tabbedWindows?.count ?? 0) > 1 {
            if step > 0 { window.selectNextTab(nil) } else { window.selectPreviousTab(nil) }
        } else if settingsInFront {
            if let next = SettingsTab.allCases.cycling(from: settingsTab, by: step) { settingsTab = next }
        } else if window.identifier?.rawValue == "main" {
            pointer.park()
            box?.cycleSidebar(by: step)
            focusList += 1
        } else { return false }
        return true
    }
}

private extension Array where Element: Equatable {
    /// Depuis une recherche ou un dossier, partir du premier (ou du dernier) onglet.
    func cycling(from current: Element?, by step: Int) -> Element? {
        guard let current, let index = firstIndex(of: current) else { return step > 0 ? first : last }
        return self[(index + count + step) % count]
    }
}

extension Mailbox {
    var topLines: [SideLine] { sideLines.filter { $0 != .todos && $0 != .contacts } }

    var sidebarSelection: String? {
        isHome ? SideLine.home.rawValue : isSearching ? nil : splits ? shelf.sidebarID : view
    }

    var visibleCategories: [Shelf] {
        shown(Array(sideShelves.dropFirst()), in: .news) { $0.sidebarID == sidebarSelection }
    }

    func chooseSidebarItem(_ id: String) {
        if id == SideLine.home.rawValue { goHome() }
        else if let shelf = Shelf.allCases.first(where: { $0.sidebarID == id }) { setView(Folder.inbox.rawValue, shelf) }
        else { setView(id) }
    }

    func cycleSidebar(by step: Int) {
        let sections = topLines.flatMap { line in
            line == .news ? ([Shelf.news] + visibleCategories).map(\.sidebarID) : [line.rawValue]
        }
        if let next = sections.cycling(from: sidebarSelection, by: step) { chooseSidebarItem(next) }
    }
}
