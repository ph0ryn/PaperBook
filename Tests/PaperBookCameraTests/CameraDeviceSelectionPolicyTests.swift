import PaperBook
@testable import PaperBookCamera
import Testing

struct CameraDeviceSelectionPolicyTests {
    @Test func `requested stable identifier selects the matching camera`() {
        let devices = [
            camera(id: "built-in", name: "Camera", kind: .builtIn),
            camera(id: "iphone", name: "Camera", kind: .continuity),
        ]

        let selectedID = CameraDeviceSelectionPolicy.resolvedDeviceID(
            devices: devices,
            requestedDeviceID: "iphone",
        )

        #expect(selectedID == "iphone")
    }

    @Test func `missing request falls back deterministically to built in`() {
        let devices = [
            camera(id: "iphone", name: "iPhone", kind: .continuity),
            camera(id: "built-in", name: "Mac Camera", kind: .builtIn),
        ]

        let selectedID = CameraDeviceSelectionPolicy.resolvedDeviceID(
            devices: devices,
            requestedDeviceID: "disconnected",
        )

        #expect(selectedID == "built-in")
    }

    @Test func `preferred stable identifier is used when no request is present`() {
        let devices = [
            camera(id: "iphone", name: "iPhone", kind: .continuity),
            camera(id: "built-in", name: "Mac Camera", kind: .builtIn),
        ]

        let selectedID = CameraDeviceSelectionPolicy.resolvedDeviceID(
            devices: devices,
            requestedDeviceID: nil,
            preferredDeviceID: "iphone",
        )

        #expect(selectedID == "iphone")
    }

    @Test func `explicit request wins over preferred stable identifier`() {
        let devices = [
            camera(id: "iphone", name: "iPhone", kind: .continuity),
            camera(id: "built-in", name: "Mac Camera", kind: .builtIn),
        ]

        let selectedID = CameraDeviceSelectionPolicy.resolvedDeviceID(
            devices: devices,
            requestedDeviceID: "built-in",
            preferredDeviceID: "iphone",
        )

        #expect(selectedID == "built-in")
    }

    @Test func `display order groups built in and continuity cameras`() {
        let devices = [
            camera(id: "iphone-b", name: "B iPhone", kind: .continuity),
            camera(id: "built-in", name: "Mac Camera", kind: .builtIn),
            camera(id: "iphone-a", name: "A iPhone", kind: .continuity),
        ]

        let ordered = CameraDeviceSelectionPolicy.ordered(devices)

        #expect(
            ordered.map(\.id)
                == ["built-in", "iphone-a", "iphone-b"],
        )
    }

    @Test func `no connected camera produces no selection`() {
        #expect(
            CameraDeviceSelectionPolicy.resolvedDeviceID(
                devices: [],
                requestedDeviceID: nil,
            ) == nil,
        )
    }

    private func camera(
        id: String,
        name: String,
        kind: CameraDeviceKind,
    ) -> CameraDeviceDescriptor {
        CameraDeviceDescriptor(id: id, name: name, kind: kind)
    }
}
