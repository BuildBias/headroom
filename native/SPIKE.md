# Swift spike: status, check, reading

Measured 14 Dec 2026, MacBook (8 cores, 4P+4E, 8.6 GB), macOS 27.2, on battery.

## Build

- `sh native/build.sh`: swiftc -O, arm64 + x86_64, lipo.
- Universal binary: 429,056 bytes (419 KB).
- `lipo -info`: x86_64 arm64.
- x86_64 slice runs (Rosetta): `arch -x86_64 native/build/headroom status`.
- `env -i native/build/headroom status`: runs, exit 0, no Node on PATH.

## Correctness: Node vs Swift `status`, 5 runs back to back

| field | run 1 | run 2 | run 3 | run 4 | run 5 |
| --- | --- | --- | --- | --- | --- |
| memory free % | 35 = 35 | 35 = 35 | 35 = 35 | 35 = 35 | 35 = 35 |
| swap MB | 3767/5120 = | 3767/5120 = | 3767/5120 = | 3767/5120 = | 3767/5120 = |
| cores | 8 = 8 | 8 = 8 | 8 = 8 | 8 = 8 | 8 = 8 |
| load | 4.79 3.57 5.32 = | = | = | = | = |
| disk free GB | 26.2 = 26.2 | = | = | = | = |
| battery % | 100 = 100 | = | = | = | = |
| state | discharging = | = | = | = | = |
| minutes | 6:44 left = | = | = | = | = |
| thermal | no limit recorded = | = | = | = | = |
| verdict | light: memory pressure warning; disk fell 1.2 GB in 10 min = | = | = | = | = |

- `check` exit code: Node 10, Swift 10.
- Memory free %: `kern.memorystatus_level` equals memory_pressure's figure (5/5 and 3/3 samples).
- vm_statistics64 free+inactive+purgeable+speculative gave 18% when memory_pressure said 34%: not it.
- Per-process %cpu, RSS, CPU time: equal to `ps` for own processes (10/10 checked).

## Speed: 20 runs each, wall ms

Load average 4.61 3.59 5.30 on 8 cores during the run.

| command | median | p90 |
| --- | --- | --- |
| `node -e ''` | 27.8 | 30.1 |
| `node headroom.mjs status` | 85.6 | 96.1 |
| `headroom status` (Swift) | 12.8 | 15.5 |
| `headroom reading --json` (Swift) | 19.3 | 24.1 |
| `headroom check` (Swift) | 13.5 | 18.5 |

## Gaps

- Other users' processes (root, _windowserver…): 192 of 528 unreadable without root.
- They held 314 MB RSS, 40% CPU in one sample; ps/top are setuid root.
- Swift opens the database without writing: no latest, readings, memhist, last.txt updates.
- Network and GPU not ported.
- Untested: charging, charged, AC attached, no battery, thermal throttling.

## Network and GPU, next

- Default route: routing socket (`PF_ROUTE`, `RTM_GET` for 0.0.0.0).
- Interface bytes: `getifaddrs` + `if_data.ifi_ibytes/ifi_obytes`.
- Per-process bytes (nettop): NetworkStatistics is private; candidate is skipping it.
- GPU: IOKit `IOServiceMatching("IOAccelerator")`, read `PerformanceStatistics`.
