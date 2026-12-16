import HeadroomCore

enum Cases {
  static let SEED_CASES: [(String, [String])] = [
    ("test-file", ["node --test test/gauge.test.js", "node --test --test-concurrency=1 test/a.test.mjs", "node --test src/cart.test.ts"]),
    ("test-suite", ["npm test", "npm run test", "node --test", "node --test test/", "node --test \"test/*.test.js\"", "node --test a.test.js b.test.js", "npm test -- --watch", "npm t",
                    "pnpm test", "yarn test", "bun test", "npm run test:unit", "npx vitest run", "vitest", "jest --ci", "npx mocha", "pytest -x", "python3 -m pytest", "go test ./..."]),
    ("rust-build", ["cargo build --release", "cargo +nightly check", "cargo test -p x", "cargo clippy", "cargo run", "npx tauri build", "tauri dev", "npm run tauri build", "cargo tauri build", "pnpm tauri build"]),
    ("js-build", ["npm run build", "pnpm build", "yarn build", "bun run build", "npm run build:web", "npx vite build", "next build"]),
    ("jvm-build", ["./gradlew test", "gradle build", "mvn -q package", "./mvnw verify"]),
    ("image-build", ["docker build -t app .", "docker buildx build --platform linux/amd64 ."]),
    ("browser-sweep", ["npx playwright test", "playwright test", "pnpm exec playwright test", "cypress run", "npx cypress run"]),
    ("bench", ["npm run bench", "npm run bench:real", "npm run bench:fresh -- --keep", "pnpm run bench", "yarn bench"]),
    ("xcode", ["xcodebuild -scheme App build", "swift build", "swift test"]),
    ("install", ["npm ci", "npm install", "npm i", "pnpm install", "yarn install", "yarn"]),
  ]

  static let AGENT_PS = """
      PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM
      900     1   900    20:00:00   0:01.00   0.0   2048 -zsh
     1000   900  1000    16:00:00   5:00.00   1.0 204800 /Users/me/.local/bin/claude
     1001  1000  1000    15:59:00   0:10.00   0.5  51200 claude
     1100  1001  1100    02:00:00   0:01.00   0.0   2048 /bin/zsh
     1101  1100  1100    02:00:00   0:30.00  40.0 102400 node
     1102  1100  1100    01:00:00   0:10.00  10.0  51200 node
     1200  1001  1200    03:00:00   0:00.50   0.0   1024 /bin/zsh
     1201  1200  1200       00:05   0:00.00   0.0    512 sleep
     1210  1001  1210    01:30:00   0:00.50   0.0   1024 zsh
     1211  1210  1210       00:02   0:00.00   0.0    512 /bin/sleep
     1300  1001  1300       04:00   0:01.00   1.0  40960 node
     1301  1300  1300       03:58   0:02.00   2.0  30720 npm run secret:task --token x
     1302  1301  1300       03:50   3:00.00  95.0 409600 /Users/me/.nvm/versions/node/v24/bin/node
     1400  1001  1400       01:00   0:00.20   0.0  40960 node
     1500  1001  1500       33:20  31:40.00  99.0  20480 node
     2000     1  2000    01:00:00   0:05.00   0.1 102400 claude
     3000     1  3000    02:00:00   0:20.00   0.5  61440 /opt/homebrew/bin/codex
     3001  3000  3000    02:00:00   0:05.00   0.2  20480 codex-code-mode-host
     3002  3001  3002       10:00   0:00.10   0.0   2048 bash
     3003  3002  3002       09:00   2:00.00  80.0 204800 cargo
     3004  3003  3002       08:00   1:00.00 150.0 307200 rustc
     5000     1  5000    10:00:00   1:00.00   5.0 102400 node

    """

  static let AGENT_JOBS: [JSON] = [
    ["id": 7, "type": "test-suite", "state": "running", "pid": 1300, "childPid": 1301],
    ["id": 8, "type": "rust-build", "state": "waiting", "pid": 1400, "childPid": nil],
  ]

  static let PREFIX_CASES: [(String, String)] = [
    ("cd code && npm test", "test-suite"),
    ("cd \"/Users/me/Code/shop\" && npm test", "test-suite"),
    ("nice -n 19 npm test", "test-suite"),
    ("nice -19 cargo build", "rust-build"),
    ("env CI=1 npm test", "test-suite"),
    ("CI=1 FOO=bar npm test", "test-suite"),
    ("time npx playwright test", "browser-sweep"),
    ("cd code && nice -n 19 env X=1 time node --test test/a.test.js", "test-file"),
    ("npm test 2>&1 | tail -40", "test-suite"),
    ("node --test test/a.test.js > /tmp/out.txt 2>&1", "test-file"),
    ("/Users/me/.nvm/versions/node/v24/bin/node --test test/a.test.js", "test-file"),
    ("cd code &&\n  cargo build", "rust-build"),
    ("npm ci && npm test", "test-suite"),
    ("(cd companion-app && cargo check)", "rust-build"),
    ("caffeinate -i npm run bench:real", "bench"),
  ]

  static let NAMED_AT: Double = 1800000000000
  static let NAMED_PS = """
      PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM
     4000     1  4000    05:00:00   1:00.00   2.0 204800 /Users/me/.local/bin/claude
     4100  4000  4100       02:00   0:00.10   0.0   2048 /bin/zsh
     4101  4100  4100       02:00   0:01.00   5.0  10240 tail
     4200  4000  4200       00:35   0:00.10   0.0   2048 /bin/zsh
     4201  4200  4200       00:35   0:02.00  12.0  40960 node
     4202  4201  4200       00:30   0:00.00   0.0    512 sleep
     4300  4000  4300       01:00   0:00.10   0.0   2048 /bin/zsh
     4301  4300  4300       01:00   0:00.50   1.0  40960 node
     4302  4301  4301       00:59   0:30.00  90.0 307200 npm
     4400  4000  4400    01:00:00   0:00.10   0.0   2048 /bin/zsh
     4401  4400  4400    01:00:00   0:00.10   0.0  51200 python3
     6000     1  6000    00:10:00   0:10.00   1.0 102400 claude
     6100  6000  6100       00:31   0:00.10   0.0   2048 /bin/zsh

    """

  static let NAMED_JOBS: [JSON] = [["id": 9, "type": "test-suite", "state": "running", "pid": 4301, "childPid": 4302, "label": "Run the tests"]]

  static let NAMED_LINES: String = {
    let T = NAMED_AT / 1000
    func t(_ d: Double) -> String { (T - d).js }
    return [
      "\(t(3650)) 4000 Old thing\t:",
      "\(t(121)) 4000 Watch the build log\t:",
      "\(t(90)) 4000 List the folder\t:",
      "\(t(62)) 4000 Run the tests\t:",
      "\(t(61)) 4000 Run the tests through Headroom\t:",
      "\(t(36)) 4000 Turn load-test staging off and check that it \\\"really\\\" stopped, then report back to me\t:",
      "\(t(35)) 7777 From a session that ended\t:",
      "\(t(31)) 6000 \t:",
    ].joined(separator: "\n") + "\n"
  }()
}
