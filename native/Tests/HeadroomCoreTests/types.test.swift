import Testing
import HeadroomCore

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
    #expect(Types.shape("node " + String(repeating: "y", count: 100)) == "node " + String(repeating: "y", count: Store.CMD_LEN - 5))
  }

  @Test("locate finds where to put headroom run") func locateFindsWhere() {
    let c = "cd code && CI=1 npm test | tail"
    let hit = Types.locate(c)!
    #expect(c.jsSlice(hit.at) == "npm test | tail")
    #expect(Types.segments("a \"b c\" && d'e'").map { $0.map(\.text).joined(separator: ",") }.joined(separator: "|") == "a,b c|de")
  }
}
