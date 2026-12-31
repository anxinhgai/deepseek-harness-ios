import Foundation

/// Native, workspace-scoped projection of the upstream dsh-skill registry.
/// The mobile implementation deliberately keeps discovery inside the app's
/// private workspace instead of watching arbitrary host directories.
enum MobileSkillSource: String, Codable, Sendable, Equatable, CaseIterable {
    /// Skills shipped inside the app, mirroring upstream `dsh-skill-badge`
    /// and any other bundled provider. Workspace skills keep winning on a
    /// name collision so a local copy can always override a bundle.
    case bundled
    case projectDSH = "project-dsh"
    case projectAgents = "project-agents"
    case custom

    var rank: Int {
        switch self {
        case .bundled:
            0
        case .projectDSH:
            100
        case .projectAgents:
            200
        case .custom:
            300
        }
    }
}

struct MobileSkillInvocationPolicy: Codable, Sendable, Equatable {
    let modelInvocable: Bool
    let userInvocable: Bool

    init(modelInvocable: Bool = true, userInvocable: Bool = true) {
        self.modelInvocable = modelInvocable
        self.userInvocable = userInvocable
    }
}

struct MobileSkillSummary: Codable, Sendable, Equatable, Identifiable {
    let name: String
    let description: String
    let whenToUse: String?
    let invocation: MobileSkillInvocationPolicy
    let source: MobileSkillSource
    let path: String
    let resourceBase: String

    var id: String { name }
}

struct MobileSkillDefinition: Codable, Sendable, Equatable {
    let summary: MobileSkillSummary
    let content: String
}

enum MobileSkillError: LocalizedError, Sendable, Equatable {
    case invalidName(String)
    case unknownSkill(String)
    case modelInvocationDisabled(String)

    var errorDescription: String? {
        switch self {
        case let .invalidName(name):
            "Tên Skill không hợp lệ: \(name)."
        case let .unknownSkill(name):
            "Skill \(name) không tồn tại, không hợp lệ hoặc đã bị gỡ."
        case let .modelInvocationDisabled(name):
            "Skill \(name) mô hình không gọi được, chỉ người dùng bật tường minh được."
        }
    }
}

/// Mirrors upstream `dsh-skill-badge`: a bundled skill that tells the model
/// how to attach the official "powered by dsh" badge instead of restyling one.
/// Upstream ships it disabled so each deployment opts in, and mobile keeps
/// that default — `modelInvocable` stays false until an explicit switch.
enum MobileBundledSkills {
    static let badge: MobileSkillDefinition = {
        let summary = MobileSkillSummary(
            name: "dsh-badge",
            description: """
            Add the official “powered by dsh” badge to documents, pull requests, \
            merge requests, and other content produced with DeepSeek Harness. Use \
            whenever creating a pull request or merge request. Also use when the user \
            asks for a dsh badge, powered-by-dsh attribution, or a reusable dsh badge \
            asset or snippet.
            """,
            whenToUse: "Creating a PR/MR, or when the user asks for a dsh badge or powered-by-dsh attribution.",
            invocation: MobileSkillInvocationPolicy(
                modelInvocable: false,
                userInvocable: true
            ),
            source: .bundled,
            path: "bundled/dsh-badge/SKILL.md",
            resourceBase: "bundled/dsh-badge"
        )
        return MobileSkillDefinition(summary: summary, content: badgeBody)
    }()

    static let reverseAnalysis: MobileSkillDefinition = {
        let summary = MobileSkillSummary(
            name: "reverse-engineering",
            description: """
            Phân tích file IPA, APK, EXE, ZIP và các gói nhị phân người dùng đính kèm: \
            nhận diện định dạng, liệt kê cấu trúc, đọc metadata và strings nổi bật, \
            rồi báo cáo thành phần và chức năng suy ra. Dùng khi người dùng muốn \
            dịch ngược, mổ xẻ, xem bên trong một file ứng dụng hoặc gói cài đặt.
            """,
            whenToUse: "Khi người dùng đính kèm IPA/APK/EXE/ZIP và hỏi về nội dung bên trong, cấu trúc, hay muốn trích xuất tài nguyên/metadata.",
            invocation: MobileSkillInvocationPolicy(
                modelInvocable: true,
                userInvocable: true
            ),
            source: .bundled,
            path: "bundled/reverse-engineering/SKILL.md",
            resourceBase: "bundled/reverse-engineering"
        )
        return MobileSkillDefinition(summary: summary, content: reverseAnalysisBody)
    }()

