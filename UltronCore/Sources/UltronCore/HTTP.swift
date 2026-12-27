import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPRequest: Sendable {
    public var url: URL
    public var method: String
    public var headers: [String: String]
    public var body: Data?
    public var timeout: TimeInterval
    /// Páginas da web não podem nos levar para dentro da rede local por redirecionamento.
    public var publicHostsOnly = false

    public init(_ url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil, timeout: TimeInterval = 20) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.timeout = timeout
    }

    public static func json(_ url: URL, _ value: JSONValue, headers: [String: String] = [:], timeout: TimeInterval = 60) -> HTTPRequest {
        HTTPRequest(url, method: "POST", headers: headers.merging(["Content-Type": "application/json"]) { _, b in b },
                    body: Data(value.text.utf8), timeout: timeout)
    }
}

public struct HTTPError: Error, Equatable, Sendable {
    public let status: Int
    public let body: String
    public init(status: Int, body: String = "") {
        self.status = status
        self.body = body
    }
}

/// A rede, trocável nos testes.
public protocol HTTPTransport: Sendable {
    /// Resposta inteira. Lança `HTTPError` fora de 2xx.
    func data(_ request: HTTPRequest) async throws -> Data
    /// Pedaços de texto UTF-8 conforme chegam. Lança `HTTPError` fora de 2xx.
    func stream(_ request: HTTPRequest) -> AsyncThrowingStream<String, Error>
}

public final class URLSessionTransport: NSObject, HTTPTransport, URLSessionDataDelegate, @unchecked Sendable {
    private struct Job {
        let out: AsyncThrowingStream<Data, Error>.Continuation
        let publicHostsOnly: Bool
        var status = 0
        var errorBody = Data()
        var ok: Bool { (200..<300).contains(status) }
    }

    private let lock = NSLock()
    private var jobs: [Int: Job] = [:]
    private var session: URLSession!

    public override init() {
        super.init()
        let c = URLSessionConfiguration.ephemeral // sem cookies nem cache em disco
        c.httpShouldSetCookies = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        session = URLSession(configuration: c, delegate: self, delegateQueue: q)
    }

    private func bytes(_ r: HTTPRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { out in
            var u = URLRequest(url: r.url, timeoutInterval: r.timeout)
            u.httpMethod = r.method
            u.httpBody = r.body
            for (k, v) in r.headers { u.setValue(v, forHTTPHeaderField: k) }
            let task = session.dataTask(with: u)
            lock.withLock { jobs[task.taskIdentifier] = Job(out: out, publicHostsOnly: r.publicHostsOnly) }
            out.onTermination = { _ in task.cancel() }
            task.resume()
        }
    }

    public func data(_ request: HTTPRequest) async throws -> Data {
        var all = Data()
        for try await piece in bytes(request) { all.append(piece) }
        try Task.checkCancellation()
        return all
    }

    public func stream(_ request: HTTPRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { out in
            let reader = Task {
                do {
                    var pending = Data() // um caractere UTF-8 pode chegar partido em dois pedaços
                    for try await piece in bytes(request) {
                        pending.append(piece)
                        let cut = Self.completeUTF8(pending)
                        if cut > 0 { out.yield(String(decoding: pending.prefix(cut), as: UTF8.self)) }
                        pending = Data(pending.dropFirst(cut))
                    }
                    if !pending.isEmpty { out.yield(String(decoding: pending, as: UTF8.self)) }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in reader.cancel() }
        }
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                           completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        lock.withLock { jobs[dataTask.taskIdentifier]?.status = (response as? HTTPURLResponse)?.statusCode ?? 0 }
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        let onlyPublic = lock.withLock { jobs[task.taskIdentifier]?.publicHostsOnly ?? false }
        // Uma chave nunca segue para outro site, e uma página nunca nos leva à rede local.
        let secret = task.originalRequest?.allHTTPHeaderFields?.keys.contains {
            ["authorization", "x-ultron-phone"].contains($0.lowercased())
        } ?? false
        let from = task.originalRequest?.url
        if secret, request.url?.host != from?.host || request.url?.scheme != from?.scheme || request.url?.port != from?.port { return completionHandler(nil) }
        if onlyPublic, !(request.url.map(WebGuard.isPublic) ?? false) { return completionHandler(nil) }
        completionHandler(request)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let out = lock.withLock { () -> AsyncThrowingStream<Data, Error>.Continuation? in
            guard let job = jobs[dataTask.taskIdentifier] else { return nil }
            if job.ok { return job.out }
            if job.errorBody.count < 4000 { jobs[dataTask.taskIdentifier]?.errorBody.append(data.prefix(4000)) }
            return nil
        }
        out?.yield(data)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let job = lock.withLock({ jobs.removeValue(forKey: task.taskIdentifier) }) else { return }
        if let error { job.out.finish(throwing: error) }
        else if job.ok { job.out.finish() }
        else { job.out.finish(throwing: HTTPError(status: job.status, body: String(decoding: job.errorBody, as: UTF8.self))) }
    }

    /// Quantos bytes do começo formam caracteres inteiros.
    static func completeUTF8(_ d: Data) -> Int {
        let tail = [UInt8](d.suffix(4))
        for back in 1...4 where back <= tail.count {
            let b = tail[tail.count - back]
            if b & 0xC0 == 0x80 { continue } // continuação de um caractere
            let need = b & 0x80 == 0 ? 1 : b & 0xE0 == 0xC0 ? 2 : b & 0xF0 == 0xE0 ? 3 : b & 0xF8 == 0xF0 ? 4 : 1
            return need > back ? d.count - back : d.count
        }
        return d.count
    }
}

/// Junta pedaços em linhas.
struct LineBuffer {
    private var rest = ""
    mutating func add(_ chunk: String) -> [String] {
        rest += chunk.replacingOccurrences(of: "\r\n", with: "\n")
        var parts = rest.components(separatedBy: "\n")
        rest = parts.removeLast()
        return parts
    }
    mutating func flush() -> String? {
        defer { rest = "" }
        return rest.isEmpty ? nil : rest
    }
}

/// O que pode ser aberto a pedido de um modelo ou de uma página.
public enum WebGuard {
    public static func isPublic(_ url: URL) -> Bool {
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.password == nil,
              let raw = url.host?.lowercased() else { return false }
        let host = raw.trimmingCharacters(in: CharacterSet(charactersIn: "[]."))
        if host.contains(":") { // IPv6: só o global 2000::/3
            guard let first = host.split(separator: ":", omittingEmptySubsequences: false).first, let v = UInt16(first, radix: 16) else { return false }
            return v & 0xE000 == 0x2000
        }
        if !host.contains(".") { return false } // localhost, nomes da rede de casa
        for end in [".local", ".localhost", ".internal", ".lan", ".home", ".ts.net", ".home.arpa"] where host.hasSuffix(end) { return false }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let lastIsNumber = parts.last.map { $0.allSatisfy(\.isNumber) || $0.hasPrefix("0x") } ?? false
        if lastIsNumber { // qualquer forma de IPv4 tem que ser a forma comum, e pública
            let n = parts.compactMap { UInt8($0) }
            guard parts.count == 4, n.count == 4, !parts.contains(where: { $0.count > 1 && $0.hasPrefix("0") }) else { return false }
            switch (n[0], n[1]) {
            case (0, _), (10, _), (127, _), (169, 254), (192, 168), (192, 0), (224..., _): return false
            case (172, 16...31), (100, 64...127), (198, 18...19): return false
            default: return true
            }
        }
        return true
    }
}
