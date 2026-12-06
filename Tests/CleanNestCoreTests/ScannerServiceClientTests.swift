import Foundation
import XCTest
@testable import CleanNestCore

final class ScannerServiceClientTests: XCTestCase {
    func testSuccessfulResponseUsesVersionedJSONAndClosesConnection() async throws {
        let request = makeRequest()
        let response = CleanupScannerResponse(
            requestID: request.requestID,
            candidates: [],
            insights: .empty,
            session: CleanupScanSession(
                requestID: request.requestID,
                startedAt: Date(timeIntervalSince1970: 1),
                completedAt: Date(timeIntervalSince1970: 2),
                elapsedSeconds: 1,
                roots: [],
                insights: .empty,
                candidates: []
            ),
            elapsedSeconds: 1
        )
        let proxy = FakeScannerProxy()
        proxy.cleanupData = try ScannerServiceCodec.encode(response)
        let connection = FakeScannerConnection(proxy: proxy)
        let client = ScannerServiceClient { connection }

        let decoded = try await client.scanCleanup(request)

        XCTAssertEqual(decoded, response)
        XCTAssertTrue(connection.didResume)
        XCTAssertTrue(connection.didInvalidate)
    }

    func testProtocolMismatchFailsBeforeInvokingScan() async {
        let proxy = FakeScannerProxy()
        proxy.version = CleanNestScannerService.protocolVersion + 1
        let connection = FakeScannerConnection(proxy: proxy)
        let client = ScannerServiceClient { connection }

        do {
            _ = try await client.scanCleanup(makeRequest())
            XCTFail("A protocol mismatch must not invoke the scan")
        } catch {
            XCTAssertEqual(
                error as? ScannerServiceClientError,
                .protocolMismatch(
                    expected: CleanNestScannerService.protocolVersion,
                    received: CleanNestScannerService.protocolVersion + 1
                )
            )
        }
        XCTAssertEqual(proxy.cleanupCallCount, 0)
        XCTAssertTrue(connection.didInvalidate)
    }

    func testInvalidResponseDoesNotPublishPartialResult() async {
        let proxy = FakeScannerProxy()
        proxy.cleanupData = Data("not-json".utf8)
        let connection = FakeScannerConnection(proxy: proxy)
        let client = ScannerServiceClient { connection }

        do {
            _ = try await client.scanCleanup(makeRequest())
            XCTFail("Invalid JSON must not produce a response")
        } catch {
            XCTAssertEqual(error as? ScannerServiceClientError, .invalidResponse)
        }
        XCTAssertTrue(connection.didInvalidate)
    }

    func testInterruptionFinishesRequestAndClosesConnection() async {
        let proxy = FakeScannerProxy()
        proxy.holdsCleanup = true
        let connection = FakeScannerConnection(proxy: proxy)
        proxy.onCleanup = { connection.interruptionHandler?() }
        let client = ScannerServiceClient { connection }

        do {
            _ = try await client.scanCleanup(makeRequest())
            XCTFail("An interrupted connection must fail")
        } catch {
            XCTAssertEqual(error as? ScannerServiceClientError, .interrupted)
        }
        XCTAssertTrue(connection.didInvalidate)
    }

    func testInvalidationFinishesRequestAndDoesNotFallback() async {
        let proxy = FakeScannerProxy()
        proxy.holdsCleanup = true
        let connection = FakeScannerConnection(proxy: proxy)
        proxy.onCleanup = { connection.invalidationHandler?() }
        let client = ScannerServiceClient { connection }

        do {
            _ = try await client.scanCleanup(makeRequest())
            XCTFail("An invalidated connection must fail")
        } catch {
            XCTAssertEqual(error as? ScannerServiceClientError, .unavailable)
        }
        XCTAssertTrue(connection.didInvalidate)
    }

    func testCancellationReachesServiceAndReturnsCancellationError() async {
        let request = makeRequest()
        let proxy = FakeScannerProxy()
        proxy.holdsCleanup = true
        let connection = FakeScannerConnection(proxy: proxy)
        let started = expectation(description: "scan started")
        proxy.onCleanup = { started.fulfill() }
        let client = ScannerServiceClient { connection }
        let task = Task {
            try await client.scanCleanup(request)
        }

        await fulfillment(of: [started], timeout: 1)
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Cancellation must not publish a completed response")
        } catch is CancellationError {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(proxy.cancelledRequestIDs, [request.requestID])
        XCTAssertTrue(connection.didInvalidate)
    }

    func testUnansweredHandshakeTimesOutWithoutInvokingScan() async {
        let proxy = FakeScannerProxy()
        proxy.holdsProtocolVersion = true
        let connection = FakeScannerConnection(proxy: proxy)
        let client = ScannerServiceClient(
            connectionFactory: { connection },
            handshakeTimeout: 0.02
        )

        do {
            _ = try await client.scanCleanup(makeRequest())
            XCTFail("An unanswered handshake must fail closed")
        } catch {
            XCTAssertEqual(error as? ScannerServiceClientError, .unavailable)
        }
        XCTAssertEqual(proxy.cleanupCallCount, 0)
        XCTAssertTrue(connection.didInvalidate)
    }

