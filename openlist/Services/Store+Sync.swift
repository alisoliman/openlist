import Foundation
import SwiftData

extension Store {
    /// Editors and drag payloads may still hold a system ID from before an
    /// import. Resolve it at write boundaries as well as during reconciliation.
    func resolvedListID(_ id: UUID?) -> UUID? {
        guard let id else { return nil }
        return list(id: id)?.id ?? id
    }

    func resolvedSectionID(_ id: UUID?) -> UUID? {
        guard let id else { return nil }
        do {
            let section = try context.fetch(FetchDescriptor<SidebarSection>(predicate: #Predicate { $0.id == id })).first
            return section?.mergedIntoID ?? id
        } catch {
            persistenceError = "The sidebar section could not be read. \(error.localizedDescription)"
            return id
        }
    }

    func resolvedSection(_ section: SidebarSection) -> SidebarSection {
        guard let target = section.mergedIntoID else { return section }
        return allSections().first { $0.id == target } ?? section
    }

    /// CloudKit imports are not atomic across records. Keep losing system rows
    /// as aliases, so a task/section reference arriving in a later batch can
    /// still be routed. Ordinary user-created lists and sections are never merged.
    func reconcileSystemRecords() throws {
        let lists = try context.fetch(FetchDescriptor<TaskList>())
        let sections = try context.fetch(FetchDescriptor<SidebarSection>())
        let inboxes = lists.filter(\.isSystemInbox)
        let defaults = sections.filter(\.isDefault)

        func canonicalID(_ records: [(id: UUID, createdAt: Date, target: UUID?)]) -> UUID? {
            let known = Set(records.map { $0.id })
            let missing = records.compactMap { $0.target }.filter { !known.contains($0) }
            if let pending = missing.min(by: { $0.uuidString < $1.uuidString }) { return pending }
            // A fresh Mac's untouched defaults must not replace an existing
            // Inbox/section's identity and customized display settings.
            return records.min {
                $0.createdAt == $1.createdAt ? $0.id.uuidString < $1.id.uuidString : $0.createdAt < $1.createdAt
            }?.id
        }

        if let winner = canonicalID(inboxes.map { ($0.id, $0.createdAt, $0.mergedIntoID) }) {
            let aliases = Set(inboxes.map(\.id).filter { $0 != winner })
            for inbox in inboxes {
                let target = inbox.id == winner ? nil : winner
                if inbox.mergedIntoID != target { inbox.mergedIntoID = target }
            }
            if !aliases.isEmpty {
                // Aliases stay for good, so every later sync comes here too:
                // read only the rows still filed under one.
                let merged: [UUID?] = Array(aliases)
                for block in try context.fetch(FetchDescriptor<Block>(predicate: #Predicate { merged.contains($0.listID) })) {
                    block.listID = winner
                }
                for event in try context.fetch(FetchDescriptor<ActivityEvent>(predicate: #Predicate { merged.contains($0.listID) })) {
                    event.listID = winner
                }
            }
        }

        if let winner = canonicalID(defaults.map { ($0.id, $0.createdAt, $0.mergedIntoID) }) {
            let aliases = Set(defaults.map(\.id).filter { $0 != winner })
            for section in defaults {
                let target = section.id == winner ? nil : winner
                if section.mergedIntoID != target { section.mergedIntoID = target }
            }
            for list in lists {
                if let sectionID = list.sectionID, aliases.contains(sectionID) { list.sectionID = winner }
            }
        }
    }

    /// Additive migration: copy legacy files into optional synced attributes,
    /// retaining every source file. Missing files are reported and retried, not
    /// replaced with empty bytes or marked as successfully migrated.
    func prepareForSync() {
        do {
            try reconcileSystemRecords()
            guard reconcileRetainedListDescendants() else { throw TrashError.invalidRetention }
            let images = try context.fetch(FetchDescriptor<Block>(
                predicate: #Predicate { $0.mediaFilename != nil && $0.mediaData == nil }
            ))
            let attachments = try context.fetch(FetchDescriptor<Attachment>(
                predicate: #Predicate { $0.contentData == nil }
            ))
            var failures: [String] = []
            for image in images {
                guard let filename = image.mediaFilename else { continue }
                do {
                    image.mediaData = try MediaStore.shared.readFile(filename: filename)
                } catch {
                    failures.append("\(filename): \(error.localizedDescription)")
                }
            }
            for attachment in attachments {
                do {
                    attachment.contentData = try MediaStore.shared.readFile(filename: attachment.filename)
                } catch {
                    failures.append("\(attachment.displayName): \(error.localizedDescription)")
                }
            }
            syncPreparationError = failures.first.map {
                "\(failures.count) file(s) could not be prepared for iCloud. Local files were left intact. \($0)"
            }
            save()
        } catch {
            syncPreparationError = "Synced data could not be prepared. \(error.localizedDescription)"
        }
    }

    /// Reads again what the app holds and shows, as something else has written
    /// to the library. An edit saves the whole line it is in, so an edit to an
    /// old copy would undo what came in.
    func readAgain() {
        // First what no page's query reads: a task another device deleted
        // would leave Trash again, without its steps, once a page or an Undo
        // that still holds it saves it. Ids alone are quick to read.
        let task = BlockKind.task.rawValue
        let ids = try? context.fetchIdentifiers(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID != nil || $0.kindRaw != task }))
        let held = (ids ?? []).filter { (context.registeredModel(for: $0) as Block?) != nil }
        if !held.isEmpty { _ = try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { held.contains($0.persistentModelID) })) }
        // Then every query on screen. They follow iCloud by themselves, but
        // until a save here tells a new one where the library's history
        // stands, SwiftUI judges the first import by the oldest change in it
        // and can pass it over. Every query reads again after a save by
        // another context, so this announces one.
        NotificationCenter.default.post(name: ModelContext.didSave, object: ModelContext(context.container))
    }
}