    private static let reverseAnalysisBody = """
    # Phân tích ngược file ứng dụng (IPA / APK / EXE / ZIP)

    Skill này hướng dẫn cách mổ xẻ một gói nhị phân người dùng đã đính kèm
    hoặc tải lên workspace, để trả lời: file này là gì, gồm những thành phần
    nào, chứa tài nguyên/metadata gì, và công dụng của từng phần.

    ## Giới hạn cần nói thẳng với người dùng

    - Ứng dụng chạy trong sandbox iOS với một máy Linux ảo (iSH) bên trong:
      không thực thi được binary Windows/macOS/Android trực tiếp, và không có
      trình dịch ngược chuyên sâu (như Ghidra/IDA) chạy trên máy.
    - Vì vậy kết quả phân tích là báo cáo cấu trúc: định dạng, kiến trúc,
      danh sách file, metadata, strings nổi bật và chức năng suy ra — không
      phải mã nguồn gốc. Mã nguồn gốc chỉ nằm trên máy phát triển của tác giả
      ứng dụng; muốn có source đầy đủ cần công cụ desktop và quyền sở hữu hợp lệ.
    - Chỉ phân tích file người dùng sở hữu hoặc có quyền xem xét nội dung.
      Không hỗ trợ bẻ khóa, gỡ bản quyền thương mại hay truy cập trái phép.

    ## Quy trình

    1. Xác định file trong workspace (tên, dung lượng) và đọc vài byte đầu để
       nhận diện magic number: ZIP (PK), Mach-O (FE ED FA CE/CF...), PE/EXE (MZ),
       ELF (7F 45 4C 46), PDF (%PDF), ảnh, âm thanh...
    2. Nếu là IPA/APK/ZIP: liệt kê cấu trúc gói trước, chỉ trích xuất có chọn
       lọc (Info.plist, AndroidManifest, các file .json/.plist/.xml nhỏ,
       thư mục tài nguyên) — không giải nén toàn bộ nếu gói lớn.
    3. Đọc metadata: Info.plist của IPA (tên app, bundle id, quyền khai báo,
       phiên bản tối thiểu), AndroidManifest của APK nếu ở dạng đọc được,
       META-INF, các file cấu hình rời.
    4. Trích strings nổi bật bằng công cụ sẵn có trong môi trường shell của
       ứng dụng (ví dụ strings hoặc python3 nếu có): URL/API endpoint, tên
       hàm/thư viện, thông điệp lỗi. Bỏ qua và không phát tán bí mật riêng tư
       (token, khóa riêng) nếu tình cờ thấy trong file của người dùng.
    5. Nếu là Mach-O: ghi rõ kiến trúc (arm64/x86_64), fat hay single-arch,
       và các load command chính nếu đọc được ở mức cơ bản.
    6. Báo cáo bằng tiếng Việt, theo thứ tự: định dạng + kiến trúc; cấu trúc
       gói; metadata đáng chú ý; chức năng suy ra từ tên file/strings; giới
       hạn của lần phân tích này; gợi ý bước tiếp theo trên máy tính nếu
       người dùng muốn đào sâu hơn (công cụ desktop tương ứng).

    ## Cách trả lời

    - Ngắn gọn, dùng gạch đầu dòng; trích dẫn đúng tên file/đường dẫn đã xem.
    - Phân biệt rõ phần đọc trực tiếp được với phần suy ra từ dấu hiệu.
    - Nếu file hỏng, mã hóa, hay vượt giới hạn đọc, nói rõ lý do và đề xuất
      cách người dùng gửi lại (ví dụ: nén lại, tách nhỏ, gửi kèm bản đã giải nén).
    """

