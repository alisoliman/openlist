//
//  Store+Meetings.swift
//  openlist
//
//  A recorded meeting's notes as a document (MacMeeting): the summary, the
//  action items as tasks from the meeting with their days, a place for your
//  notes, and the transcript folded away, waiting in the Inbox until filed.
//

import Foundation
import SwiftData

extension Store {
    /// The heading over what the person writes in a meeting's notes.
    nonisolated static let meetingNotesHeading = "Your notes"
    /// The folded heading the transcript sits under.
    nonisolated static let meetingTranscriptHeading = "Transcript"

    /// Saves `notes` as a meeting document waiting in the Inbox: titled as
    /// the meeting, its summary as the document's summary, each action item
    /// a task from the meeting on the day said for it, an empty "Your notes",
    /// and the transcript under a folded "Transcript". One save.
    @discardableResult
    func createMeeting(from notes: MeetingNotes, deviceID: String?, yourNotes: String = "", now: Date = .now) -> TaskList? {
        do { try persistChanges() } catch { persistenceError = error.localizedDescription; return nil }
        let list = TaskList(title: notes.title, icon: "🎙️", accent: .graphite)
        list.sortIndex = (allLists(includeArchived: true, includeWaitingMeetings: true).map(\.sortIndex).max() ?? 0) + BlockTree.indexStep
        list.summary = notes.summary
        list.inboxWaitingSince = now
        list.meetingData = MeetingInfo(startedAt: notes.startedAt, duration: notes.duration, deviceID: deviceID).jsonData
        context.insert(list)
        let document = DocumentContext(listID: list.id)
        let source = TaskSource.meeting(title: notes.title).jsonData
        for item in notes.actionItems {
            let task = appendBlock(kind: .task, text: item.title, to: document)
            if let day = item.day { task.dueDate = Calendar.current.startOfDay(for: day) }
            task.sourceData = source
        }
        appendBlock(kind: .heading2, text: Self.meetingNotesHeading, to: document)
        appendBlock(kind: .paragraph, text: yourNotes, to: document)
        let transcript = appendBlock(kind: .heading2, text: Self.meetingTranscriptHeading, to: document)
        transcript.isCollapsed = true
        for paragraph in Self.transcriptParagraphs(notes.transcript) {
            _ = insertChild(kind: .paragraph, text: paragraph, of: transcript, at: .last)
        }
        log(.listCreated, title: list.displayTitle, list: list)
        do {
            try persistChanges()
            return list
        } catch {
            context.rollback()
            reportRolledBack("The meeting's notes could not be saved. \(error.localizedDescription)")
            return nil
        }
    }

    /// The transcript in paragraphs of a few sentences, so a long one reads
    /// and edits as text rather than one wall.
    nonisolated static func transcriptParagraphs(_ transcript: String, sentences: Int = 4) -> [String] {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        var paragraphs: [String] = []
        for block in text.components(separatedBy: "\n\n") {
            var parts: [String] = []
            block.enumerateSubstrings(in: block.startIndex..., options: .bySentences) { sentence, _, _, _ in
                if let sentence { parts.append(sentence.trimmingCharacters(in: .whitespacesAndNewlines)) }
            }
            if parts.isEmpty { parts = [block.trimmingCharacters(in: .whitespacesAndNewlines)] }
            stride(from: 0, to: parts.count, by: sentences).forEach { start in
                let chunk = parts[start..<min(parts.count, start + sentences)].joined(separator: " ")
                if !chunk.isEmpty { paragraphs.append(chunk) }
            }
        }
        return paragraphs
    }

    /// Meetings' notes waiting in the Inbox, newest first.
    func meetingsWaitingInInbox() -> [TaskList] {
        allLists(includeWaitingMeetings: true).filter(\.waitsInInbox)
            .sorted { ($0.inboxWaitingSince ?? .distantPast) > ($1.inboxWaitingSince ?? .distantPast) }
    }

