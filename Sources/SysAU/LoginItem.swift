import AppKit
import ServiceManagement

/// Indítás bejelentkezéskor (macOS login item). Ilyenkor a SysAU csak a menüsorban indul, ablak nélkül.
@MainActor
final class LoginItem: ObservableObject {
    static let shared = LoginItem()
    @Published private(set) var enabled = SMAppService.mainApp.status == .enabled
    @Published private(set) var needsApproval = SMAppService.mainApp.status == .requiresApproval

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            dlog("Login item hiba: \(error.localizedDescription)")
        }
        refresh()
        if needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func refresh() {
        enabled = SMAppService.mainApp.status == .enabled
        needsApproval = SMAppService.mainApp.status == .requiresApproval
    }

    /// A rendszer bejelentkezéskor indította-e az appot
    static var launchedAtLogin: Bool {
        guard let ev = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return ev.eventID == kAEOpenApplication &&
            ev.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
