import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import ToolKitCore

final class EnginePipelineTests: XCTestCase {
    func testCancellationFlagFlowsThroughSink() {
        let flag = CancellationFlag()
        let sink = CallbackProgressSink(isCancelled: { flag.isCancelled }) { _, _ in }
        XCTAssertFalse(sink.isCancelled)
        flag.cancel()
        XCTAssertTrue(sink.isCancelled)
    }

    func testCallbackSinkKeepsLegacyInitializer() {
        let sink = CallbackProgressSink { _, _ in }
        XCTAssertFalse(sink.isCancelled)
    }

    /// The Run bar cancels by setting a token, not by cancelling the task that
    /// awaits the engine. The engine must observe the token while it works.
    func testCancelStopsGraphicsWorkWithinOneSecond() async throws {
        let catalog = try CatalogLoader.load()
        let spec = try XCTUnwrap(catalog.tools.first { $0.id == "image-effects" })

        let side = 3200
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(CGColor(red: 0.35, green: 0.2, blue: 0.75, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let image = try XCTUnwrap(context.makeImage())

        let buffer = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(buffer, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        let flag = CancellationFlag()
        let sink = CallbackProgressSink(isCancelled: { flag.isCancelled }) { _, _ in }
        let file = NamedBytes(name: "big.png", data: buffer as Data, typeIdentifier: "image/png")

        let work = Task {
            try await EngineRegistry.run(
                spec: spec,
                files: [file],
                userValues: ["effect": .string("sketch")],
                progress: sink
            )
        }

        try await Task.sleep(nanoseconds: 40_000_000)
        let cancelTime = Date()
        flag.cancel()

        do {
            _ = try await work.value
            XCTFail("expected cancellation")
        } catch let error as EngineError {
            guard case .cancelled = error else {
                return XCTFail("expected cancelled, got \(error)")
            }
            XCTAssertLessThan(Date().timeIntervalSince(cancelTime), 1.0, "cancellation must stop work within one second")
        }
    }
}
