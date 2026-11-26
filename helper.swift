// Queries that need AppKit. Run through helper.sh, which compiles this file.
//   collect <path>...  File Action step: turn the selection into workflow variables
//   list               Script Filter: list apps that can become the default
import AppKit

let fileManager = FileManager.default
let environment = ProcessInfo.processInfo.environment

struct App {
    let id: String
    let name: String
    let path: String

    init?(url: URL) {
        guard let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        var name = fileManager.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        self.id = id
        self.name = name
        self.path = url.path
    }
}

func emit(_ object: Any) {
    let data = try! JSONSerialization.data(withJSONObject: object)
    FileHandle.standardOutput.write(data)
}

// MARK: - collect

func isPlainFolder(_ path: String) -> Bool {
    var isDirectory: ObjCBool = false
    fileManager.fileExists(atPath: path, isDirectory: &isDirectory)
    // Packages such as .rtfd are folders on disk but behave like documents.
    return isDirectory.boolValue && !NSWorkspace.shared.isFilePackage(atPath: path)
}

func collect(_ paths: [String]) {
    var extensions: [String] = []
    var samples: [String] = []

    for path in paths {
        // pathExtension is empty for dotfiles such as .zshrc.
        let ext = (path as NSString).pathExtension.lowercased()
        if ext.isEmpty || ext == "app" || ext.contains(where: \.isWhitespace) || isPlainFolder(path) {
            continue
        }
        if extensions.contains(ext) { continue }
        extensions.append(ext)
        samples.append(path)
    }

    emit(["alfredworkflow": [
        "arg": "",
        "variables": [
            "extensions": extensions.joined(separator: " "),
            "samples": samples.joined(separator: "\n"),
        ],
    ]])
}

// MARK: - list

/// Apps macOS considers able to open this file, in the order it returns them.
func apps(forFile path: String) -> [App] {
    NSWorkspace.shared.urlsForApplications(toOpen: URL(fileURLWithPath: path)).compactMap(App.init)
}

func installedApps() -> [App] {
    var found: [App] = []

    func scan(_ directory: URL, depth: Int) {
        let contents = (try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        for url in contents {
            if url.pathExtension == "app" {
                if let app = App(url: url) { found.append(app) }
            } else if depth > 0 {
                scan(url, depth: depth - 1)
            }
        }
    }

    let roots = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"]
    for root in roots { scan(URL(fileURLWithPath: root), depth: 1) }
    return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}

/// The current default for an extension, as duti reports it.
func currentDefault(duti: String, ext: String) -> (name: String, id: String)? {
    let task = Process()
    let pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: duti)
    task.arguments = ["-x", ext]
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    guard (try? task.run()) != nil else { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { return nil }

    // Output is three lines: name, path, bundle ID.
    let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    guard var name = lines.first, let id = lines.last else { return nil }
    if name.hasSuffix(".app") { name.removeLast(4) }
    return (name, id)
}

func findDuti() -> String? {
    [environment["duti_path"], "/opt/homebrew/bin/duti", "/usr/local/bin/duti"]
        .compactMap { $0 }
        .first { !$0.isEmpty && fileManager.isExecutableFile(atPath: $0) }
}

func message(_ title: String, _ subtitle: String) {
    emit(["items": [["title": title, "subtitle": subtitle, "valid": false]]])
}

/// Extra words so that "code" or "studio" also find "VSCodium" or "VisualStudio".
func matchText(_ app: App) -> String {
    let words = app.name.replacingOccurrences(
        of: "([a-z])([A-Z])|[-_.]", with: "$1 $2", options: .regularExpression)
    return "\(app.name) \(words) \(app.id)"
}

func list() {
    let extensions = (environment["extensions"] ?? "").split(separator: " ").map(String.init)
    if extensions.isEmpty {
        return message("No file extension to change",
                       "Folders, apps and files without an extension are skipped")
    }
    guard let duti = findDuti() else {
        return message("duti not found", "Install it with: brew install duti")
    }

    let label = extensions.map { ".\($0)" }.joined(separator: ", ")
    let defaults = extensions.map { currentDefault(duti: duti, ext: $0) }
    // Only mark an app as current when it is the default for every extension.
    let ids = Set(defaults.map { $0?.id })
    let currentID: String? = ids.count == 1 ? ids.first! : nil
    let currentText = zip(extensions, defaults)
        .map { ".\($0): \($1?.name ?? "none")" }
        .joined(separator: ", ")

    let perFile = (environment["samples"] ?? "")
        .split(separator: "\n")
        .map { apps(forFile: String($0)) }
    let suggested = (perFile.first ?? []).filter { app in
        perFile.allSatisfy { candidates in candidates.contains { $0.id == app.id } }
    }

    var seen = Set<String>()
    var items: [[String: Any]] = []

    func add(_ app: App, isSuggested: Bool) {
        guard seen.insert(app.id).inserted else { return }
        let isCurrent = app.id == currentID
        var subtitle = "Set as default for \(label)  ·  now \(currentText)"
        if !isSuggested { subtitle += "  ·  not suggested by macOS" }
        items.append([
            "title": isCurrent ? "\(app.name) ✓" : app.name,
            "subtitle": isCurrent ? "Current default for \(label)" : subtitle,
            "arg": app.id,
            "match": matchText(app),
            "icon": ["type": "fileicon", "path": app.path],
            "variables": ["app_name": app.name],
        ])
    }

    let installed = installedApps()
    if let current = (suggested + installed).first(where: { $0.id == currentID }) {
        add(current, isSuggested: true)
    }
    for app in suggested { add(app, isSuggested: true) }
    for app in installed { add(app, isSuggested: false) }

    emit(["items": items])
}

// MARK: - entry point

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "collect": collect(Array(arguments.dropFirst()))
case "list": list()
default:
    FileHandle.standardError.write(Data("usage: helper collect <path>... | list\n".utf8))
    exit(64)
}
