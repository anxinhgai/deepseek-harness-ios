import PhotosUI
import SwiftUI
import UIKit

/// Host VC trình bày picker hệ thống trong `viewDidAppear` — đúng thời điểm
/// host đã gắn vào cửa sổ. Trình bày bằng DispatchQueue.main.async ngay
/// trong makeUIViewController khiến host chưa vào cửa sổ nên `present`
/// thất bại âm thầm: người dùng chỉ thấy màn đen của sheet/cover.
final class PresenterViewController: UIViewController {
    var onAppear: (() -> Void)?
    private var didAppear = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didAppear else { return }
        didAppear = true
        let action = onAppear
        onAppear = nil
        action?()
    }
}

/// Camera chụp ảnh qua UIImagePickerController do UIKit tự trình bày.
///
/// Bản trước nhét thẳng UIImagePickerController làm nội dung sheet SwiftUI:
/// sau khi bấm chụp, picker hệ thống muốn hiện màn xem trước ("Dùng ảnh")
/// trong khi sheet bị đóng cùng lúc — máy đứng yên, không thấy bức ảnh nào.
/// Ở đây picker được trình bày/tắt bởi chính UIKit; completion chỉ chạy
/// sau khi picker đã tắt hẳn.
@MainActor
struct CameraPicker: UIViewControllerRepresentable {
    let completion: @MainActor (Data?) -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        let host = PresenterViewController()
        host.view.backgroundColor = .black
        context.coordinator.hostViewController = host
        host.onAppear = { [weak host] in
            guard let host else { return }
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                context.coordinator.finish(nil)
                return
            }
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
            picker.delegate = context.coordinator
            context.coordinator.picker = picker
            host.present(picker, animated: true)
        }
        return host
    }

    func updateUIViewController(
        _ uiViewController: UIViewController,
        context: Context
    ) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(completion: completion)
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        weak var hostViewController: UIViewController?
        weak var picker: UIImagePickerController?
        private let completion: @MainActor (Data?) -> Void
        private var didFinish = false

        init(completion: @escaping @MainActor (Data?) -> Void) {
            self.completion = completion
        }

        func finish(_ data: Data?) {
            guard !didFinish else { return }
            didFinish = true
            let completion = self.completion
            if let picker, picker.presentingViewController != nil {
                picker.dismiss(animated: true) {
                    Task { @MainActor in completion(data) }
                }
            } else {
                Task { @MainActor in completion(data) }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            finish(nil)
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let image = info[.originalImage] as? UIImage
            finish(image?.jpegData(compressionQuality: 0.9))
        }
    }
}

/// Chọn nhiều ảnh từ thư viện qua PHPickerViewController do UIKit trình bày
/// (thay SwiftUI .photosPicker vốn báo "Unable to Load Photos" trên iOS 16
/// khi bật picker ngay lúc menu "+" đang đóng).
@MainActor
struct HarnessPhotoPicker: UIViewControllerRepresentable {
    let onPick: @MainActor ([Data]) -> Void
    let onCancel: @MainActor () -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        let host = PresenterViewController()
        host.view.backgroundColor = .black
        context.coordinator.hostViewController = host
        host.onAppear = { [weak host] in
            guard let host else { return }
            var configuration = PHPickerConfiguration(photoLibrary: .shared())
            configuration.filter = .images
            configuration.selectionLimit = 0
            let picker = PHPickerViewController(configuration: configuration)
            picker.delegate = context.coordinator
            context.coordinator.picker = picker
            host.present(picker, animated: true)
        }
        return host
    }

    func updateUIViewController(
        _ uiViewController: UIViewController,
        context: Context
    ) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        weak var hostViewController: UIViewController?
        weak var picker: PHPickerViewController?
        private let onPick: @MainActor ([Data]) -> Void
        private let onCancel: @MainActor () -> Void
        private var didFinish = false

        init(
            onPick: @escaping @MainActor ([Data]) -> Void,
            onCancel: @escaping @MainActor () -> Void
        ) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        private func finish(datas: [Data], cancelled: Bool) {
            guard !didFinish else { return }
            didFinish = true
            let onPick = self.onPick
            let onCancel = self.onCancel
            if let picker, picker.presentingViewController != nil {
                picker.dismiss(animated: true) {
                    Task { @MainActor in
                        if cancelled {
                            onCancel()
                        } else {
                            onPick(datas)
                        }
                    }
                }
            } else {
                Task { @MainActor in
                    if cancelled {
                        onCancel()
                    } else {
                        onPick(datas)
                    }
                }
            }
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            if results.isEmpty {
                finish(datas: [], cancelled: true)
                return
            }
            var datas: [Data] = []
            let datasLock = NSLock()
            let group = DispatchGroup()
            for result in results {
                let provider = result.itemProvider
                guard provider.canLoadObject(ofClass: UIImage.self) else { continue }
                group.enter()
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    defer { group.leave() }
                    if let image = object as? UIImage,
                       let data = image.jpegData(compressionQuality: 0.85) {
                        datasLock.lock()
                        datas.append(data)
                        datasLock.unlock()
                    }
                }
            }
            group.notify(queue: .main) { [weak self] in
                self?.finish(datas: datas, cancelled: false)
            }
        }
    }
}

enum CameraPickerError: LocalizedError {
    case noImageData

    var errorDescription: String? {
        "Không đọc được ảnh đã chọn."
    }
}