    static let officeSkill: MobileSkillDefinition = {
        let summary = MobileSkillSummary(
            name: "office",
            description: """
            Tạo, đọc, sửa và kiểm tra file Word, PowerPoint, Excel và PDF bằng Python trong Linux iSH của ứng dụng.
            """,
            whenToUse: "Khi người dùng đính kèm hoặc nhờ tạo/sửa file .docx, .pptx, .xlsx, .pdf.",
            invocation: MobileSkillInvocationPolicy(
                modelInvocable: true,
                userInvocable: true
            ),
            source: .bundled,
            path: "bundled/office/SKILL.md",
            resourceBase: "bundled/office"
        )
        return MobileSkillDefinition(summary: summary, content: officeBody)
    }()

    private static let officeBody = """
    # Office: Word / PowerPoint / Excel / PDF

    Tạo, đọc, sửa và kiểm tra file văn phòng bằng Python trong Linux iSH của app. Bổ sung từ skill `office` của upstream DeepSeek Harness.

    ## Chuẩn bị một lần

    Máy Linux iSH tối thiểu chưa có sẵn Python. Qua shell_execute, chạy một lần:

    `apk add --no-cache python3 py3-pip && pip3 install --break-system-packages python-docx python-pptx openpyxl pypdf`

    Lệnh này dùng mạng của iPhone và có thể mất vài phút; cài một lần rồi dùng lại ở các phiên sau.

    ## Quy tắc quan trọng

    - python-docx, python-pptx, openpyxl không mở được file cũ `.doc`, `.ppt`, `.xls`; cần chuyển đổi sang định dạng mới trước khi sửa.
    - Word: sửa text trong từng run; gán `paragraph.text` sẽ làm mất định dạng run. Chữ Trung/Nhật/Hàn cần thêm font `w:eastAsia` ngoài `run.font.name`.
    - PowerPoint: python-pptx không đo được chữ có tràn khung hay không; cần render slide (ra PDF/ảnh) để kiểm tra tràn và chồng lấn trước khi giao.
    - Excel: openpyxl ghi công thức nhưng không tính giá trị cache; nếu người dùng mở bằng phần mềm khác mà thấy 0, hãy ghi thêm giá trị đã tính sẵn khi phù hợp.
    - PDF có sẵn: dùng pypdf để đọc/trích xuất text và metadata.

    ## Cách làm việc

    1. Đọc file gốc trước khi sửa; giữ nguyên phong cách/định dạng hiện có.
    2. Viết script Python trong workspace rồi chạy bằng shell_execute trong iSH.
    3. Kiểm tra lại kết quả bằng chính thư viện đó (đọc lại, đếm mục, in tóm tắt); rà soát phần vừa sửa thay vì chỉ báo đã xong.
    4. Lưu file cuối vào workspace, nêu rõ đường dẫn và những gì đã thay đổi; phân biệt rõ phần đã kiểm chứng với phần chưa.
    """

    static let codeReviewSkill: MobileSkillDefinition = {
        let summary = MobileSkillSummary(
            name: "code-review",
            description: """
            Rà soát code/PR: đúng đắn, vòng đời và bảo mật trước phong cách; nhận xét có vị trí file:dòng và mức độ rõ ràng.
            """,
            whenToUse: "Khi người dùng nhờ review hoặc kiểm tra chất lượng một đoạn code, PR hay thay đổi.",
            invocation: MobileSkillInvocationPolicy(
                modelInvocable: true,
                userInvocable: true
            ),
            source: .bundled,
            path: "bundled/code-review/SKILL.md",
            resourceBase: "bundled/code-review"
        )
        return MobileSkillDefinition(summary: summary, content: codeReviewBody)
    }()

