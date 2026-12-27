import Foundation
import Observation
import RedCubeCore

/// Everything typed in the settings but not saved yet, and the only way the settings are saved.
/// It lives as long as the window, so an edit that cannot be saved waits on its page.
@MainActor @Observable final class SettingsEdits {
    enum Field: Hashable { case interval, threshold, target(UUID) }

    /// The form of a target that is not added yet.
    var newTarget: TargetDraft?
    /// The settings could not be written.
    var failure: String?
    /// Why an edit was refused; typing on clears it.
    private(set) var problems: [Field: String] = [:]
    /// Grows with every saved change.
    private(set) var savedCount = 0

    private var numbers: [Field: String] = [:]
    private var targets: [UUID: TargetDraft] = [:]
    @ObservationIgnored private let model: AppModel

    init(model: AppModel) { self.model = model }

    var hasUnsaved: Bool { newTarget != nil || !numbers.isEmpty || !targets.isEmpty }

    func number(_ field: Field) -> String { numbers[field] ?? String(saved(field)) }

    func type(_ text: String, in field: Field) {
        // Fields also report their own text back.
        guard text != number(field) else { return }
        problems[field] = nil
        numbers[field] = text == String(saved(field)) ? nil : text
    }

    func draft(of target: Target) -> TargetDraft { targets[target.id] ?? TargetDraft(target) }

    func edit(_ target: Target, _ draft: TargetDraft) {
        guard draft != self.draft(of: target) else { return }
        problems[.target(target.id)] = nil
        targets[target.id] = draft == TargetDraft(target) ? nil : draft
    }

    func revert(_ id: UUID) {
        targets[id] = nil
        problems[.target(id)] = nil
    }

    /// Saves every edit that is valid and explains the others. A new target waits for its button.
    func commit() {
        for (field, text) in numbers {
            var config = model.engine.config
            let value = Int(text.trimmingCharacters(in: .whitespaces)) ?? 0
            if field == .interval { config.intervalSeconds = value } else { config.slowThresholdMs = value }
            do { try config.validate() } catch {
                problems[field] = Texts.shared.error(error)
                continue
            }
            if value == saved(field) || save(config) { numbers[field] = nil }
        }
        for (id, draft) in targets {
            // The target can be gone by now, and its switch is saved on its own.
            guard let old = model.engine.config.targets.first(where: { $0.id == id }) else {
                revert(id)
                continue
            }
            do {
                let typed = try draft.target()
                let new = Target(id: id, name: typed.name, enabled: old.enabled, kind: typed.kind, proxy: typed.proxy)
                if new.sameContent(as: old) || change(id, { $0 = new }) { revert(id) }
            } catch {
                problems[.target(id)] = Texts.shared.error(error)
            }
        }
    }

    /// Returns the id of the added target.
    func add() -> UUID? {
        guard let target = try? newTarget?.target() else { return nil }
        guard change({ $0.targets.append(target) }) else { return nil }
        newTarget = nil
        return target.id
    }

    @discardableResult func change(_ id: UUID, _ edit: (inout Target) -> Void) -> Bool {
        change { config in
            guard let index = config.targets.firstIndex(where: { $0.id == id }) else { return }
            edit(&config.targets[index])
        }
    }

    @discardableResult func change(_ edit: (inout Config) -> Void) -> Bool {
        var config = model.engine.config
        edit(&config)
        return save(config)
    }

    /// For what is saved elsewhere: the login item and an import.
    @discardableResult func attempt(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            savedCount += 1
            return true
        } catch {
            failure = Texts.shared.error(error)
            return false
        }
    }

    private func save(_ config: Config) -> Bool { attempt { try model.save(config) } }

    private func saved(_ field: Field) -> Int {
        field == .interval ? model.engine.config.intervalSeconds : model.engine.config.slowThresholdMs
    }
}
