import Foundation

#if os(iOS)
import CoreImage
import UIKit
import Vision
#endif

/// On-device QR code tools. Generation uses CoreImage; scanning uses Vision.
/// Both stay inside the app container and the caller's workspace.
enum QRCodeToolKit {
    static let approvedNames: Set<String> = [
        "qr_generate",
        "qr_scan"
    ]

    static func makeTools(store: WorkspaceStore) -> [any LocalAgentTool] {
        [
            QRGenerateTool(store: store),
            QRScanTool(store: store)
        ]
    }
}

struct QRGenerateTool: LocalAgentTool {
    let store: WorkspaceStore

    let definition = ModelToolDefinition(
        name: "qr_generate",
        description: "Generate a QR code PNG from bounded text on-device (CoreImage) and save it into the workspace; returns the workspace path.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "text": .object(["type": .string("string"), "maxLength": .number(2_048)]),
                "filename": .object(["type": .string("string"), "description": .string("Optional file name, must end with .png")]),
                "scale": .object(["type": .string("integer"), "minimum": .number(4), "maximum": .number(20)])
            ]),
            "required": .array([.string("text")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .sideEffect

    init(store: WorkspaceStore) {
        self.store = store
    }

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["text", "filename", "scale"])
        _ = try arguments.requiredString("text", maximumUTF8Bytes: 2_048)
        if let filename = arguments["filename"]?.stringValue, !filename.isEmpty, filename.utf8.count <= 128 {
            guard filename.hasSuffix(".png"), !filename.contains("/"), !filename.contains("..") else {
                throw LocalToolError.invalidField(field: "filename", reason: "phải kết thúc bằng .png và không chứa dấu / hoặc ..")
            }
        }
        if let scale = arguments["scale"] {
            guard case let .number(value) = scale, value.rounded() == value, (4...20).contains(Int(value)) else {
                throw LocalToolError.invalidArguments
            }
        }
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Tạo mã QR PNG lưu vào workspace"
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let text = try arguments.requiredString("text", maximumUTF8Bytes: 2_048)
#if os(iOS)
        let scale = (arguments["scale"].flatMap { if case let .number(v) = $0 { return Int(v) } else { return nil } }) ?? 10
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
            throw MobileNativeToolError.hardwareUnavailable("CoreImage")
        }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else {
            throw MobileNativeToolError.invalidSystemResult("QR")
        }
        let context = CIContext()
        let extent = output.extent
        guard let cgImage = context.createCGImage(output, from: extent) else {
            throw MobileNativeToolError.invalidSystemResult("QR")
        }
        let uiImage = UIImage(cgImage: cgImage)
        let pixelSize = max(1, Int(extent.width)) * scale / max(1, Int(extent.width))
        _ = pixelSize
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: extent.width * CGFloat(scale), height: extent.height * CGFloat(scale)))
        let png = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: extent.width * CGFloat(scale), height: extent.height * CGFloat(scale)))
            uiImage.draw(in: CGRect(x: 0, y: 0, width: extent.width * CGFloat(scale), height: extent.height * CGFloat(scale)))
        }
        guard let pngData = png.pngData(), !pngData.isEmpty else {
            throw MobileNativeToolError.invalidSystemResult("QR PNG")
        }
        let baseName = arguments["filename"]?.stringValue?.isEmpty == false ? arguments["filename"]!.stringValue! : "qr-code.png"
        let reference = try await store.stageFileAttachment(data: pngData, filename: baseName)
        return JSONValue.object([
            "path": .string(reference.path),
            "displayName": .string(reference.displayName),
            "byteCount": .number(Double(reference.byteCount))
        ]).displayText
#else
        throw MobileNativeToolError.hardwareUnavailable("CoreImage")
#endif
    }
}

struct QRScanTool: LocalAgentTool {
    let store: WorkspaceStore

    let definition = ModelToolDefinition(
        name: "qr_scan",
        description: "Decode QR/barcode payloads from a PNG or JPEG image already inside the workspace, on-device with Vision.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "path": .object(["type": .string("string"), "description": .string("Workspace-relative image path, e.g. Attachments/xxx.png")])
            ]),
            "required": .array([.string("path")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .localState

    init(store: WorkspaceStore) {
        self.store = store
    }

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["path"])
        _ = try arguments.requiredString("path", maximumUTF8Bytes: 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Quét mã QR/barcode từ ảnh trong workspace bằng Vision"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let path = try arguments.requiredString("path", maximumUTF8Bytes: 1_024)
#if os(iOS)
        let data = try await store.readWorkspaceBytes(path: path, maximumBytes: 16 * 1_024 * 1_024)
        guard let image = CIImage(data: data) ?? UIImage(data: data)?.cgImage.map({ CIImage(cgImage: $0) }) else {
            throw MobileNativeToolError.invalidSystemResult("ảnh không đọc được")
        }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.QR, .code128, .code39, .ean13, .ean8, .pdf417]
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        try handler.perform([request])
        let payloads = (request.results ?? []).compactMap { ($0 as? VNBarcodeObservation)?.payloadStringValue }
        return JSONValue.object([
            "count": .number(Double(payloads.count)),
            "payloads": .array(payloads.map(JSONValue.string))
        ]).displayText
#else
        throw MobileNativeToolError.hardwareUnavailable("Vision")
#endif
    }
}
