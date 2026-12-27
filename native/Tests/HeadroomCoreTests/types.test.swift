import Foundation
import Testing
import HeadroomCore

fileprivate let ROOT = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
fileprivate let AGENT: [(String, String?, String?)] = (try! JSON.parse(String(contentsOfFile: ROOT + "/test/agent-commands.json", encoding: .utf8))).array.map { ($0[0].jsText, $0[1].asString, $0[2].asString) }

fileprivate func sh(_ args: [String]) -> (status: Int32, stdout: String) {
  let p = Process(), out = Pipe()
  p.executableURL = URL(fileURLWithPath: "/bin/sh")
  p.arguments = args
  p.standardOutput = out
  p.standardError = FileHandle.nullDevice
  try! p.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

fileprivate func structure(_ cmd: String) -> [String] { Types.parse(cmd).map { "\($0.toks.map(\.text).joined(separator: " "))|\($0.sep)|\($0.parent != nil)" } }

@Suite struct TypesTests {
  func type(_ c: String?) -> String? { Types.classify(c)?["type"].asString }

  @Test("every seed type") func everySeedType() {
    for (want, cmds) in Cases.SEED_CASES {
      for c in cmds { #expect(type(c) == want, "\(c)") }
    }
  }

  @Test("shape and seed guesses") func shapeAndSeedGuesses() {
    #expect(Types.classify("npm test") == ["type": "test-suite", "heavy": true, "guess": ["memMB": 1500, "cpu": 4, "minutes": 10, "diskMB": 400]])
    #expect(Types.classify("node --test x.test.js") == ["type": "test-file", "heavy": false, "guess": ["memMB": 400, "cpu": 1, "minutes": 1, "diskMB": 100]])
    #expect(Types.classify("cargo build")?["heavy"] == true)
    #expect(Types.classify("npm ci")?["heavy"] == false)
  }

  @Test("prefixes") func prefixes() {
    for (c, want) in Cases.PREFIX_CASES { #expect(type(c) == want, "\(c)") }
  }

  @Test("non-matches") func nonMatches() {
    let cmds: [String?] = ["cat package.json", "git log --grep test", "ls test", "echo cargo", "grep -r bench .", "echo \"npm test\"", "git commit -m \"cargo build fix\"",
                           "rg playwright docs", "node -e \"1\"", "node headroom.mjs status", "npm run lint", "cat scripts/build.mjs", "jq .scripts package.json", "ls -la", "", "   ", nil]
    for c in cmds { #expect(Types.classify(c) == nil, "\(String(describing: c))") }
  }

  @Test("config adds and overrides types") func configAddsAndOverrides() throws {
    let types = try Types.buildTypes(["test-suite": ["memMB": 2000], "verify": ["heavy": true, "memMB": 900, "match": ["^npm run verify(?=\\s|$)"]]])
    #expect(Types.classify("npm test", types)?["guess"]["memMB"] == 2000)
    #expect(Types.classify("npm test", types)?["guess"]["cpu"] == 4)
    #expect(Types.classify("npm run verify", types) == ["type": "verify", "heavy": true, "guess": ["memMB": 900, "cpu": 2, "minutes": 2, "diskMB": 100]])
    #expect(try Types.buildTypes(["other": ["memMB": 700]]).other.memMB == 700)
  }

  @Test("shape: program and first argument after wrappers, set-up steps and headroom run") func shape() {
    let cases: [(String?, String?)] = [
      ("cd native && nice -n 19 swift test --scratch-path .b --filter X 2>&1 | tail -30", "swift test"),
      ("swift test", "swift test"),
      ("timeout 90 swift build -c release", "swift build"),
      ("sh native/build.sh --scratch-path .b", "sh native/build.sh"),
      ("npm run test:changed -- test/a.test.js", "npm run test:changed"),
      ("pnpm exec jest --verbose", "pnpm exec jest"),
      ("node --test test/a.test.js test/b.test.js", "node --test"),
      ("node --disable-warning=X ./stats.mjs --out x", "node ./stats.mjs"),
      ("env CI=1 time npx jest __tests__/a.test.js", "npx jest"),
      ("\"/opt/h/bin/headroom\" run --quiet --type other --label \"Build it\" -- nice -n 19 sh build.sh", "sh build.sh"),
      ("node /x/headroom.mjs run -- npm test", "npm test"),
      ("export A=1; ./timing.sh", "timing.sh"),
      ("ls", "ls"),
      ("cd /tmp", nil), ("   ", nil), (nil, nil),
    ]
    for (c, want) in cases { #expect(Types.shape(c) == want, "\(String(describing: c))") }
    #expect(Types.shape("swift test --filter " + String(repeating: "x", count: 100)) == "swift test")
    #expect(Types.shape("node " + String(repeating: "y", count: 1000)) == "node " + String(repeating: "y", count: Store.CMD_LEN - 5))
  }

  @Test("a command cut off after any word or character is still read") func cutOff() {
    let wrappers = ["timeout", "gtimeout", "timeout -k", "timeout 5", "nice", "nice -n", "nice -n 19", "env", "env -i", "time -p", "A=1 timeout", "cd x && nice -n", "timeout 5 nice -n", "headroom run -- timeout", "sh -c 'nice -n'"]
    let long = String(repeating: "a", count: Store.CMD_LEN - 10)
    for c in wrappers + ["A=\(long) timeout 5 npm test", "A=\(long) nice -n 19 npm test"] {
      _ = (Types.shape(c), Types.exact(c), Types.classify(c), Types.exact(argv: c.split(separator: " ").map(String.init)))
    }
    for c in ["timeout", "timeout -k", "nice -n", "A=1 nice -n"] {
      #expect(Types.shape(c) == nil, "\(c)")
      #expect(Types.exact(c) == nil, "\(c)")
      #expect(Types.classify(c) == nil, "\(c)")
    }
    for (c, _, _) in AGENT {
      for n in 0...c.count {
        let part = String(c.prefix(n))
        _ = (Types.shape(part), Types.exact(part), Types.locate(part))
      }
    }
  }

  @Test("locate finds where to put headroom run") func locateFindsWhere() {
    let c = "cd code && CI=1 npm test | tail"
    let hit = Types.locate(c)!
    #expect(c.jsSlice(hit.at) == "npm test | tail")
    #expect(Types.segments("a \"b c\" && d'e'").map { $0.map(\.text).joined(separator: ",") }.joined(separator: "|") == "a,b c|de")
  }

  @Test("agent commands: type by real shell structure, not by words in text") func agentCommands() {
    #expect(AGENT.count >= 30)
    for (c, want, how) in AGENT {
      let hit = Types.locate(c)
      #expect(hit?.type.name == want, "\(c)")
      if let hit { #expect((Hook.wrapped(c, hit) == nil ? "prefix" : "wrap") == how, "\(c)") }
    }
  }

  @Test("the suggested command runs exactly what the agent wrote") func suggestedRunsTheSame() {
    let run = "\"\(Paths.SELF)\" run --session s1"
    for (c, want, _) in AGENT where want != nil {
      let hit = Types.locate(c)!, full = Hook.redirect(c, hit, "s1"), r = re(" --env \\w+", "g").replace(full, "")
      #expect(sh(["-n", "-c", full]).status == 0, "\(full)")
      guard let w = Hook.wrapped(c, hit) else {
        #expect(r.replacingOccurrences(of: "\(run) -- ", with: "") == c, "\(r)")
        #expect(structure(r).map { $0.replacingOccurrences(of: "\(Paths.SELF) run --session s1 -- ", with: "") } == structure(c), "\(r)")
        continue
      }
      let prefix = "\(w.head.isEmpty ? "" : "\(w.head) ")\(run) --type \(hit.type.name) -- sh -c "
      #expect(r.hasPrefix(prefix), "\(r)")
      #expect(sh(["-c", "printf %s " + r.jsSlice(prefix.utf16.count)]).stdout == w.body, "\(r)")
      #expect(sh(["-n", "-c", w.body]).status == 0, "\(w.body)")
      let strip = { (x: [String]) in x.map { $0.split(separator: "|", omittingEmptySubsequences: false).enumerated().filter { $0.offset != 1 }.map { String($0.element) }.joined(separator: "|") } }
      #expect(strip(structure(re("&&$").replace(w.head, "")) + structure(w.body)) == strip(structure(c)), "\(r)")
    }
  }

  @Test("reviewer case: a script that only contains npm test passes through") func reviewerCase() {
    for c in ["cat > t.sh <<'EOF'\nnpm test\nEOF", "echo \"npm test\" > t.sh", "printf '%s\\n' 'npm test' > t.sh", "tee t.sh <<EOF\nnpm test\nEOF"] { #expect(Types.locate(c) == nil, "\(c)") }
    let c = "cat > t.sh <<'EOF'\nnpm test\nEOF\nnpm test"
    let hit = Types.locate(c)!
    #expect(c.jsSlice(hit.at) == "npm test")
    #expect(Hook.redirect(c, hit, .null) == "cat > t.sh <<'EOF'\nnpm test\nEOF\n\"\(Paths.SELF)\" run -- npm test")
  }

  @Test("lexer: quotes, heredocs, comments, substitutions") func lexer() {
    func texts(_ c: String) -> [String] { Types.parse(c).map { $0.toks.map(\.text).joined(separator: ",") } }
    #expect(texts("a 'b c' \"d $(e f) g\" # h\ni <<-X\n\tj\n\tX\nk") == ["a,b c,d $(e f) g", "e,f", "i", "k"])
    #expect(texts("a `b` <(c) $((1+2)) ${d:-e} 2>&1 &>/dev/null") == ["a,`b`,<(c),$((1+2)),${d:-e},2>&1,&>/dev/null", "b", "c"])
    #expect(Types.parse("a && b || c | d; e & f").map(\.sep) == ["&&", "||", "|", ";", "&", ""])
  }

  @Test func settingsArePartOfTheCommand() {
    #expect(Types.exact("TARGET=device ./build.sh") == "TARGET=device build.sh")
    #expect(Types.exact("TARGET=simulator ./build.sh") == "TARGET=simulator build.sh")
    #expect(Types.exact("B=2 A=/x/y ./build.sh") == "A=/x/y B=2 build.sh")
    #expect(Types.exact("export TARGET=device && ./build.sh") == "TARGET=device build.sh")
    #expect(Types.exact("env TARGET=device ./build.sh") == "TARGET=device build.sh")
    #expect(Types.exact("PATH=/a:/b HEADROOM_STATE=/x ./build.sh") == "build.sh")
    #expect(Types.exact("API_TOKEN=abc123 npm test") == "API_TOKEN=*** npm test")
    #expect(Types.identity(argv: ["./build.sh"], settings: ["TARGET": "device"]) == "TARGET=device build.sh")
    let c = "cd app && TARGET=device npm test", hit = Types.locate(c)!
    let r = Hook.redirect(c, hit, .null)
    #expect(r == "cd app && TARGET=device \"\(Paths.SELF)\" run --env TARGET -- npm test")
    #expect(Hook.seenKey(c, "/tmp", hit) == Hook.key(Hook.dirOf("/tmp", c), Types.identity(argv: ["npm", "test"], settings: ["TARGET": "device"])))
    #expect(Hook.seenKey(c, "/tmp", hit) != Hook.seenKey("cd app && npm test", "/tmp", Types.locate("cd app && npm test")!))
  }
}
