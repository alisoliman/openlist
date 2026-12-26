//
//  ChatGPTResponses.swift
//  openlist
//

import Foundation

extension ChatGPTAPI {
    /// A stream can still fail after returning HTTP 200 and emitting text.
    /// No partial draft reaches the review sheet.
    @concurrent func run(_ work: TaskHandoff, bearer: String) async throws -> HandoffResult {
        try await complete(work.request(bearer: bearer), action: work.action)
    }

    @concurrent func complete(_ request: URLRequest, action: TaskHandoff.Action) async throws -> HandoffResult {
        let (bytes, response) = try await session.bytes(for: request)
        if (response as? HTTPURLResponse)?.statusCode != 200 {
            var data = Data()
            for try await byte in bytes.prefix(65536) { data.append(byte) }
            try Self.check(response, data: data)
        }
        var stream = HandoffStream()
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if let result = try stream.receive(line: line, for: action) { return result }
        }
        throw ChatGPTError.interrupted
    }
}

nonisolated struct HandoffStream {
    private struct Event: Decodable {
        let type: String
        let delta, code: String?
        let response: Response?
        let error: Failure?
        let item: Item?

        struct Response: Decodable {
            let status: String?
            let error: Failure?
            let output: [Item]?
        }

        struct Failure: Decodable { let code: String? }
        struct Item: Decodable {
            let type: String
            let status, phase: String?
            let content: [Part]?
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

    private var deltas = ""
    private var finished = [Event.Item]()

    mutating func receive(line: String, for action: TaskHandoff.Action) throws -> HandoffResult? {
        guard line.hasPrefix("data:") else { return nil }
        guard line.utf8.count <= 2_000_000,
              let event = try? JSONDecoder().decode(Event.self, from: Data(line.dropFirst(5).utf8))
        else { throw ChatGPTError.interrupted }
        switch event.type {
        case "response.output_text.delta":
            deltas += event.delta ?? ""
            if deltas.utf8.count > 65536 { throw ChatGPTError.invalidReply }
        case "response.output_item.done":
            if let item = event.item { finished.append(item) }
        case "response.failed", "response.incomplete", "error", "response.cancelled":
            throw ChatGPTError.service(status: nil, code: event.response?.error?.code ?? event.error?.code ?? event.code)
        case "response.completed":
            guard let response = event.response, response.status == nil || response.status == "completed",
                  response.error == nil else { throw ChatGPTError.interrupted }
            let items = response.output?.isEmpty == false ? response.output! : finished
            let searched = items.contains { $0.type == "web_search_call" && $0.status == "completed" }
            let messages = items.filter { $0.type == "message" && $0.phase != "commentary" }
            var text = ""
            var sources = [HandoffResult.Source]()
            for message in messages {
                guard message.status == nil || message.status == "completed" else { throw ChatGPTError.interrupted }
                for part in message.content ?? [] {
                    if part.type == "refusal" { throw ChatGPTError.invalidReply }
                    guard part.type == "output_text", let content = part.text else { continue }
                    if !text.isEmpty { text.append("\n\n") }
                    let offset = text.count
                    for citation in part.annotations ?? [] where citation.type == "url_citation" {
                        guard let url = citation.url else { continue }
                        let end = citation.end_index.flatMap { (0...content.count).contains($0) ? offset + $0 : nil }
                        if let source = HandoffResult.Source(url, title: citation.title, end: end) { sources.append(source) }
                    }
                    text += content
                }
            }
            return try HandoffResult(text: text.isEmpty && messages.isEmpty ? deltas : text,
                                     action: action, sources: sources, searched: searched)
        default: break
        }
        return nil
    }
}
