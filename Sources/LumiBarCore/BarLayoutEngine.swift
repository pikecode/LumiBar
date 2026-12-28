import Foundation

/// Deterministic state machine governing menu bar dividers, floating bar, always-hidden peek, and auto-collapse.
public final class BarLayoutEngine {
    public static let collapsedDividerLength: Double = 10_000
    public static let expandedDividerLength: Double = 22

    public struct DividerWidths: Equatable, Sendable {
        public let hiddenDividerLength: Double
        public let alwaysHiddenDividerLength: Double

        public init(hiddenDividerLength: Double, alwaysHiddenDividerLength: Double) {
            self.hiddenDividerLength = hiddenDividerLength
            self.alwaysHiddenDividerLength = alwaysHiddenDividerLength
        }
    }

    public struct State: Equatable, Sendable {
        public var phase: BarPhase
        public var isHovering: Bool
        public var elapsedSinceExpand: TimeInterval
        public var openedByOptionKey: Bool
        public var isEditingDividers: Bool
        public var isSearchOpen: Bool

        public init(
            phase: BarPhase = .collapsed,
            isHovering: Bool = false,
            elapsedSinceExpand: TimeInterval = 0,
            openedByOptionKey: Bool = false,
            isEditingDividers: Bool = false,
            isSearchOpen: Bool = false
        ) {
            self.phase = phase
            self.isHovering = isHovering
            self.elapsedSinceExpand = elapsedSinceExpand
            self.openedByOptionKey = openedByOptionKey
            self.isEditingDividers = isEditingDividers
            self.isSearchOpen = isSearchOpen
        }
    }

    public private(set) var state: State

    public init(initialState: State = State()) {
        self.state = initialState
    }

    /// Computes the target lengths for both menu bar divider `NSStatusItem`s.
    /// Keeping `alwaysHiddenDividerLength` at `expandedDividerLength` while collapsed preserves
    /// distinct off-screen X ranges so `alwaysHidden` and `hidden` items remain accurately partitioned.
    public var dividerWidths: DividerWidths {
        switch state.phase {
        case .collapsed, .expandedFloatingBar:
            return DividerWidths(
                hiddenDividerLength: Self.collapsedDividerLength,
                alwaysHiddenDividerLength: Self.expandedDividerLength
            )
        case .expandedInline:
            return DividerWidths(
                hiddenDividerLength: Self.expandedDividerLength,
                alwaysHiddenDividerLength: Self.collapsedDividerLength
            )
        case .expandedAlwaysHidden:
            return DividerWidths(
                hiddenDividerLength: Self.expandedDividerLength,
                alwaysHiddenDividerLength: Self.expandedDividerLength
            )
        }
    }

    /// Resolves whether expansion should use the floating bar or inline menu bar.
    public func resolvedExpandedPhase(
        hasNotch: Bool,
        permissions: PermissionSnapshot,
        settings: BarSettings
    ) -> BarPhase {
        let wantsFloating: Bool
        switch settings.displayMode {
        case .auto:
            wantsFloating = hasNotch
        case .floatingBar:
            wantsFloating = true
        case .inline:
            wantsFloating = false
        }

        if wantsFloating && permissions.canUseFloatingBar {
            return .expandedFloatingBar
        }
        return .expandedInline
    }

    public func toggleExpand(
        hasNotch: Bool,
        permissions: PermissionSnapshot,
        settings: BarSettings
    ) {
        if state.phase == .collapsed {
            expand(hasNotch: hasNotch, permissions: permissions, settings: settings)
        } else {
            collapse()
        }
    }

    public func expand(
        hasNotch: Bool,
        permissions: PermissionSnapshot,
        settings: BarSettings
    ) {
        state.phase = resolvedExpandedPhase(
            hasNotch: hasNotch,
            permissions: permissions,
            settings: settings
        )
        state.elapsedSinceExpand = 0
        state.openedByOptionKey = false
    }

    public func collapse() {
        state.phase = .collapsed
        state.elapsedSinceExpand = 0
        state.isHovering = false
        state.openedByOptionKey = false
        state.isEditingDividers = false
    }

    public func toggleAlwaysHidden() {
        if state.phase == .expandedAlwaysHidden {
            collapse()
        } else {
            state.phase = .expandedAlwaysHidden
            state.elapsedSinceExpand = 0
            state.openedByOptionKey = false
            state.isEditingDividers = false
        }
    }

    /// Expands both dividers inline in the menu bar (even on notched screens) so the user can ⌘-drag icons.
    public func expandInlineForEditing() {
        state.phase = .expandedAlwaysHidden
        state.elapsedSinceExpand = 0
        state.openedByOptionKey = false
        state.isEditingDividers = true
    }

    public func optionKeyChanged(isPressed: Bool, settings: BarSettings) {
        guard settings.showAlwaysHiddenWithOptionKey else { return }
        if isPressed {
            if state.phase == .collapsed {
                state.phase = .expandedAlwaysHidden
                state.elapsedSinceExpand = 0
                state.openedByOptionKey = true
            }
        } else if state.openedByOptionKey && state.phase == .expandedAlwaysHidden {
            collapse()
        }
    }

    public func setHovering(_ hovering: Bool) {
        state.isHovering = hovering
        if !hovering {
            state.elapsedSinceExpand = 0
        }
    }

    public func tick(elapsed: TimeInterval, settings: BarSettings) {
        guard state.phase != .collapsed else { return }
        guard !state.isHovering else { return }
        guard !state.openedByOptionKey else { return }
        guard !state.isEditingDividers else { return }
        guard let limit = settings.autoCollapseDelay.timeInterval else { return }

        state.elapsedSinceExpand += max(0, elapsed)
        if state.elapsedSinceExpand >= limit {
            collapse()
        }
    }

    public func screenConfigurationChanged(
        hasNotch: Bool,
        permissions: PermissionSnapshot,
        settings: BarSettings
    ) {
        guard state.phase == .expandedFloatingBar || state.phase == .expandedInline else { return }
        state.phase = resolvedExpandedPhase(
            hasNotch: hasNotch,
            permissions: permissions,
            settings: settings
        )
    }

    public func openSearch() {
        state.isSearchOpen = true
    }

    public func closeSearch() {
        state.isSearchOpen = false
    }
}
