import XCTest
@testable import PassCard

/// Stub transport. Every request is answered from `responder` instead of the
/// network, and the request the client actually built is kept in `observed`.
private enum StubAnswer {
    case reply(Data, URLResponse)
    case fail(Error)
}

private final class StubURLProtocol: URLProtocol {
    struct Observation {
        let url: URL?
        let method: String?
        let headers: [String: String]
        let timeout: TimeInterval
        let body: Data?
    }

    static var responder: ((URLRequest) throws -> StubAnswer)?
    static var observed: Observation?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.observed = Observation(url: request.url,
                                    method: request.httpMethod,
                                    headers: request.allHTTPHeaderFields ?? [:],
                                    timeout: request.timeoutInterval,
                                    body: Self.bodyBytes(of: request))
        guard let responder = Self.responder else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        do {
            switch try responder(request) {
            case .reply(let data, let response):
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            case .fail(let error):
                client?.urlProtocol(self, didFailWithError: error)
            }
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    /// URLSession hands an upload body to a protocol as a stream rather than as
    /// `httpBody`, so the bytes have to be drained out of the stream to be seen.
    private static func bodyBytes(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let capacity = 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let count = stream.read(buffer, maxLength: capacity)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

/// RecognitionClient is the only path between the phone and the backend, and a
/// LAN backend that is off / on another Wi-Fi / firewalled is the most common
/// real failure. These lock what the user is told in each case, plus the request
/// shape the backend relies on. Pure transport — no server needed, runs on the
/// simulator.
final class RecognitionClientTests: XCTestCase {

    private let baseURL = URL(string: "http://192.168.1.20:8787")!
    private let image = PreparedImage(data: Data([0xFF, 0xD8, 0xFF, 0x01, 0x02]),
                                      mime: "image/jpeg",
                                      originalBytes: 5,
                                      sentBytes: 5,
                                      wasDownscaled: false)
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: config)
        StubURLProtocol.responder = nil
        StubURLProtocol.observed = nil
    }

    override func tearDown() {
        StubURLProtocol.responder = nil
        StubURLProtocol.observed = nil
        session.invalidateAndCancel()
        session = nil
        super.tearDown()
    }

    // MARK: - Request shape

    func testRecognizePostsTheImageWithAuthMimeAndTimeout() async throws {
        reply(200, resultJSON(ok: true))
        let result = try await client(token: "lan-secret", timeout: 42).recognize(image)

        XCTAssertEqual(result.type, .train)
        XCTAssertEqual(result.totalTokens, 1840)

        let seen = try XCTUnwrap(StubURLProtocol.observed)
        XCTAssertEqual(seen.url, baseURL.appendingPathComponent("recognize"))
        XCTAssertEqual(seen.method, "POST")
        XCTAssertEqual(seen.headers["Content-Type"], image.mime,
                       "后端按 Content-Type 决定怎么解码，必须是 ImagePreparer 给出的 mime")
        XCTAssertEqual(seen.headers["Authorization"], "Bearer lan-secret")
        XCTAssertEqual(seen.timeout, 42, "识别含两次模型调用，必须用客户端自己的超时")
        XCTAssertEqual(seen.body, image.data, "上传的必须是归一化后的那份字节")
    }

    func testRecognizeOmitsAuthorizationHeaderWhenNoTokenIsSet() async throws {
        reply(200, resultJSON(ok: true))
        _ = try await client(token: "").recognize(image)

        let seen = try XCTUnwrap(StubURLProtocol.observed)
        XCTAssertNil(seen.headers["Authorization"], "无令牌的后端不该收到空的 Bearer 头")
    }

    // MARK: - Status code mapping

    /// 422 means the type was read but a required field is missing; the body is
    /// still a usable result and must not be turned into an error.
    func testRecognizeAccepts422AsAUsableResult() async throws {
        reply(422, resultJSON(ok: false))
        let result = try await client().recognize(image)

        XCTAssertFalse(result.ok)
        XCTAssertEqual(result.errors, ["缺少必填字段: depart_at"])
        XCTAssertEqual(result.type, .train)
    }

    func testRecognizeMapsServerErrorToHTTPWithBackendMessage() async throws {
        reply(500, #"{"error":"ark 配额用尽"}"#)
        let error = try await thrownRecognitionError { try await self.client().recognize(self.image) }

        guard case let .http(status, message) = error else {
            return XCTFail("期望 .http，实得 \(error)")
        }
        XCTAssertEqual(status, 500)
        XCTAssertEqual(message, "ark 配额用尽", "后端 JSON 里的 error 要原样带给用户")
    }

    func testRecognizeUsesRawTextThenPlaceholderForNonJSONErrorBodies() async throws {
        reply(502, "Bad Gateway")
        let text = try await thrownRecognitionError { try await self.client().recognize(self.image) }
        guard case let .http(status, message) = text else {
            return XCTFail("期望 .http，实得 \(text)")
        }
        XCTAssertEqual(status, 502)
        XCTAssertEqual(message, "Bad Gateway")

        reply(503, "")
        let empty = try await thrownRecognitionError { try await self.client().recognize(self.image) }
        guard case let .http(_, message) = empty else {
            return XCTFail("期望 .http，实得 \(empty)")
        }
        XCTAssertEqual(message, "（空响应）", "空 body 不能显示成空白提示")
    }

    /// A proxy or a half-started server can return a huge non-JSON body; only a
    /// prefix may reach the alert.
    func testLongErrorBodyIsTruncatedBeforeItReachesTheAlert() async throws {
        reply(500, String(repeating: "x", count: 5000))
        let error = try await thrownRecognitionError { try await self.client().recognize(self.image) }

        guard case let .http(_, message) = error else {
            return XCTFail("期望 .http，实得 \(error)")
        }
        XCTAssertLessThanOrEqual(message.count, 300)
    }

    func testRecognizeMapsMalformedResultBodyToDecoding() async throws {
        reply(200, #"{"type": "train", "type_label":"#)
        let error = try await thrownRecognitionError { try await self.client().recognize(self.image) }

        guard case let .decoding(detail) = error else {
            return XCTFail("期望 .decoding，实得 \(error)")
        }
        XCTAssertTrue(detail.contains("type_label"), "解析失败时要把后端原文带给用户以便排查")
        XCTAssertLessThanOrEqual(detail.count, 400)
    }

    // MARK: - Transport failures

    /// The single most common real-world case: the laptop is not reachable.
    func testRecognizeMapsConnectionFailureToUnreachableWithLANChecklist() async throws {
        StubURLProtocol.responder = { _ in .fail(URLError(.cannotConnectToHost)) }
        let error = try await thrownRecognitionError { try await self.client().recognize(self.image) }

        guard case let .unreachable(detail) = error else {
            return XCTFail("期望 .unreachable，实得 \(error)")
        }
        XCTAssertFalse(detail.isEmpty)
        let text = try XCTUnwrap(error.errorDescription)
        XCTAssertTrue(text.contains("连不上后端"), "用户看到的必须是可操作的话，不是 URLError 原文")
        XCTAssertTrue(text.contains("Wi-Fi"))
    }

    // MARK: - Health check (settings screen's connection test)

    func testCheckHealthGetsHealthzAndReturnsReportedModel() async throws {
        StubURLProtocol.responder = { _ in
            .reply(Data(#"{"status":"ok","model":"doubao-seed-1.6"}"#.utf8),
                   self.httpResponse(200, path: "healthz"))
        }
        let model = try await client().checkHealth()

        XCTAssertEqual(model, "doubao-seed-1.6")
        let seen = try XCTUnwrap(StubURLProtocol.observed)
        XCTAssertEqual(seen.url, baseURL.appendingPathComponent("healthz"))
        XCTAssertEqual(seen.method, "GET")
    }

    func testCheckHealthFallsBackToConnectedWhenPayloadCarriesNoModel() async throws {
        reply(200, #"{"status":"ok"}"#, path: "healthz")
        let noModel = try await client().checkHealth()
        XCTAssertEqual(noModel, "已连接")

        reply(200, "ok", path: "healthz")
        let notJSON = try await client().checkHealth()
        XCTAssertEqual(notJSON, "已连接")
    }

    func testCheckHealthMapsNon200ToHTTPError() async throws {
        reply(404, #"{"error":"no such route"}"#, path: "healthz")
        let error = try await thrownRecognitionError { try await self.client().checkHealth() }

        guard case let .http(status, message) = error else {
            return XCTFail("期望 .http，实得 \(error)")
        }
        XCTAssertEqual(status, 404)
        XCTAssertEqual(message, "no such route")
    }

    func testCheckHealthMapsConnectionFailureToUnreachable() async throws {
        StubURLProtocol.responder = { _ in .fail(URLError(.timedOut)) }
        let error = try await thrownRecognitionError { try await self.client().checkHealth() }

        guard case .unreachable = error else {
            return XCTFail("期望 .unreachable，实得 \(error)")
        }
    }

    // MARK: - Helpers

    private func client(token: String = "", timeout: TimeInterval = 90) -> RecognitionClient {
        RecognitionClient(baseURL: baseURL, timeout: timeout, token: token, session: session)
    }

    private func httpResponse(_ status: Int, path: String = "recognize") -> HTTPURLResponse {
        HTTPURLResponse(url: baseURL.appendingPathComponent(path),
                        statusCode: status,
                        httpVersion: "HTTP/1.1",
                        headerFields: ["Content-Type": "application/json"])!
    }

    private func reply(_ status: Int, _ body: String, path: String = "recognize") {
        StubURLProtocol.responder = { _ in
            .reply(Data(body.utf8), self.httpResponse(status, path: path))
        }
    }

    private func thrownRecognitionError(_ work: () async throws -> Any) async throws -> RecognitionError {
        do {
            _ = try await work()
        } catch let error as RecognitionError {
            return error
        } catch {
            throw error
        }
        XCTFail("期望抛出 RecognitionError，却正常返回")
        throw RecognitionError.serverNotSet
    }

    private func resultJSON(ok: Bool) -> String {
        """
        {
          "type": "train",
          "type_label": "火车票",
          "fields": {"train_no": "G102"},
          "errors": \(ok ? "[]" : #"["缺少必填字段: depart_at"]"#),
          "warnings": [],
          "fallback_used": false,
          "image_sha256": "9f2c1a",
          "model_calls": 2,
          "tokens": {"prompt_tokens": 1600, "completion_tokens": 240, "total_tokens": 1840},
          "elapsed_ms": 8421,
          "cache_hit": false,
          "ok": \(ok)
        }
        """
    }
}
