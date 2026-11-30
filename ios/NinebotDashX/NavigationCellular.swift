import Foundation
import Network

/// Retry map-service GET requests on the cellular interface when the instrument's
/// Wi-Fi has no Internet route. Local UDP projection keeps its own sockets.
final class NavigationCellular: @unchecked Sendable {
    private let queue = DispatchQueue(label:"dash.navigation.cellular")
    private let connection: NWConnection
    private var completion: CheckedContinuation<Data,Error>?
    private var response = Data()
    private static let hosts = ["restapi.amap.com", "api.map.baidu.com"]
    private let request: Data
    init?(url: URL) {
        guard url.scheme == "https", let host = url.host, Self.hosts.contains(host), let c = URLComponents(url:url,resolvingAgainstBaseURL:false),
              let query = c.percentEncodedQuery else { return nil }
        let path = c.percentEncodedPath + "?" + query
        request = Data("GET \(path) HTTP/1.1\r\nHost: \(host)\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n".utf8)
        let parameters = NWParameters.tls
        parameters.requiredInterfaceType = .cellular
        connection = NWConnection(host:NWEndpoint.Host(host),port:443,using:parameters)
    }
    func run() async throws -> Data {
        try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation { continuation in
                queue.async { [self] in
                    self.completion = continuation
                    self.connection.stateUpdateHandler = { [weak self] state in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            self.connection.send(content:self.request,completion:.contentProcessed { error in
                                if let error { self.finish(.failure(error)) } else { self.receive() }
                            })
                        case .failed(let error): self.finish(.failure(error))
                        case .cancelled: self.finish(.failure(CancellationError()))
                        default: break
                        }
                    }
                    self.connection.start(queue:self.queue)
                    self.queue.asyncAfter(deadline:.now()+12) { [weak self] in self?.finish(.failure(URLError(.timedOut))) }
                }
            }
        },onCancel:{ self.queue.async { self.connection.cancel() } })
    }
    private func finish(_ result: Result<Data,Error>) {
        guard let done = completion else { return }
        completion = nil; connection.stateUpdateHandler = nil; connection.cancel()
        done.resume(with:result)
    }
    private func receive() {
        connection.receive(minimumIncompleteLength:1,maximumLength:65_536) { data,_,last,error in
            if let data { self.response.append(data) }
            if let error { self.finish(.failure(error)); return }
            if self.response.count>4_194_304 { self.finish(.failure(URLError(.dataLengthExceedsMaximum))); return }
            if last { self.finish(Result { try Self.body(self.response) }) }
            else if self.completion != nil { self.receive() }
        }
    }
    static func body(_ data: Data) throws -> Data {
        let newline = Data("\r\n".utf8), bad = URLError(.badServerResponse)
        guard let split = data.range(of:Data("\r\n\r\n".utf8)), split.lowerBound<32768,
              let headers = String(data:data[..<split.lowerBound],encoding:.utf8) else { throw bad }
        let lines = headers.components(separatedBy:"\r\n")
        guard lines.first?.split(separator:" ").dropFirst().first == "200" else { throw bad }
        let fields = lines.dropFirst().map { $0.lowercased() }
        var i = split.upperBound
        if fields.contains(where:{ $0.hasPrefix("transfer-encoding:") && $0.contains("chunked") }) {
            var out = Data()
            while i<data.endIndex {
                guard let end = data.range(of:newline,in:i..<data.endIndex),
                      let line = String(data:data[i..<end.lowerBound],encoding:.ascii),
                      let size = Int(line.split(separator:";").first ?? "",radix:16),
                      size>=0, size<=4_194_304 else { throw bad }
                if size==0 { return out }
                i = end.upperBound
                guard size+2<=data.endIndex-i, data[i+size..<i+size+2].elementsEqual(newline) else { throw bad }
                out.append(contentsOf:data[i..<i+size]); i += size+2
            }
            throw bad
        }
        if let line = fields.first(where: { $0.hasPrefix("content-length:") }) {
            let value = line.dropFirst("content-length:".count).trimmingCharacters(in:.whitespaces)
            guard Int(value)==data.endIndex-i else { throw bad }
        }
        return Data(data[i...])
    }
}
