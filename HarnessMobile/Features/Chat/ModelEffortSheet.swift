import SwiftUI

/// Claude-style sheet opened from the composer's "<mô hình> · <mức nỗ lực>"
/// chip: effort list with checkmarks and a cost warning on "Tối đa", a
/// "Suy nghĩ" toggle, a "Nhanh x2" speed toggle, and the model list below.
struct ModelEffortSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private let effortLevels: [ReasoningMode] = [.minimal, .low, .medium, .high, .xhigh, .max]
    private let effortTitles: [ReasoningMode: String] = [
        .minimal: "Tối thiểu",
        .low: "Thấp",
        .medium: "Trung bình",
        .high: "Cao",
        .xhigh: "Cao hơn",
        .max: "Tối đa"
    ]

    var body: some View {
        List {
            Section {
                ForEach(effortLevels, id: \.id) { level in
                    Button {
                        applyEffort(level)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(effortTitles[level] ?? level.title)
                                        .font(.body)
                                    if level == .medium {
                                        Text("Được đề xuất")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.secondary.opacity(0.14), in: Capsule())
                                    }
                                }
                                if level == .max {
                                    Label("Mức sử dụng gấp 3,5× trở lên", systemImage: "exclamationmark.triangle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            if model.effectiveReasoningMode == level {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isRunning)
                }
            } header: {
                Text("Mức nỗ lực")
            } footer: {
                Text("Nhanh nhất cho câu trả lời tức thì. Mức cao giúp tác vụ phức tạp hơn nhưng tốn nhiều token và thời gian hơn.")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { model.effectiveReasoningMode != .off },
                    set: { on in
                        let target: ReasoningMode = on
                            ? (model.effectiveReasoningMode == .off ? .medium : model.effectiveReasoningMode)
                            : .off
                        applyEffort(target)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Suy nghĩ")
                            .font(.body)
                        Text("Có thể suy nghĩ cho tác vụ phức tạp hơn")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(model.isRunning)

                Toggle(isOn: Binding(
                    get: { model.effectiveResponseSpeed == .double },
                    set: { on in
                        Task {
                            try? await model.setSessionResponseSpeed(on ? .double : .standard)
                        }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tốc độ Nhanh x2")
                            .font(.body)
                        Text("Chạy song song nhiều công cụ hơn để tác vụ nhiều bước nhanh hơn")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(model.isRunning)
            }

            Section {
                ForEach(model.availableModels, id: \.id) { available in
                    Button {
                        selectModel(available.id)
                    } label: {
                        HStack {
                            Text(available.name?.isEmpty == false ? available.name! : available.id)
                                .font(.body)
                            Spacer()
                            if model.effectiveConfiguration.model == available.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Mô hình")
            } footer: {
                Text("Mô hình áp dụng cho phiên hiện tại. Cấu hình nhà cung cấp và API key ở Cài đặt → Mô hình & Nhà cung cấp.")
            }
        }
        .listStyle(.insetGrouped)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func applyEffort(_ level: ReasoningMode) {
        Task {
            try? await model.setSessionReasoningMode(level)
        }
    }

    private func selectModel(_ modelID: String) {
        Task {
            var draft = model.effectiveConfiguration
            draft.model = modelID
            try? await model.setSessionModelConfiguration(draft)
            dismiss()
        }
    }
}
