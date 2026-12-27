import Foundation

public enum Paths {
  nonisolated(unsafe) public static var ROOT: String = findRoot()

  static let program: String = {
    var size = UInt32(PATH_MAX)
    var path = [CChar](repeating: 0, count: Int(size))
    return _NSGetExecutablePath(&path, &size) == 0 ? String(cString: path) : Bundle.main.executablePath ?? CommandLine.arguments.first ?? "headroom"
  }()

  static func findRoot(_ env: [String: String] = Env.current, exe path: String = program) -> String {
    if let r = Env.get("HEADROOM_ROOT", env) { return r }
    let exe = URL(fileURLWithPath: path).resolvingSymlinksInPath().deletingLastPathComponent()
    var dir = exe
    while dir.path != "/" {
      if fileExists(dir.appendingPathComponent("headroom.mjs").path) { return dir.path }
      dir = dir.deletingLastPathComponent()
    }
    let up = exe.deletingLastPathComponent()
    var isDir: ObjCBool = false
    if exe.lastPathComponent == "bin" && FileManager.default.fileExists(atPath: up.appendingPathComponent("hooks").path, isDirectory: &isDir) && isDir.boolValue { return up.path }
    let resources = up.appendingPathComponent("Resources")
    if exe.lastPathComponent == "Helpers" && FileManager.default.fileExists(atPath: resources.appendingPathComponent("hooks").path, isDirectory: &isDir) && isDir.boolValue { return resources.path }
    return exe.path
  }

  public static var SELF: String { URL(fileURLWithPath: program).standardizedFileURL.path }

  public static func stateDir(_ env: [String: String] = Env.current) -> String {
    Env.get("HEADROOM_STATE", env) ?? joinPath(home(env), "Library", "Application Support", "Headroom")
  }

  public static func home(_ env: [String: String] = Env.current) -> String {
    Env.get("HOME", env) ?? NSHomeDirectory()
  }

  public static func configFiles(_ env: [String: String] = Env.current) -> [String] {
    [joinPath(stateDir(env), "headroom.config.json"), joinPath(ROOT, "headroom.config.json")]
  }

  public static func configFile(_ env: [String: String] = Env.current) -> String {
    Env.get("HEADROOM_CONFIG", env) ?? configFiles(env).first(where: fileExists) ?? configFiles(env)[0]
  }
}