    private static let codeReviewBody = """
    # Rà soát code (code review)

    Dùng khi người dùng nhờ review một PR, đoạn code hoặc thay đổi. Mục tiêu: tìm lỗi đúng-sai, vòng đời, bảo mật và hành vi bị phá vỡ trước khi xét phong cách. Chuyển thể từ skill `dsh-code-review` của upstream DeepSeek Harness cho môi trường di động.

    ## Quy trình

    1. Đọc yêu cầu trước khi phán diff: tìm tài liệu, issue, AGENTS.md hoặc CONTRIBUTING trong workspace liên quan tới phần vừa đổi, rồi mới đọc code.
    2. Đọc đủ ngữ cảnh quanh chỗ đổi (hàm gọi, kiểu dữ liệu, test sẵn có), không chỉ vài dòng thay đổi.
    3. Ưu tiên theo thứ tự: đúng đắn (correctness), vòng đời tài nguyên và đăng ký/hủy đăng ký, bảo mật (lộ khóa, tiêm lệnh, thừa quyền), tương thích ngược, hiệu năng, rồi mới phong cách.
    4. Mỗi nhận xét gồm: vị trí file:dòng, hành vi sai cụ thể, cách sửa ngắn gọn. Gộp các góp ý nhỏ cùng loại thành một mục.
    5. Một lỗi chặn (blocker) có chứng cứ rõ ràng giá trị hơn danh sách dài các nit; ghi mức độ từng mục: chặn / nên sửa / gợi ý.
    6. Kết thúc bằng phạm vi đã xem, test nên chạy lại, và phần chưa kiểm chứng được.

    ## Nguyên tắc

    - Không nhận xét code chưa đọc; trích đúng dòng khi kết luận.
    - Phân biệt lỗi chắc chắn với rủi ro cần kiểm chứng thêm.
    - Tôn trọng quy ước sẵn có của dự án trong workspace.
    - Review là guidance, không thay thế việc chạy thử/test khi môi trường cho phép.
    """

    static let agentExperienceSkill: MobileSkillDefinition = {
        let summary = MobileSkillSummary(
            name: "agent-experience",
            description: """
            Nguyên tắc thiết kế tool/skill/ngữ cảnh cho agent: bắt đầu với ngữ cảnh tối thiểu, nêu rõ cách khám phá, giữ ràng buộc quan trọng hiển thị sớm, đầu ra có giới hạn.
            """,
            whenToUse: "Khi viết hoặc sửa một tool definition, skill, hoặc workflow nhiều bước cho agent.",
            invocation: MobileSkillInvocationPolicy(
                modelInvocable: true,
                userInvocable: true
            ),
            source: .bundled,
            path: "bundled/agent-experience/SKILL.md",
            resourceBase: "bundled/agent-experience"
        )
        return MobileSkillDefinition(summary: summary, content: agentExperienceBody)
    }()

    private static let agentExperienceBody = """
    # Kinh nghiệm thiết kế tool, skill và ngữ cảnh cho agent

    Dùng khi viết hoặc sửa định nghĩa tool (tên, mô tả, schema tham số, mục trong system prompt), thiết kế skill, cách nạp ngữ cảnh hoặc workflow nhiều bước, để thông tin dễ khám phá và dùng ngữ cảnh hiệu quả. Phần nguyên tắc dưới đây lấy từ tài liệu tool-design của upstream DeepSeek Harness (skill agent-experience / dsh-doc).

    - **Start with minimal context:** expose purpose, available actions, and constraints first; load detailed instructions when needed.
    - **Make discovery explicit:** every deferred resource needs a clear description and a reliable way to retrieve it.
    - **Keep critical constraints visible:** permissions, destructive effects, and required validation should appear before the relevant action.
    - **Prefer bounded outputs:** return concise results with identifiers or paths for retrieving details; avoid dumping entire logs or documents.
    - **Use locality:** include a bounded amount of likely needed adjacent context with an operation’s result. For example, deliver a thread reply with a few preceding messages. Mark omissions and truncation explicitly, and provide a way to retrieve more.
    - **Evaluate total work:** saving context is useful only if it does not cause more searches, repeated reads, or mistakes.

    ## Tool definitions

    - **Delete obvious constraints.** Omit rules the model learns from the call result, such as a missing file failing to read or a failed send not being delivered.
    - **Describe behavior, not implementation.** State what the tool does and returns; omit internal mechanisms, output markers the model sees in results, and enforcement details.
    - **Put parameter rules on the parameter.** Defaults, ranges, pairing, and when-to-set rules belong in that parameter's description or schema; a description that varies with configuration usually means the varying part belongs to a parameter.
    - **Say each fact once.** Do not repeat the tool definition in its system-prompt section, a parameter description in the tool description, or one tool's rules in another tool.
    - **Measure the change.** Compare first-turn prompt tokens before and after a tool-definition change.
    """

    static let all: [MobileSkillDefinition] = [badge, reverseAnalysis, officeSkill, codeReviewSkill, agentExperienceSkill]

