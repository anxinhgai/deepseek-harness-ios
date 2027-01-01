import SwiftUI

/// In-chat quick controls popover (the "brain" button in the composer):
/// - Bật/tắt suy nghĩ (thinking) và chọn mức effort ngay trong đoạn chat
/// - Tốc độ x2 (chạy song song nhiều công cụ an toàn hơn)
/// - Đường dẫn workspace riêng của phiên chat này
struct ChatQuickControls: View {
    @EnvironmentObject private var model: AppModel
    @State private var errorMessage: String?
    @State private var copiedPath = false

    private var reasoningBinding: Binding<ReasoningMode> {
        Binding(
            get: { model.effectiveReasoningMode },
            set: { mode in
                Task {
                    do {
                        try await model.setSessionReasoningMode(mode)
                        errorMessage = nil
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            }
        )
    }

    private var speedBinding: Binding<ResponseSpeedMode> {
        Binding(
            get: { model.effectiveResponseSpeed },
            set: { speed in
                Task {
                    do {
                        try await model.setSessionResponseSpeed(speed)
                        errorMessage = nil
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Điều khiển nhanh của phiên")
                .font(.headline)

            Toggle(isOn: Binding(
                get: { model.effectiveReasoningMode != .off },
                set: { on in
                    reasoningBinding.wrappedValue = on
                        ? (model.effectiveReasoningMode == .off ? .high : model.effectiveReasoningMode)
                        : .off
                }
            )) {
                Label("Suy nghĩ (thinking)", systemImage: "brain")
            }
            .disabled(model.isRunning)

            if model.effectiveReasoningMode != .off {
                Picker("Mức suy nghĩ", selection: reasoningBinding) {
                    ForEach(ReasoningMode.allCases.filter {
                        $0 != .providerDefault && $0 != .off
                    }) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .disabled(model.isRunning)
            }

            Picker("Tốc độ", selection: speedBinding) {
                ForEach(ResponseSpeedMode.allCases) { speed in
                    Text(speed.title).tag(speed)
                }
            }
            .pickerStyle(.menu)
            .disabled(model.isRunning)

            Text("Tốc độ Nhanh x2 chạy song song tối đa 4 công cụ an toàn cùng lúc (mặc định 2) để giảm thời gian chờ của các tác vụ nhiều bước.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Button {
                UIPasteboard.general.string = "/workspace/\(model.activeSessionWorkspacePath())"
                copiedPath = true
            } label: {
                Label(
                    copiedPath
                        ? "Đã sao chép: /workspace/\(model.activeSessionWorkspacePath())"
                        : "Workspace của phiên: /workspace/\(model.activeSessionWorkspacePath())",
                    systemImage: "folder"
                )
            }
            .font(.subheadline)

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}
