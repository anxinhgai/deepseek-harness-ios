import SwiftUI

struct ConsoleView: View {
    @State private var selection: ConsoleSection = .tasks

    var body: some View {
        VStack(spacing: 0) {
            Picker("Trang điều khiển", selection: $selection) {
                ForEach(ConsoleSection.allCases) { section in
                    Label(section.title, systemImage: section.systemImage)
                        .tag(section)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(HarnessTheme.surface)
            .accessibilityHint("Chuyển giữa tác vụ và quỹ đạo")

            Divider()

            Group {
                switch selection {
                case .tasks:
                    WorkStateView()
                case .trajectory:
                    TrajectoryView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(HarnessTheme.pageBackground)
        .navigationTitle(selection.navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private enum ConsoleSection: String, CaseIterable, Identifiable {
    case tasks
    case trajectory

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tasks: "Tác vụ"
        case .trajectory: "Quỹ đạo"
        }
    }

    var navigationTitle: String {
        switch self {
        case .tasks: "Trạng thái tác vụ"
        case .trajectory: "Quỹ đạo"
        }
    }

    var systemImage: String {
        switch self {
        case .tasks: "checklist"
        case .trajectory: "point.3.connected.trianglepath.dotted"
        }
    }
}