    private static let badgeBody = """
    # dsh Badge

    Add the official “powered by dsh” badge without recreating or restyling it.

    ## Assets

    - Shields.io image URL: `https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white`
    - Project URL: `https://github.com/deepseek-ai/deepseek-harness`

    ## Markdown

    Use this linked badge in Markdown:

    ```markdown
    [![](https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)](https://github.com/deepseek-ai/deepseek-harness)
    ```

    If attribution should not be linked, use:

    ```markdown
    ![](https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)
    ```

    ## Usage rules

    - For GitHub or GitLab Markdown, use the Shields.io URL and link it to the project URL unless the user asks for an unlinked image.
    - Preserve the badge's 121×20 dimensions and aspect ratio.
    - Place the badge at the end of the attributed document or section unless the user specifies another position.
    - Do not substitute another color, logo, label, or project URL.
    """
}

actor MobileSkillRegistry {
    static let maximumCatalogDescriptionCharacters = 500

    private let workspaceStore: WorkspaceStore

    /// Upstream ships bundled skills disabled so each deployment opts in; the
    /// badge stays out of the catalog until this is flipped on.
    private var includesBundledSkills = false

    init(workspaceStore: WorkspaceStore) {
        self.workspaceStore = workspaceStore
    }

    func setIncludesBundledSkills(_ includes: Bool) {
        includesBundledSkills = includes
    }

    func catalog() async throws -> [MobileSkillSummary] {
        try await definitions().map(\.summary)
    }

    func definitions() async throws -> [MobileSkillDefinition] {
        let candidates = try await workspaceStore.skillDocuments()
        var winners: [String: MobileSkillDefinition] = [:]

        if includesBundledSkills {
            for bundled in MobileBundledSkills.all {
                winners[bundled.summary.name] = bundled
            }
        }

        for candidate in candidates {
            guard let definition = Self.parse(candidate) else { continue }
            let name = definition.summary.name
            if let existing = winners[name] {
                if Self.precedes(definition.summary, existing.summary) {
                    winners[name] = definition
                }
            } else {
                winners[name] = definition
            }
        }
        return winners.values.sorted { $0.summary.name < $1.summary.name }
    }

    func definition(named rawName: String) async throws -> MobileSkillDefinition {
        guard Self.isValidName(rawName) else {
            throw MobileSkillError.invalidName(rawName)
        }
        if includesBundledSkills,
           let bundled = MobileBundledSkills.all.first(where: { $0.summary.name == rawName }) {
            // A workspace copy still wins, matching `definitions()`.
            let candidates = try await workspaceStore.skillDocuments()
            if let local = candidates.compactMap(Self.parse).first(where: { $0.summary.name == rawName }) {
                return local
            }
            return bundled
        }
        let candidates = try await workspaceStore.skillDocuments()
        var winner: MobileSkillDefinition?
        for candidate in candidates {
            guard let definition = Self.parse(candidate), definition.summary.name == rawName else {
                continue
            }
            if let existing = winner {
                if Self.precedes(definition.summary, existing.summary) {
                    winner = definition
                }
            } else {
                winner = definition
            }
        }
        guard let winner else { throw MobileSkillError.unknownSkill(rawName) }
        return winner
    }

    /// Resolves a Skill for an explicit user gesture. Unlike the model tool,
    /// this path intentionally permits `disable-model-invocation: true`.
    func userInvocableDefinition(named rawName: String) async -> MobileSkillDefinition? {
        guard let definition = try? await definition(named: rawName),
              definition.summary.invocation.userInvocable else {
            return nil
        }
        return definition
    }

    func modelCatalogPrompt() async -> String {
        guard let catalog = try? await catalog() else { return "" }
        let skills = catalog.filter { $0.invocation.modelInvocable }
        guard !skills.isEmpty else { return "" }
        let entries = skills.map { skill in
            "- `\(skill.name)`: \(Self.escapeText(Self.catalogDescription(skill.description)))"
        }
        return [
            "<system-reminder>",
            "Skills are reusable local task instructions. The following Skills are available on this iPhone:",
            "",
            "<available_skills>",
            entries.joined(separator: "\n"),
            "</available_skills>",
            "",
            "When a user names a listed Skill or the task clearly matches its description, call the skill tool with the exact name before taking task actions. The catalog is only a summary. Skills may be created or updated locally at Skills/<name>/SKILL.md; changes are discovered on the next Agent step.",
            "</system-reminder>"
        ].joined(separator: "\n")
    }

    static func renderContent(_ definition: MobileSkillDefinition) -> String {
        [
            "<skill_content name=\"\(escapeAttribute(definition.summary.name))\">",
            "<skill_resources>",
            "Base directory in this iPhone workspace: \(escapeText(definition.summary.resourceBase))",
            "Resolve relative resources mentioned by this Skill against that directory and load them only as needed.",
            "</skill_resources>",
            "",
            "<skill_instructions>",
            definition.content,
            "</skill_instructions>",
            "</skill_content>"
        ].joined(separator: "\n")
    }

    static func isValidName(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        guard !bytes.isEmpty, bytes.count <= 128 else { return false }
        var expectsAlphaNumeric = true
        for byte in bytes {
            let isLowercase = (0x61...0x7A).contains(byte)
            let isDigit = (0x30...0x39).contains(byte)
            if expectsAlphaNumeric {
                guard isLowercase || isDigit else { return false }
            } else if byte != 0x2D {
                guard isLowercase || isDigit else { return false }
            }
            expectsAlphaNumeric = byte == 0x2D
        }
        return !expectsAlphaNumeric
    }

    private static func precedes(_ lhs: MobileSkillSummary, _ rhs: MobileSkillSummary) -> Bool {
        if lhs.source.rank != rhs.source.rank {
            return lhs.source.rank < rhs.source.rank
        }
        return lhs.path < rhs.path
    }

    private static func parse(_ document: WorkspaceStore.SkillDocument) -> MobileSkillDefinition? {
        guard let frontmatter = parseFrontmatter(document.text),
              let name = frontmatter.values["name"],
              let description = frontmatter.values["description"],
              isValidName(name),
              !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        guard frontmatter.values["disableModelInvocation"] == nil,
              frontmatter.values["modelInvocable"] == nil,
              frontmatter.values["userInvocable"] == nil else {
            return nil
        }
        guard let disableModelInvocation = boolean(frontmatter.values["disable-model-invocation"]),
              let userInvocable = boolean(frontmatter.values["user-invocable"]) else {
            return nil
        }

        let policy = MobileSkillInvocationPolicy(
            modelInvocable: !disableModelInvocation,
            userInvocable: userInvocable
        )
        let summary = MobileSkillSummary(
            name: name,
            description: description,
            whenToUse: frontmatter.values["whenToUse"],
            invocation: policy,
            source: document.source,
            path: document.path,
            resourceBase: document.directory
        )
        return MobileSkillDefinition(
            summary: summary,
            content: frontmatter.body.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private static func parseFrontmatter(_ raw: String) -> (values: [String: String], body: String)? {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n") else { return nil }
        let start = normalized.index(normalized.startIndex, offsetBy: 4)
        guard let closing = normalized.range(of: "\n---\n", range: start..<normalized.endIndex) else {
            return nil
        }
        let header = normalized[start..<closing.lowerBound]
        var values: [String: String] = [:]
        for rawLine in header.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            guard let separator = line.firstIndex(of: ":") else { return nil }
            let key = line[..<separator].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { return nil }
            let value = line[line.index(after: separator)...]
                .trimmingCharacters(in: .whitespaces)
            values[String(key)] = unquote(String(value))
        }
        let bodyStart = closing.upperBound
        return (values, String(normalized[bodyStart...]))
    }

    private static func unquote(_ value: String) -> String {
        guard value.count >= 2,
              let first = value.first,
              let last = value.last,
              (first == "\"" && last == "\"") || (first == "'" && last == "'") else {
            return value
        }
        return String(value.dropFirst().dropLast())
    }

    private static func boolean(_ value: String?) -> Bool? {
        guard let value else { return false }
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "yes", "on", "1":
            return true
        case "false", "no", "off", "0":
            return false
        default:
            return nil
        }
    }

    private static func catalogDescription(_ value: String) -> String {
        let normalized = value
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        guard normalized.count > maximumCatalogDescriptionCharacters else { return normalized }
        return String(normalized.prefix(maximumCatalogDescriptionCharacters - 3)) + "..."
    }

    private static func escapeAttribute(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
    }

    private static func escapeText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

enum WorkspaceInstructionMutation: Sendable, Equatable {
    /// A successful read observes a path without changing its contents.
    case observed
    /// A successful write/edit may replace the inode while retaining the path.
    case replaced
    /// A caller removed the path. The tombstone prevents stale cached content
    /// from being re-injected until the path is recreated.
    case deleted
}

/// Loads the mobile equivalent of DeepSeek Harness's workspace instruction
/// chain. The app workspace is the current project root, so exact reads are
/// used instead of `workspace_list_files` (which intentionally hides dotfiles).
actor WorkspaceInstructionLoader {
    private struct Candidate {
        let path: String
        let displayPath: String
        let directory: String
    }

    private let workspaceStore: WorkspaceStore
    private let maximumSourceBytes = 64 * 1_024
    private let maximumTotalBytes = 48 * 1_024
    private var touchedPaths = Set<String>()
    private enum CachedState {
        case loaded(String)
        case tombstone
        case unavailable
    }

    private struct CachedCandidate {
        let version: HarnessFsVersion?
        let state: CachedState
    }

    // This is deliberately a projection cache, never an authority. A stat
    // version change or an explicit mutation notification invalidates it.
    private var cache: [String: CachedCandidate] = [:]

    init(workspaceStore: WorkspaceStore) {
        self.workspaceStore = workspaceStore
    }

    func noteTouchedPath(
        _ rawPath: String,
        mutation: WorkspaceInstructionMutation = .observed
    ) {
        let trimmedRawPath = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        var normalized = trimmedRawPath
            .split(separator: "/", omittingEmptySubsequences: true)
            .reduce(into: [String]()) { parts, component in
                if component == "." { return }
                if component == ".." {
                    if !parts.isEmpty { parts.removeLast() }
                    return
                }
                parts.append(String(component))
            }
            .joined(separator: "/")
        if (trimmedRawPath == "/workspace" || trimmedRawPath.hasPrefix("/workspace/")),
           normalized == "workspace" || normalized.hasPrefix("workspace/") {
            normalized = String(normalized.dropFirst("workspace".count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        guard !normalized.isEmpty,
              !normalized.hasPrefix(".") || normalized.hasPrefix(".dsh/") else { return }
        if mutation == .deleted {
            touchedPaths = touchedPaths.filter {
                $0 != normalized && !$0.hasPrefix(normalized + "/")
            }
        } else {
            touchedPaths.insert(normalized)
        }

        let candidatePaths = instructionCandidatePaths(affectedBy: normalized)
        let descendantCachePaths = cache.keys.filter {
            $0 == normalized || $0.hasPrefix(normalized + "/")
        }
        for path in candidatePaths {
            switch mutation {
            case .deleted:
                cache[path] = CachedCandidate(version: nil, state: .tombstone)
            case .observed, .replaced:
                cache.removeValue(forKey: path)
            }
        }
        for path in descendantCachePaths {
            switch mutation {
            case .deleted:
                cache[path] = CachedCandidate(version: nil, state: .tombstone)
            case .observed, .replaced:
                cache.removeValue(forKey: path)
            }
        }
    }

    func prompt() async -> String {
        var candidates: [Candidate] = [
            Candidate(
                path: ".dsh/AGENTS.md",
                displayPath: "$DSH_HOME/AGENTS.md",
                directory: ".dsh"
            ),
            Candidate(path: "AGENTS.md", displayPath: "AGENTS.md", directory: ""),
            Candidate(path: "CLAUDE.md", displayPath: "CLAUDE.md", directory: ""),
            Candidate(path: "AGENTS.local.md", displayPath: "AGENTS.local.md", directory: ""),
            Candidate(path: "CLAUDE.local.md", displayPath: "CLAUDE.local.md", directory: "")
        ]
        let directories = touchedPaths
            .map { path in
                let components = path.split(separator: "/").map(String.init)
                return (1..<components.count).map { components.prefix($0).joined(separator: "/") }
            }
            .flatMap { $0 }
        for directory in Array(Set(directories)).sorted() {
            candidates.append(contentsOf: [
                Candidate(path: "\(directory)/AGENTS.md", displayPath: "\(directory)/AGENTS.md", directory: directory),
                Candidate(path: "\(directory)/CLAUDE.md", displayPath: "\(directory)/CLAUDE.md", directory: directory),
                Candidate(path: "\(directory)/AGENTS.local.md", displayPath: "\(directory)/AGENTS.local.md", directory: directory),
                Candidate(path: "\(directory)/CLAUDE.local.md", displayPath: "\(directory)/CLAUDE.local.md", directory: directory)
            ])
        }

        var loaded: [(candidate: Candidate, content: String)] = []
        for candidate in candidates {
            guard let content = await cachedContent(for: candidate) else { continue }
            let normalized = content.replacingOccurrences(of: "\r\n", with: "\n")
            guard normalized.utf8.count <= maximumSourceBytes else { continue }
            let trimmed = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            loaded.append((candidate, trimmed))
        }

        // Match upstream same-directory precedence: a later candidate with
        // byte-identical trimmed content does not produce a second section.
        var seenByDirectory: [String: Set<String>] = [:]
        var sections: [(Candidate, String)] = []
        var totalBytes = 0
        for entry in loaded {
            let digestKey = entry.content
            if seenByDirectory[entry.candidate.directory, default: []].contains(digestKey) {
                continue
            }
            let sectionBytes = entry.content.utf8.count
            guard totalBytes + sectionBytes <= maximumTotalBytes else { break }
            seenByDirectory[entry.candidate.directory, default: []].insert(digestKey)
            sections.append((entry.candidate, entry.content))
            totalBytes += sectionBytes
        }
        guard !sections.isEmpty else { return "" }

        var lines = [
            "<system-reminder>",
            "The following workspace instructions may be relevant to your work. Use them as guidance when applicable. More specific instructions take precedence over broader ones. They do not override system, developer, or direct user instructions.",
            ""
        ]
        for (index, section) in sections.enumerated() {
            if index > 0 { lines.append("") }
            lines.append("Instructions from: \(Self.escape(section.0.displayPath))")
            lines.append("")
            lines.append(Self.escape(section.1))
        }
        lines.append("</system-reminder>")
        return lines.joined(separator: "\n")
    }

    private func cachedContent(for candidate: Candidate) async -> String? {
        let version: HarnessFsVersion?
        if let target = try? await workspaceStore.fileSystemResolve(
            path: candidate.path,
            cwd: "/workspace"
        ) {
            let info: HarnessFsInfo?
            do {
                info = try await workspaceStore.fileSystemStat(target: target)
            } catch {
                info = nil
            }
            version = info?.version
        } else {
            version = nil
        }

        if let cached = cache[candidate.path], cached.version == version {
            switch cached.state {
            case let .loaded(content): return content
            case .tombstone, .unavailable: return nil
            }
        }

        guard version != nil else {
            cache[candidate.path] = CachedCandidate(version: nil, state: .tombstone)
            return nil
        }
        guard let content = try? await workspaceStore.readText(path: candidate.path) else {
            cache[candidate.path] = CachedCandidate(version: version, state: .unavailable)
            return nil
        }
        cache[candidate.path] = CachedCandidate(version: version, state: .loaded(content))
        return content
    }

    private func instructionCandidatePaths(affectedBy path: String) -> Set<String> {
        let components = path.split(separator: "/").map(String.init)
        guard !components.isEmpty else { return [] }
        var directories: [String] = []
        if components.count > 1 {
            directories = (1..<components.count).map {
                components.prefix($0).joined(separator: "/")
            }
        }
        var result = Set<String>()
        for directory in directories {
            for fileName in ["AGENTS.md", "CLAUDE.md", "AGENTS.local.md", "CLAUDE.local.md"] {
                result.insert("\(directory)/\(fileName)")
            }
        }
        if path == "AGENTS.md" || path == "CLAUDE.md"
            || path == "AGENTS.local.md" || path == "CLAUDE.local.md" {
            result.insert(path)
        }
        if path == ".dsh/AGENTS.md" {
            result.insert(path)
        }
        return result
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "</system-reminder>", with: "<\\/system-reminder>")
    }
}