    func testIdleExitCoordinatorIgnoresStaleTimerAfterNewConnectionAccepted() {
        let box = IdleExitTestRecorder()

        let coordinator = XPCIdleExitCoordinator(
            idleGraceInterval: 0.05,
            scheduleWorkItem: { _, item in box.recordScheduled(item) },
            onExit: { box.recordExit() }
        )

        // Connection 1 connects and invalidates, scheduling exit timer for generation 1.
        coordinator.connectionAccepted()
        coordinator.connectionDidInvalidate()
        let firstItem = box.scheduledItems().first
        XCTAssertNotNil(firstItem)
        XCTAssertEqual(firstItem?.isCancelled, false)

        // Connection 2 arrives before timer 1 fires: timer 1 must be cancelled immediately.
        coordinator.connectionAccepted()
        XCTAssertEqual(firstItem?.isCancelled, true)

        // Even if connection 2 also invalidates and stale timer 1's closure runs
        // (simulating an in-flight GCD callback racing with cancel), generation guard blocks exit.
        coordinator.connectionDidInvalidate()
        let items = box.scheduledItems()
        XCTAssertEqual(items.count, 2)

        items[0].perform()
        coordinator.fireScheduledExitIfStillIdle(expectedGeneration: 1)
        XCTAssertEqual(box.exitCount(), 0)

        // Only the latest generation timer triggers exit once idle.
        items[1].perform()
        XCTAssertEqual(box.exitCount(), 1)
    }

    func testIdleExitCoordinatorWaitsForAllConcurrentConnectionsToInvalidate() {
        let box = IdleExitTestRecorder()

        let coordinator = XPCIdleExitCoordinator(
            idleGraceInterval: 0.05,
            scheduleWorkItem: { _, item in box.recordScheduled(item) },
            onExit: { box.recordExit() }
        )

        coordinator.connectionAccepted()
        coordinator.connectionAccepted()
        coordinator.connectionDidInvalidate()
        XCTAssertEqual(box.scheduledItems().count, 0)
        XCTAssertEqual(box.exitCount(), 0)

        coordinator.connectionDidInvalidate()
        let items = box.scheduledItems()
        XCTAssertEqual(items.count, 1)
        items.last?.perform()
        XCTAssertEqual(box.exitCount(), 1)
    }

    private func makeRequest() -> CleanupScannerRequest {
        CleanupScannerRequest(
            requestID: "client-test",
            homeDirectory: URL(fileURLWithPath: "/tmp/CleanNestClientTests", isDirectory: true),
            includeApplicationCaches: false,
            includeMediaAndDuplicates: false,
            developerMode: false
        )
    }
}

private final class FakeScannerConnection: ScannerServiceConnection {
    let proxy: FakeScannerProxy
    var interruptionHandler: (() -> Void)?
    var invalidationHandler: (() -> Void)?
    private(set) var didResume = false
    private(set) var didInvalidate = false

    init(proxy: FakeScannerProxy) {
        self.proxy = proxy
    }

    func resume() {
        didResume = true
    }

    func invalidate() {
        didInvalidate = true
    }

    func remoteObjectProxyWithErrorHandler(_ handler: @escaping (Error) -> Void) -> Any {
        proxy
    }
}

private final class FakeScannerProxy: NSObject, CleanNestScannerXPCProtocol {
    var version = CleanNestScannerService.protocolVersion
    var cleanupData: Data?
    var cleanupError: NSError?
    var holdsProtocolVersion = false
    var holdsCleanup = false
    var onCleanup: (() -> Void)?
    private(set) var cleanupCallCount = 0
    private(set) var cancelledRequestIDs: [String] = []
    private var pendingCleanupReply: ((Data?, NSError?) -> Void)?

    func protocolVersion(withReply reply: @escaping (Int) -> Void) {
        if !holdsProtocolVersion { reply(version) }
    }

    func scanCleanup(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        cleanupCallCount += 1
        if holdsCleanup {
            pendingCleanupReply = reply
            onCleanup?()
            return
        }
        reply(cleanupData, cleanupError)
    }

    func scanDisk(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        reply(nil, nil)
    }

    func scanSystemData(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        reply(nil, nil)
    }

    func scanAgentWorkspace(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        reply(nil, nil)
    }

    func progress(for requestID: String, withReply reply: @escaping (Data?) -> Void) {
        reply(nil)
    }

    func cancel(requestID: String, withReply reply: @escaping () -> Void) {
        cancelledRequestIDs.append(requestID)
        pendingCleanupReply?(
            nil,
            NSError(domain: "com.zone.cleannest.scanner", code: 12)
        )
        pendingCleanupReply = nil
        reply()
    }
}

private final class IdleExitTestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [DispatchWorkItem] = []
    private var exits = 0

    func recordScheduled(_ item: DispatchWorkItem) {
        lock.withLock { items.append(item) }
    }

    func recordExit() {
        lock.withLock { exits += 1 }
    }

    func scheduledItems() -> [DispatchWorkItem] {
        lock.withLock { items }
    }

    func exitCount() -> Int {
        lock.withLock { exits }
    }
}
