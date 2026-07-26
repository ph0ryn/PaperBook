import Foundation
import ImageIO
import PaperBook
import UniformTypeIdentifiers

enum CameraEncodedImageValidator {
    static func validate(
        _ data: Data,
        expected fileType: OriginalImageFileType,
    ) throws {
        guard !data.isEmpty else {
            throw CameraCaptureError.emptyEncodedImage
        }

        guard
            let imageSource = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetCount(imageSource) > 0,
            let encodedTypeIdentifier = CGImageSourceGetType(imageSource),
            let encodedType = UTType(encodedTypeIdentifier as String),
            let expectedType = UTType(fileType.uniformTypeIdentifier),
            encodedType == expectedType
        else {
            throw CameraCaptureError.encodedImageTypeMismatch(
                expected: fileType,
            )
        }
    }
}
