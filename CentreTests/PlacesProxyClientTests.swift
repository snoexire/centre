import CoreLocation
import Foundation
import Synchronization
import Testing
@testable import Centre

@Suite("Places proxy", .serialized)
struct PlacesProxyClientTests {
    private let location = CLLocation(latitude: 35.68, longitude: 139.76)

    private func client(_ url: String?) -> PlacesProxyClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PlacesProtocol.self]
        return PlacesProxyClient(proxyURL: url, session: URLSession(configuration: config))
    }

    @Test("Unset and unexpanded settings never send a request")
    func noURL() async {
        PlacesProtocol.requests.withLock { $0.removeAll() }
        for value in [nil, "", "  ", "$(CENTRE_PLACES_PROXY_URL)"] {
            let reply = await client(value).lookup(near: location, radius: 25)
            #expect(reply.shops == nil)
        }
        #expect(PlacesProtocol.requests.withLock { $0.isEmpty })
    }

    @Test("Posts only the location and radius, with one stable Keychain ID")
    func request() async throws {
        PlacesProtocol.requests.withLock { $0.removeAll() }
        for _ in 0..<2 {
            let result = await client("https://example.invalid/google/").lookup(near: location, radius: 60)
            #expect(result.shops == [NearbyShop(name: "Tea", distance: 20, googlePlaceID: "tea-id", source: .google,
                                                 latitude: 35.68, longitude: 139.76, category: "Food")])
            #expect(result.online)
        }
        let sent = PlacesProtocol.requests.withLock { $0 }
        #expect(sent.count == 2)
        let first = try #require(sent.first)
        #expect(first.method == "POST")
        #expect(first.path == "/google/v1/nearby")
        #expect(first.timeout == 6)
        let id = try #require(first.install)
        #expect(UUID(uuidString: id) != nil)
        #expect(sent.last?.install == id)
        #expect(InstallID.current() == id)
        let fields = try JSONDecoder().decode([String: Double].self, from: first.body)
        #expect(fields == ["lat": 35.68, "lng": 139.76, "radius": 60])
    }

    @Test("Proxy fallback", arguments: ["apple", "429", "500", "timeout", "bad", "missing"])
    func fallback(scenario: String) async {
        let reply = await client("https://example.invalid/\(scenario)").lookup(near: location, radius: 25)
        #expect(reply.shops == nil)
        #expect(reply.online == (scenario != "timeout"))
    }
}

private final class PlacesProtocol: URLProtocol, @unchecked Sendable {
    struct Sent: Sendable {
        let method: String?
        let path: String
        let install: String?
        let timeout: TimeInterval
        let body: Data
    }

    static let requests = Mutex<[Sent]>([])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 512)
            while stream.hasBytesAvailable {
                let count = stream.read(&bytes, maxLength: bytes.count)
                guard count > 0 else { break }
                body.append(contentsOf: bytes.prefix(count))
            }
        }
        let sent = Sent(method: request.httpMethod, path: url.path,
                        install: request.value(forHTTPHeaderField: "X-Centre-Install"),
                        timeout: request.timeoutInterval, body: body)
        Self.requests.withLock { $0.append(sent) }
        let scenario = url.pathComponents[1]
        let json: String
        switch scenario {
        case "timeout":
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        case "apple": json = #"{"source":"apple","reason":"limit"}"#
        case "bad": json = "{"
        case "missing": json = #"{"source":"google"}"#
        default:
            json = #"{"source":"google","places":[{"id":"tea-id","name":"Tea","type":"cafe","lat":35.68,"lng":139.76,"distance":20}]}"#
        }
        let response = HTTPURLResponse(url: url, statusCode: Int(scenario) ?? 200,
                                       httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
