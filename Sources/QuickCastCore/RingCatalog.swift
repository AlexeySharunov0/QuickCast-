import Foundation

/// Builds the rings from the master ``ActionCatalog``, honoring the user's enabled-action
/// preferences. Every listed action has a real handler.
public enum RingCatalog {
    public static func ring(for type: FileType) -> RingDefinition {
        let items = ActionCatalog.specs(for: type)
            .filter { SettingsStore.shared.isEnabled($0.kind) }
            .map { RingItem(title: L10n.actionTitle($0.kind, fallback: $0.title), symbol: $0.symbol, action: $0.kind) }
        return RingDefinition(kind: .context(type), items: items)
    }

    public static var quickTools: RingDefinition {
        let items = ActionCatalog.quickToolsSpecs
            .filter { SettingsStore.shared.isEnabled($0.kind) }
            .map { RingItem(title: L10n.actionTitle($0.kind, fallback: $0.title), symbol: $0.symbol, action: $0.kind) }
        return RingDefinition(kind: .quickTools, items: items)
    }
}
