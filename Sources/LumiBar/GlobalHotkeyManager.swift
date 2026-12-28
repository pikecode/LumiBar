import Carbon
import Foundation
import LumiBarCore

/// Carbon-based global hotkey manager with conflict reporting.
final class GlobalHotkeyManager {
    enum HotkeyAction: UInt32 {
        case toggleExpand = 1
        case openSearch = 2
        case toggleAlwaysHidden = 3
    }

    var onAction: ((HotkeyAction) -> Void)?
    var onConflict: ((HotkeyAction, ShortcutModel) -> Void)?

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private let signature: OSType = 0x4C4D4252 // 'LMBR'

    init() {
        installHandler()
    }

    deinit {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    func register(settings: BarSettings) {
        unregisterAll()
        registerHotkey(action: .toggleExpand, shortcut: settings.toggleShortcut)
        registerHotkey(action: .openSearch, shortcut: settings.searchShortcut)
        registerHotkey(action: .toggleAlwaysHidden, shortcut: settings.alwaysHiddenShortcut)
    }

    func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, let action = HotkeyAction(rawValue: hotKeyID.id) else {
                    return OSStatus(eventNotHandledErr)
                }
                DispatchQueue.main.async {
                    manager.onAction?(action)
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )
    }

    private func registerHotkey(action: HotkeyAction, shortcut: ShortcutModel) {
        guard shortcut.isValid else { return }
        let hotKeyID = EventHotKeyID(signature: signature, id: action.rawValue)
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr, let hotKeyRef {
            hotKeyRefs[action.rawValue] = hotKeyRef
        } else {
            onConflict?(action, shortcut)
        }
    }
}
