//
//  ChatGPTResponses.swift
//  openlist
//

import Foundation

extension ChatGPTAPI {
    /// A stream can still fail after returning HTTP 200 and emitting text.
    /// No partial draft reaches the review sheet.
    @concurrent func run(_ work: TaskHandoff, bearer: String, revision: TaskHandoff.Revision? = nil,
                         progress: TaskHandoff.Report? = nil) async throws -> HandoffDraft {
        try await complete(work.request(bearer: bearer, revision: revision), action: work.action, progress: progress)
    }

    @concurrent func complete(_ request: URLRequest, action: TaskHandoff.Action,
                              progress: TaskHandoff.Report? = nil) async throws -> HandoffDraft {
        let (bytes, response) = try await session.bytes(for: request)
        if (response as? HTTPURLResponse)?.statusCode != 200 {
            var data = Data()
            for try await byte in bytes.prefix(65536) { data.append(byte) }
            try Self.check(response, data: data)
        }
        var stream = HandoffStream()
        await progress?(.working)
        for try await line in bytes.lines {
            try Task.checkCancellation()
            let prior = stream.stage
            if let result = try stream.receive(line: line, for: action) { return result }
            if prior != stream.stage { await progress?(stream.stage) }
        }
        throw ChatGPTError.interrupted
    }
}

nonisolated struct HandoffStream {
    private struct Event: Decodable {
        let type: String
        let delta, code, item_id: String?
        let content_index: Int?
        let response: Response?
        let error: Failure?
        let item: Item?
        let annotation: Annotation?
        let part: Part?

        struct Response: Decodable {
            let status: String?
            let error: Failure?
            let output: [Item]?
        }

        struct Failure: Decodable { let code: String? }
        struct Item: Decodable {
            let type: String
            let id, status, phase: String?
            let content: [Part]?
            let action: Search?
        }

        struct Search: Decodable {
            struct Page: Decodable { let url: String? }
            let sources: [Page]?
        }

        struct Part: Decodable {
            let type: String
            let text: String?
            let annotations: [Annotation]?
        }

        struct Annotation: Decodable {
            let type: String
            let url, title: String?
            let end_index: Int?
        }
    }

    private struct Position: Hashable {
        let message: String
        let part: Int
    }

    private var deltas = ""
    private var finished = [Event.Item]()
    private var annotations = [Position: [Event.Annotation]]()
    private var annotationCount = 0
    private var searched = false
    private(set) var stage: TaskHandoff.Stage = .working

    mutating func receive(line: String, for action: TaskHandoff.Action) throws -> HandoffDraft? {
        guard line.hasPrefix("data:") else { return nil }
        guard line.utf8.count <= 2_000_000,
              let event = try? JSONDecoder().decode(Event.self, from: Data(line.dropFirst(5).utf8))
        else { throw ChatGPTError.interrupted }
        switch event.type {
        case "response.output_text.delta":
            deltas += event.delta ?? ""
            if deltas.utf8.count > 65536 { throw ChatGPTError.invalidReply }
        case "response.web_search_call.in_progress", "response.web_search_call.searching":
            stage = .searching
        case "response.web_search_call.completed":
            searched = true
            stage = .working
        case "response.output_text.annotation.added", "response.content_part.done":
            if let id = event.item_id, let part = event.content_index {
                let added = event.annotation.map { [$0] } ?? event.part?.annotations ?? []
                let citations = added.filter { $0.type == "url_citation" }
                guard !citations.isEmpty else { return nil }
                annotationCount += citations.count
                guard annotationCount <= 500 else { throw ChatGPTError.invalidReply }
                annotations[Position(message: id, part: part), default: []].append(contentsOf: citations)
            }
        case "response.output_item.added":
            if event.item?.type == "message", event.item?.phase != "commentary" { stage = .drafting }
        case "response.output_item.done":
            if let item = event.item {
                guard finished.count < 512 else { throw ChatGPTError.invalidReply }
                finished.append(item)
            }
        case "response.failed", "response.incomplete", "error", "response.cancelled":
            throw ChatGPTError.service(status: nil, code: event.response?.error?.code ?? event.error?.code ?? event.code)
        case "response.completed":
            guard let response = event.response, response.status == nil || response.status == "completed",
                  response.error == nil else { throw ChatGPTError.interrupted }
            return try result(output: response.output ?? [], action: action)
        default: break
        }
        return nil
    }

    /// The completed response may omit already streamed tool items or
    /// annotations. Associate each citation with its own final message/part.
    /// A commentary link or a URL invented in plain text isn't evidence.
    private func result(output: [Event.Item], action: TaskHandoff.Action) throws -> HandoffDraft {
        let searches = (finished + output).filter { $0.type == "web_search_call" && $0.status == "completed" }
        let messages = (output.isEmpty ? finished : output).filter { $0.type == "message" && $0.phase != "commentary" }
        var text = ""
        var sources = [HandoffDraft.Source]()
        // An annotation may be repeated by several stream events. The same
        // URL at a different location is a separate citation of that page.
        var positions = [URL: Set<Int?>]()
        func add(_ raw: String, title: String?, end: Int?) {
            guard let source = HandoffDraft.Source(raw, title: title, end: end),
                  positions[source.url, default: []].insert(end).inserted else { return }
            sources.append(source)
        }
        for message in messages {
            guard message.status == nil || message.status == "completed" else { throw ChatGPTError.interrupted }
            let streamed = message.id.flatMap { id in
                finished.last { $0.id == id && $0.type == "message" && $0.phase != "commentary" }?.content
            }
            for (index, part) in (message.content ?? []).enumerated() {
                if part.type == "refusal" { throw ChatGPTError.invalidReply }
                guard part.type == "output_text", let content = part.text else { continue }
                if !text.isEmpty { text.append("\n\n") }
                let offset = text.count
                var citations = part.annotations ?? []
                if let id = message.id {
                    if let streamed, streamed.indices.contains(index), streamed[index].text == content {
                        citations += streamed[index].annotations ?? []
                    }
                    citations += annotations[Position(message: id, part: index)] ?? []
                }
                for citation in citations where citation.type == "url_citation" {
                    guard let url = citation.url else { continue }
                    // API offsets count Unicode scalars. The review editor indexes
                    // by extended grapheme cluster, e.g. a flag is one character.
                    let end = citation.end_index.flatMap { scalar -> Int? in
                        guard (0...content.unicodeScalars.count).contains(scalar) else { return nil }
                        return offset + String(content.unicodeScalars.prefix(scalar)).count
                    }
                    add(url, title: citation.title, end: end)
                }
                text += content
            }
        }
        if text.isEmpty && messages.isEmpty && action != .research { text = deltas }
        if action == .research, sources.isEmpty, !searches.isEmpty {
            // Recover an explicitly linked source only when the search tool
            // also reports consulting that exact URL. Never list every hit.
            let consulted = Set(searches.flatMap { $0.action?.sources ?? [] }.compactMap(\.url))
            for match in text.matches(of: /\[([^\]\n]*)\]\((https?:\/\/[^\s)]+)\)/) {
                let url = String(match.2)
                if consulted.contains(url) { add(url, title: String(match.1), end: nil) }
            }
        }
        return try HandoffDraft(text: text, action: action, sources: sources, searched: searched || !searches.isEmpty)
    }
}
