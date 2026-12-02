import Foundation

/// A repository's branch and state, as shown under a project folder in a popover.
struct RepoStatus: Equatable, Sendable {
    var branch: String
    var dirty: Bool
    var ahead: Int
    var behind: Int

    /// "main", "main ↑2", "feature ↓1"…; the dirty marker is drawn separately.
    var summary: String {
        var text = branch
        if ahead > 0 { text += " ↑\(ahead)" }
        if behind > 0 { text += " ↓\(behind)" }
        return text
    }
}

/// Reads repository state with one `git status --porcelain=v2 --branch` per repository, off the main thread.
enum GitStatus {
    /// macOS's `/usr/bin/git` is a stub that pops up an install dialog unless developer tools exist,
    /// so git is only run when Xcode or the Command Line Tools are installed.
    static let isAvailable: Bool = {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        process.arguments = ["-p"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }()

    /// A working tree root: has a `.git` directory, or a `.git` file for worktrees and submodules.
    static func isRepository(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path)
    }

    /// Statuses for the repositories among `urls`, keyed by path. Runs a few at a time.
    static func statuses(for urls: [URL], limit: Int = 60) async -> [String: RepoStatus] {
        guard isAvailable else { return [:] }
        let repos = Array(urls.filter(isRepository).prefix(limit))
        return await withTaskGroup(of: (String, RepoStatus?).self) { group in
            var results: [String: RepoStatus] = [:]
            var next = 0
            func addNext() {
                guard next < repos.count else { return }
                let url = repos[next]
                next += 1
                group.addTask { (url.path, status(of: url)) }
            }
            for _ in 0..<min(6, repos.count) { addNext() }
            for await (path, status) in group {
                if let status { results[path] = status }
                addNext()
            }
            return results
        }
    }

    /// Blocking; call off the main thread. Gives up after two seconds on a slow or huge repository.
    static func status(of url: URL) -> RepoStatus? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", url.path, "status", "--porcelain=v2", "--branch", "--untracked-files=normal"]
        // Never wait on a credential or editor prompt.
        process.environment = ["GIT_TERMINAL_PROMPT": "0", "GIT_OPTIONAL_LOCKS": "0", "PATH": "/usr/bin:/bin"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2, execute: timeout)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        guard process.terminationStatus == 0 else { return nil }
        return parse(String(decoding: data, as: UTF8.self))
    }

    /// Parses `git status --porcelain=v2 --branch`.
    static func parse(_ output: String) -> RepoStatus? {
        var branch: String?
        var oid: String?
        var ahead = 0, behind = 0, dirty = false
        for line in output.split(separator: "\n") {
            if line.hasPrefix("# branch.head ") {
                branch = String(line.dropFirst("# branch.head ".count))
            } else if line.hasPrefix("# branch.oid ") {
                oid = String(line.dropFirst("# branch.oid ".count))
            } else if line.hasPrefix("# branch.ab ") {
                for part in line.dropFirst("# branch.ab ".count).split(separator: " ") {
                    if part.hasPrefix("+") { ahead = Int(part.dropFirst()) ?? 0 }
                    if part.hasPrefix("-") { behind = Int(part.dropFirst()) ?? 0 }
                }
            } else if !line.hasPrefix("#") {
                dirty = true
            }
        }
        guard var name = branch else { return nil }
        // Detached HEAD: show the short commit instead of "(detached)".
        if name == "(detached)", let oid, oid != "(initial)" { name = String(oid.prefix(7)) }
        return RepoStatus(branch: name, dirty: dirty, ahead: ahead, behind: behind)
    }
}