    /// Files a meeting's notes: under `parent`, as a page of that list, or,
    /// with none, as a list of its own in the sidebar. They leave the Inbox.
    @discardableResult
    func fileMeeting(_ list: TaskList, under parent: TaskList?) -> Bool {
        guard list.waitsInInbox else { return false }
        if let parent {
            guard !parent.isSystemInbox, moveList(list, under: parent.id) else { return false }
        } else if let section = defaultSection() {
            list.sectionID = resolvedSectionID(section.id)
            list.isPinned = true
            let peers = allLists(includeArchived: true, includeWaitingMeetings: true).filter { $0.sectionID == list.sectionID && $0.id != list.id }
            list.sidebarIndex = (peers.map(\.sidebarIndex).max() ?? 0) + BlockTree.indexStep
        }
        list.inboxWaitingSince = nil
        list.touch()
        save()
        return persistenceError == nil
    }

    /// The notes the person wrote in a meeting's document: the lines under
    /// "Your notes", up to the transcript.
    func meetingNotesBlocks(of list: TaskList) -> [Block] {
        let top = children(of: nil, listID: list.id)
        guard let start = top.firstIndex(where: { $0.kind == .heading2 && $0.text == Self.meetingNotesHeading }) else { return [] }
        let rest = top[(start + 1)...]
        let end = rest.firstIndex { $0.kind == .heading2 && $0.text == Self.meetingTranscriptHeading } ?? rest.endIndex
        return Array(rest[rest.startIndex..<end])
    }

    /// Writes `text` as the notes in a meeting's document: into the first
    /// line under "Your notes", emptying any others, or into a new line there
    /// when the person deleted it (and a new heading before the transcript
    /// when that went too). Returns whether anything changed.
    @discardableResult
    func setMeetingNotes(_ text: String, of list: TaskList) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = meetingNotesBlocks(of: list)
        guard text != lines.map(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        if let first = lines.first(where: { $0.kind == .paragraph }) ?? lines.first {
            setText(text, for: first)
            for extra in lines where extra.id != first.id && extra.kind == .paragraph { extra.text = "" }
        } else {
            let top = children(of: nil, listID: list.id)
            var heading = top.first { $0.kind == .heading2 && $0.text == Self.meetingNotesHeading }
            let transcript = top.first { $0.kind == .heading2 && $0.text == Self.meetingTranscriptHeading }
            func index(after above: Block?) -> Double {
                let below = top.first { $0.sortIndex > (above?.sortIndex ?? -.infinity) && $0.id != above?.id }
                return BlockTree.index(after: above?.sortIndex, before: below?.sortIndex)
            }
            if heading == nil {
                // Before the transcript, or at the end.
                let above = transcript.flatMap { t in top.last { $0.sortIndex < t.sortIndex } } ?? (transcript == nil ? top.last : nil)
                let made = Block(kind: .heading2, text: Self.meetingNotesHeading, listID: list.id, sortIndex: index(after: above))
                context.insert(made)
                heading = made
            }
            let line = Block(kind: .paragraph, text: text, listID: list.id, sortIndex: index(after: heading))
            context.insert(line)
        }
        list.touch()
        save()
        return true
    }

    /// The meeting's action items: the document's tasks above "Your notes".
    func meetingActionItems(of list: TaskList) -> [Block] {
        let top = children(of: nil, listID: list.id)
        let end = top.firstIndex { $0.kind == .heading2 && $0.text == Self.meetingNotesHeading } ?? top.endIndex
        return top[..<end].filter(\.isTask)
    }

    /// The transcript's paragraphs, under the folded "Transcript".
    func meetingTranscript(of list: TaskList) -> [Block] {
        guard let heading = children(of: nil, listID: list.id)
            .first(where: { $0.kind == .heading2 && $0.text == Self.meetingTranscriptHeading }) else { return [] }
        return children(of: heading.id, listID: list.id)
    }
}
