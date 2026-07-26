@preconcurrency import AVFoundation
import Dispatch
import Foundation
import PaperBook

final class CameraPhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    typealias Completion =
        @Sendable (
            Int64,
            Result<CameraCapturedPhoto, CameraCaptureError>,
        ) -> Void

    private let requestID: Int64
    private let expectedFileType: OriginalImageFileType
    private let callbackQueue: DispatchQueue
    private let lock = NSLock()

    private var completion: Completion?
    private var processingResult: Result<CameraCapturedPhoto, CameraCaptureError>?
    private var isCancelled = false

    init(
        requestID: Int64,
        expectedFileType: OriginalImageFileType,
        callbackQueue: DispatchQueue,
        completion: @escaping Completion,
    ) {
        self.requestID = requestID
        self.expectedFileType = expectedFileType
        self.callbackQueue = callbackQueue
        self.completion = completion
    }

    func cancel() {
        lock.withLock {
            isCancelled = true
            completion = nil
            processingResult = nil
        }
    }

    func photoOutput(
        _: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: (any Error)?,
    ) {
        let result = Self.makeResult(
            photo: photo,
            error: error,
            expectedFileType: expectedFileType,
        )

        lock.withLock {
            guard !isCancelled, processingResult == nil else {
                return
            }
            processingResult = result
        }
    }

    func photoOutput(
        _: AVCapturePhotoOutput,
        didFinishCaptureFor _: AVCaptureResolvedPhotoSettings,
        error: (any Error)?,
    ) {
        let finalResult: Result<CameraCapturedPhoto, CameraCaptureError> = if let error {
            .failure(Self.captureFailure(from: error))
        } else {
            lock.withLock {
                processingResult
                    ?? .failure(
                        .captureFailed(
                            detail: "The photo capture completed without encoded image data.",
                        ),
                    )
            }
        }

        let completion = lock.withLock {
            guard !isCancelled else {
                return nil as Completion?
            }

            defer {
                self.completion = nil
                processingResult = nil
            }
            return self.completion
        }

        guard let completion else {
            return
        }

        callbackQueue.async { [requestID] in
            completion(requestID, finalResult)
        }
    }

    private static func makeResult(
        photo: AVCapturePhoto,
        error: (any Error)?,
        expectedFileType: OriginalImageFileType,
    ) -> Result<CameraCapturedPhoto, CameraCaptureError> {
        if let error {
            return .failure(captureFailure(from: error))
        }

        guard let encodedImage = photo.fileDataRepresentation() else {
            return .failure(.emptyEncodedImage)
        }

        do {
            try CameraEncodedImageValidator.validate(
                encodedImage,
                expected: expectedFileType,
            )
            return .success(
                CameraCapturedPhoto(
                    encodedImage: encodedImage,
                    fileType: expectedFileType,
                    capturedAt: Date(),
                ),
            )
        } catch let error as CameraCaptureError {
            return .failure(error)
        } catch {
            return .failure(
                .captureFailed(
                    detail: "The encoded photo could not be validated.",
                ),
            )
        }
    }

    private static func captureFailure(
        from error: any Error,
    ) -> CameraCaptureError {
        let nsError = error as NSError
        return .captureFailed(
            detail: "The photo capture failed (\(nsError.domain) \(nsError.code)).",
        )
    }
}
