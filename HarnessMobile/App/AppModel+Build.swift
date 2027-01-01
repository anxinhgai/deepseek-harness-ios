import Foundation

/// AppModel glue for the "Xây dựng" tab: runs the on-device Theos/dev tools
/// directly (same code path the AI uses) and lists buildable projects in the
/// workspace.
extension AppModel {
    /// Workspace directories (one level deep) that look like Theos projects.
    func buildListProjects() async -> [String] {
        guard let root = try? await workspaceStore.rootURL() else { return [] }
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        var projects: [String] = []
        for url in entries {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            guard values?.isDirectory == true else { continue }
            let makefile = url.appendingPathComponent("Makefile")
            if FileManager.default.fileExists(atPath: makefile.path) {
                projects.append(url.lastPathComponent)
            }
        }
        return projects.sorted()
    }

    func buildInstallTheos() async throws -> String {
        try await TheosInstallTool(store: workspaceStore).execute(arguments: [:])
    }

    func buildScaffold(name: String, packageID: String) async throws -> String {
        try await TheosScaffoldTool(store: workspaceStore).execute(arguments: [
            "project": .string(name),
            "package_id": .string(packageID)
        ])
    }

    func buildMake(project: String) async throws -> String {
        try await TheosBuildTool(store: workspaceStore).execute(arguments: [
            "project": .string(project)
        ])
    }

    func buildPackage(project: String, artifact: String) async throws -> String {
        try await TheosPackageTool(store: workspaceStore).execute(arguments: [
            "project": .string(project),
            "artifact": .string(artifact)
        ])
    }
}
