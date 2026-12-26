//
//  ChatGPTBrowser.swift
//  openlist
//

import Foundation
import Network
#if os(iOS)
import AuthenticationServices
import UIKit
#else
import AppKit
#endif

/// The open-source OAuth redirect must be HTTP on 127.0.0.1. Bind an
/// ephemeral loopback port only for the lifetime of a single attempt.
@MainActor
final class ChatGPTBrowser: NSObject {
    private let attempt: ChatGPTAuthorization
    private var listener: NWListener?
    private var peers: [NWConnection] = []
    private var completion: CheckedContinuation<ChatGPTAuthorization.Grant, Error>?
    private var timeout: Task<Void, Never>?
    #if os(iOS)
    private var session: ASWebAuthenticationSession?
    private var window: UIWindow?
    #endif

    init(_ attempt: ChatGPTAuthorization) {
        self.attempt = attempt
    }

    func signIn(hint: String?, consent: Bool, open: (@MainActor (URL) -> Bool)? = nil) async throws -> ChatGPTAuthorization.Grant {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, self.completion != nil else { return }
                switch state {
                case .ready:
                    guard let port = self.listener?.port?.rawValue,
                          let url = try? self.attempt.browserURL(port: port, hint: hint, consent: consent),
                          open?(url) ?? self.present(url) else {
                        self.finish(.failure(ChatGPTError.browser))
                        return
                    }
                case .failed, .cancelled: self.finish(.failure(ChatGPTError.browser))
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] peer in
            Task { @MainActor in
                guard let self, self.completion != nil, self.peers.count < 8,
                      case .hostPort(.ipv4(.loopback), _) = peer.endpoint else { peer.cancel(); return }
                self.peers.append(peer)
                peer.start(queue: .main)
                self.receive(peer, Data())
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(5))
                    self?.close(peer)
                }
            }
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                completion = continuation
                listener.start(queue: .main)
                timeout = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(600))
                    if !Task.isCancelled { self?.finish(.failure(ChatGPTError.timedOut)) }
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError())) }
        }
    }

    private func present(_ url: URL) -> Bool {
        #if os(iOS)
        // Keep the app and listener in the foreground while the system
        // browser handles login. Only the loopback listener accepts a grant.
        window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.keyWindow
        guard window != nil else { return false }
        let browser = ASWebAuthenticationSession(url: url, callbackURLScheme: nil) { [weak self] _, _ in
            Task { @MainActor in self?.finish(.failure(CancellationError())) }
        }
        browser.presentationContextProvider = self
        session = browser
        return browser.start()
        #else
        return NSWorkspace.shared.open(url)
        #endif
    }

    private func receive(_ peer: NWConnection, _ buffer: Data) {
        peer.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, ended, error in
            Task { @MainActor in
                guard let self, self.completion != nil, let port = self.listener?.port?.rawValue,
                      let data, error == nil, buffer.count + data.count <= 16384 else {
                    self?.close(peer)
                    return
                }
                let bytes = buffer + data
                guard let end = bytes.range(of: Data("\r\n\r\n".utf8)) else {
                    if ended { self.close(peer) } else { self.receive(peer, bytes) }
                    return
                }
                let lines = String(decoding: bytes[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                let request = lines[0].split(separator: " ")
                let hosts = lines.dropFirst().filter { $0.lowercased().hasPrefix("host:") }
                guard request.count == 3, request[0] == "GET", hosts.count == 1,
                      hosts.first?.dropFirst(5).trimmingCharacters(in: .whitespaces) == "127.0.0.1:\(port)" else {
                    self.close(peer)
                    return
                }
                let result: Result<ChatGPTAuthorization.Grant, Error>
                do {
                    guard let grant = try self.attempt.callback(target: String(request[1]), port: port) else {
                        self.close(peer)
                        return
                    }
                    result = .success(grant)
                } catch { result = .failure(error) }
                let message = "Return to Openlist to finish signing in. You can close this tab."
                let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\nContent-Length: \(message.utf8.count)\r\n\r\n\(message)"
                peer.send(content: Data(reply.utf8), completion: .contentProcessed { [weak self] _ in
                    Task { @MainActor in self?.finish(result) }
                })
            }
        }
    }

    private func close(_ peer: NWConnection) {
        peers.removeAll { $0 === peer }
        peer.cancel()
    }

    private func finish(_ result: Result<ChatGPTAuthorization.Grant, Error>) {
        guard let continuation = completion else { return }
        completion = nil
        timeout?.cancel()
        listener?.cancel()
        listener = nil
        for peer in peers { peer.cancel() }
        peers.removeAll()
        #if os(iOS)
        session?.cancel()
        session = nil
        #else
        NSApp?.activate()
        #endif
        continuation.resume(with: result)
    }
}

#if os(iOS)
extension ChatGPTBrowser: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        window!
    }
}
#endif
