import Foundation
import Testing
@testable import HeadroomCore

@Suite struct StoreTests {
  static let NODE_SCHEMA = #"""
cmdpeaks:id TEXT*,session TEXT,peak_mb REAL,peak_cpu REAL,seen_at INTEGER!,headroom INTEGER
commands:id INTEGER*,key TEXT!,dir TEXT!,command TEXT!
hints:id INTEGER*,session TEXT,key TEXT!,description TEXT!,at INTEGER!
jobs:id INTEGER*,state TEXT!,type TEXT!,heavy INTEGER!,label TEXT,project TEXT,session TEXT,cmd TEXT,priority INTEGER!,forced INTEGER!,pid INTEGER!,child_pid INTEGER,arrived_at INTEGER!,started_at INTEGER,heartbeat INTEGER!,free_before REAL,peak_mb REAL,cpu_s REAL,tmp_dir TEXT,quiet_s REAL,queue_wait_s REAL,pid_start REAL,child_start REAL,beat_every REAL,beat_gap REAL,foot_mb REAL,agent TEXT,bg INTEGER,cmd_key TEXT
latest:id INTEGER*,at INTEGER!,claimed INTEGER,data TEXT
ledger:id INTEGER*,type TEXT!,label TEXT,project TEXT,session TEXT,cmd TEXT,forced INTEGER!,status TEXT!,waited_s REAL,duration_s REAL,peak_mb REAL,cpu_s REAL,disk_mb REAL,exit_code INTEGER,started_at TEXT,ended_at TEXT,disk_peak_mb REAL,disk_peak_swap_mb REAL,swap_grew_mb REAL,tmp_left_mb REAL,tmp_files INTEGER,tmp_at_least INTEGER,tmp_state TEXT,tmp_path TEXT,cwd_grew_mb REAL,watch_grew TEXT,load_start REAL,load_avg REAL,cores_used REAL,quiet_max_s REAL,signal TEXT,pgid INTEGER,est_minutes REAL,est_mem_mb REAL,est_basis TEXT,measure_ms TEXT,left_alive INTEGER,left_procs TEXT,overdue INTEGER,stopped_by TEXT,instant_fail INTEGER,job_id INTEGER,job_arrived_at INTEGER,mem_basis TEXT,cmd_key TEXT
memhist:at INTEGER*,free_pct REAL,swap_mb REAL,swapouts INTEGER,pageouts INTEGER,pressure INTEGER,avail_mb REAL,onset_mb REAL
notes:id INTEGER*,project TEXT,session TEXT,text TEXT!,created_at INTEGER!,expires_at INTEGER!
readings:at INTEGER*,free_gb REAL,memory_free REAL,verdict TEXT,reasons TEXT,load_per_core REAL
shadow:job_id INTEGER!*,arrived_at INTEGER!*,variant TEXT!*,at INTEGER!,room_mb REAL,est_mb REAL,real_est_mb REAL,type TEXT,project TEXT,kind TEXT
subwork:agent_id TEXT*,session TEXT,description TEXT,agent_type TEXT,model TEXT,effort TEXT,brief TEXT,notes TEXT,report TEXT,handed INTEGER!,started_at INTEGER,ended_at INTEGER,updated_at INTEGER!,checked_at INTEGER,byte_offset INTEGER!,ino INTEGER,mtime REAL
"""#

  static let FAKE = #"""
{"readings":{"memory":{"totalBytes":8589934592,"freePercent":20,"pressureLevel":2,"swapUsedMB":5000.5,"swapTotalMB":6144,"swapouts":10,"pageouts":20},"cpu":{"cores":8,"performanceCores":4,"efficiencyCores":4,"load":[12.1,9,8],"perCore":1.51},"disk":{"freeBytes":11700000000,"totalBytes":245000000000,"freeGB":11.7,"usedPercent":95},"battery":{"present":true,"percent":15,"state":"discharging","source":"Battery Power","minutesRemaining":40},"thermal":{"speedLimit":80},"gpu":null,"network":{"defaultRoute":true,"interface":"en0","inBps":1500000,"outBps":250000},"processes":{"topMemory":[{"pid":1,"ppid":0,"pgid":1,"ageS":5,"cpuS":1,"pcpu":2,"rssMB":300,"name":"Google Chrome Helper (Renderer) with a long name","cpu":2}],"topCpu":[{"pid":2,"ppid":1,"pgid":2,"ageS":5,"cpuS":1,"pcpu":50.5,"rssMB":30,"name":"node","cpu":50.5}],"heavy":{"node":1,"cargo":0,"postgres":0,"chrome":1,"vm":0}},"leftovers":{"summary":"1 spinning (1.0 cores), 0 waiting loops, oldest 20m00s","spinningCount":1,"cores":1,"loopCount":0,"oldestS":1200,"longLived":[]}},"errors":{"gpu":"no GPU"}}
"""#

  static let NODE_OUT = #"""
{
  "queue": {
    "waiting": [
      {
        "id": 1,
        "state": "waiting",
        "type": "test-suite",
        "heavy": true,
        "label": "Run tests",
        "project": "shop",
        "session": "sess-abcdef-1",
        "priority": 0,
        "force": false,
        "pid": 1,
        "arrivedAt": 1799999995000,
        "startedAt": null,
        "heartbeat": 1800000000000,
        "orphan": false,
        "quietS": null,
        "queueWaitedS": 0,
        "tmpDir": null,
        "childPid": null,
        "peakMB": null,
        "footMB": null,
        "pidStart": null,
        "childStart": null,
        "beatEvery": null,
        "beatGap": null
      }
    ],
    "running": [
      {
        "id": 2,
        "state": "running",
        "type": "rust-build",
        "heavy": true,
        "label": null,
        "project": "app",
        "session": null,
        "priority": 2,
        "force": true,
        "pid": 1,
        "arrivedAt": 1799999910000,
        "startedAt": 1799999940000,
        "heartbeat": 1800000000000,
        "orphan": false,
        "quietS": 12,
        "queueWaitedS": 3.5,
        "tmpDir": "/tmp/h/x",
        "childPid": 1,
        "peakMB": 512.5,
        "footMB": null,
        "pidStart": null,
        "childStart": null,
        "beatEvery": null,
        "beatGap": null
      },
      {
        "id": 3,
        "state": "running",
        "type": "install",
        "heavy": false,
        "label": null,
        "project": null,
        "session": "sess-2",
        "priority": 0,
        "force": false,
        "pid": 2147483,
        "arrivedAt": 1799999991000,
        "startedAt": 1799999992000,
        "heartbeat": 1800000000000,
        "orphan": true,
        "quietS": null,
        "queueWaitedS": 0,
        "tmpDir": "/tmp/h/y",
        "childPid": 2147484,
        "peakMB": 100,
        "footMB": null,
        "pidStart": null,
        "childStart": null,
        "beatEvery": null,
        "beatGap": null
      }
    ],
    "finishing": [
      {
        "id": 4,
        "state": "finishing",
        "type": "other",
        "heavy": false,
        "label": "x",
        "project": "shop",
        "session": null,
        "priority": 0,
        "force": false,
        "pid": 1,
        "arrivedAt": 1799999997000,
        "startedAt": 1799999998000,
        "heartbeat": 1800000000000,
        "orphan": false,
        "quietS": null,
        "queueWaitedS": 0,
        "tmpDir": null,
        "childPid": null,
        "peakMB": null,
        "footMB": null,
        "pidStart": null,
        "childStart": null,
        "beatEvery": null,
        "beatGap": null
      }
    ]
  },
  "swept": [
    3
  ],
  "ids": [
    2,
    3,
    4,
    5,
    6,
    7
  ],
  "rows": [
    {
      "id": 7,
      "type": "cargo-x",
      "label": null,
      "project": null,
      "session": null,
      "cmd": null,
      "forced": false,
      "status": "done",
      "exitCode": 0,
      "signal": null,
      "waitedS": null,
      "durationS": 5,
      "peakMB": 10,
      "cpuS": 1,
      "coresUsed": null,
      "loadStart": null,
      "loadAvg": null,
      "diskPeakMB": null,
      "diskPeakSwapMB": null,
      "swapGrewMB": null,
      "tmpLeftMB": null,
      "tmpFiles": null,
      "tmpAtLeast": null,
      "tmpState": null,
      "tmpPath": null,
      "cwdGrewMB": null,
      "watchGrew": null,
      "quietMaxS": null,
      "pgid": null,
      "estMinutes": null,
      "estMemMB": null,
      "estBasis": null,
      "measureMs": null,
      "leftAlive": null,
      "leftProcs": null,
      "overdue": null,
      "stoppedBy": null,
      "instantFail": false,
      "startedAt": null,
      "endedAt": "2027-01-15T08:00:00.005Z"
    },
    {
      "id": 6,
      "type": "test-suite",
      "label": "Run tests",
      "project": "shop",
      "session": "sess-abcdef-1",
      "cmd": null,
      "forced": true,
      "status": "done",
      "exitCode": 1,
      "signal": null,
      "waitedS": 10,
      "durationS": 1,
      "peakMB": null,
      "cpuS": null,
      "coresUsed": null,
      "loadStart": null,
      "loadAvg": null,
      "diskPeakMB": null,
      "diskPeakSwapMB": null,
      "swapGrewMB": null,
      "tmpLeftMB": null,
      "tmpFiles": null,
      "tmpAtLeast": null,
      "tmpState": null,
      "tmpPath": null,
      "cwdGrewMB": null,
      "watchGrew": null,
      "quietMaxS": null,
      "pgid": null,
      "estMinutes": null,
      "estMemMB": null,
      "estBasis": null,
      "measureMs": null,
      "leftAlive": null,
      "leftProcs": null,
      "overdue": null,
      "stoppedBy": null,
      "instantFail": true,
      "startedAt": "2027-01-15T07:59:00.000Z",
      "endedAt": "2027-01-15T08:00:00.004Z"
    },
    {
      "id": 5,
      "type": "test-suite",
      "label": "Run tests",
      "project": "shop",
      "session": "sess-abcdef-1",
      "cmd": null,
      "forced": true,
      "status": "done",
      "exitCode": 1,
      "signal": null,
      "waitedS": 10,
      "durationS": 10,
      "peakMB": null,
      "cpuS": null,
      "coresUsed": null,
      "loadStart": null,
      "loadAvg": null,
      "diskPeakMB": null,
      "diskPeakSwapMB": null,
      "swapGrewMB": null,
      "tmpLeftMB": null,
      "tmpFiles": null,
      "tmpAtLeast": null,
      "tmpState": null,
      "tmpPath": null,
      "cwdGrewMB": null,
      "watchGrew": null,
      "quietMaxS": null,
      "pgid": null,
      "estMinutes": null,
      "estMemMB": null,
      "estBasis": null,
      "measureMs": null,
      "leftAlive": null,
      "leftProcs": null,
      "overdue": null,
      "stoppedBy": null,
      "instantFail": false,
      "startedAt": "2027-01-15T07:59:00.000Z",
      "endedAt": "2027-01-15T08:00:00.003Z"
    },
    {
      "id": 4,
      "type": "test-suite",
      "label": "Run tests",
      "project": "other",
      "session": "sess-abcdef-1",
      "cmd": null,
      "forced": true,
      "status": "done",
      "exitCode": 0,
      "signal": null,
      "waitedS": 10,
      "durationS": 90,
      "peakMB": 1200,
      "cpuS": 300,
      "coresUsed": null,
      "loadStart": null,
      "loadAvg": null,
      "diskPeakMB": null,
      "diskPeakSwapMB": null,
      "swapGrewMB": null,
      "tmpLeftMB": null,
      "tmpFiles": null,
      "tmpAtLeast": null,
      "tmpState": null,
      "tmpPath": null,
      "cwdGrewMB": null,
      "watchGrew": null,
      "quietMaxS": null,
      "pgid": null,
      "estMinutes": null,
      "estMemMB": null,
      "estBasis": null,
      "measureMs": null,
      "leftAlive": null,
      "leftProcs": null,
      "overdue": null,
      "stoppedBy": null,
      "instantFail": false,
      "startedAt": "2027-01-15T07:59:00.000Z",
      "endedAt": "2027-01-15T08:00:00.002Z"
    },
    {
      "id": 3,
      "type": "test-suite",
      "label": "Run tests",
      "project": "shop",
      "session": "sess-abcdef-1",
      "cmd": null,
      "forced": true,
      "status": "done",
      "exitCode": 0,
      "signal": null,
      "waitedS": null,
      "durationS": 30,
      "peakMB": 700,
      "cpuS": 15,
      "coresUsed": null,
      "loadStart": null,
      "loadAvg": 3,
      "diskPeakMB": null,
      "diskPeakSwapMB": null,
      "swapGrewMB": null,
      "tmpLeftMB": null,
      "tmpFiles": null,
      "tmpAtLeast": null,
      "tmpState": null,
      "tmpPath": null,
      "cwdGrewMB": null,
      "watchGrew": null,
      "quietMaxS": null,
      "pgid": null,
      "estMinutes": null,
      "estMemMB": null,
      "estBasis": null,
      "measureMs": null,
      "leftAlive": null,
      "leftProcs": null,
      "overdue": null,
      "stoppedBy": null,
      "instantFail": false,
      "startedAt": null,
      "endedAt": "2027-01-15T08:00:00.001Z"
    },
    {
      "id": 2,
      "type": "test-suite",
      "label": "Run tests",
      "project": "shop",
      "session": "sess-abcdef-1",
      "cmd": null,
      "forced": true,
      "status": "done",
      "exitCode": 0,
      "signal": null,
      "waitedS": 10,
      "durationS": 60,
      "peakMB": 900.5,
      "cpuS": 120,
      "coresUsed": null,
      "loadStart": null,
      "loadAvg": 1.2,
      "diskPeakMB": 300,
      "diskPeakSwapMB": 100,
      "swapGrewMB": null,
      "tmpLeftMB": null,
      "tmpFiles": null,
      "tmpAtLeast": true,
      "tmpState": null,
      "tmpPath": null,
      "cwdGrewMB": null,
      "watchGrew": {
        "a": 1
      },
      "quietMaxS": null,
      "pgid": null,
      "estMinutes": null,
      "estMemMB": null,
      "estBasis": null,
      "measureMs": {
        "du": 12
      },
      "leftAlive": null,
      "leftProcs": [
        {
          "pid": 5,
          "name": "node"
        }
      ],
      "overdue": false,
      "stoppedBy": null,
      "instantFail": false,
      "startedAt": "2027-01-15T07:59:00.000Z",
      "endedAt": "2027-01-15T08:00:00.000Z"
    },
    {
      "id": 1,
      "type": "install",
      "label": null,
      "project": null,
      "session": "sess-2",
      "cmd": null,
      "forced": false,
      "status": "lost",
      "exitCode": null,
      "signal": null,
      "waitedS": 1,
      "durationS": 9,
      "peakMB": 100,
      "cpuS": 1.5,
      "coresUsed": null,
      "loadStart": null,
      "loadAvg": null,
      "diskPeakMB": null,
      "diskPeakSwapMB": null,
      "swapGrewMB": null,
      "tmpLeftMB": null,
      "tmpFiles": null,
      "tmpAtLeast": null,
      "tmpState": "kept (run lost)",
      "tmpPath": "/tmp/h/y",
      "cwdGrewMB": null,
      "watchGrew": null,
      "quietMaxS": null,
      "pgid": 2147484,
      "estMinutes": null,
      "estMemMB": null,
      "estBasis": null,
      "measureMs": null,
      "leftAlive": null,
      "leftProcs": null,
      "overdue": null,
      "stoppedBy": null,
      "instantFail": false,
      "startedAt": "2027-01-15T07:59:52.000Z",
      "endedAt": "2027-01-15T08:00:01.000Z"
    }
  ],
  "rowsWhere": [
    {
      "id": 6,
      "type": "test-suite",
      "label": "Run tests",
      "project": "shop",
      "session": "sess-abcdef-1",
      "cmd": null,
      "forced": true,
      "status": "done",
      "exitCode": 1,
      "signal": null,
      "waitedS": 10,
      "durationS": 1,
      "peakMB": null,
      "cpuS": null,
      "coresUsed": null,
      "loadStart": null,
      "loadAvg": null,
      "diskPeakMB": null,
      "diskPeakSwapMB": null,
      "swapGrewMB": null,
      "tmpLeftMB": null,
      "tmpFiles": null,
      "tmpAtLeast": null,
      "tmpState": null,
      "tmpPath": null,
      "cwdGrewMB": null,
      "watchGrew": null,
      "quietMaxS": null,
      "pgid": null,
      "estMinutes": null,
      "estMemMB": null,
      "estBasis": null,
      "measureMs": null,
      "leftAlive": null,
      "leftProcs": null,
      "overdue": null,
      "stoppedBy": null,
      "instantFail": true,
      "startedAt": "2027-01-15T07:59:00.000Z",
      "endedAt": "2027-01-15T08:00:00.004Z"
    },
    {
      "id": 5,
      "type": "test-suite",
      "label": "Run tests",
      "project": "shop",
      "session": "sess-abcdef-1",
      "cmd": null,
      "forced": true,
      "status": "done",
      "exitCode": 1,
      "signal": null,
      "waitedS": 10,
      "durationS": 10,
      "peakMB": null,
      "cpuS": null,
      "coresUsed": null,
      "loadStart": null,
      "loadAvg": null,
      "diskPeakMB": null,
      "diskPeakSwapMB": null,
      "swapGrewMB": null,
      "tmpLeftMB": null,
      "tmpFiles": null,
      "tmpAtLeast": null,
      "tmpState": null,
      "tmpPath": null,
      "cwdGrewMB": null,
      "watchGrew": null,
      "quietMaxS": null,
      "pgid": null,
      "estMinutes": null,
      "estMemMB": null,
      "estBasis": null,
      "measureMs": null,
      "leftAlive": null,
      "leftProcs": null,
      "overdue": null,
      "stoppedBy": null,
      "instantFail": false,
      "startedAt": "2027-01-15T07:59:00.000Z",
      "endedAt": "2027-01-15T08:00:00.003Z"
    }
  ],
  "runs": {
    "cargo-x": {
      "projects": {
        "": {
          "ok": [
            {
              "type": "cargo-x",
              "durationS": 5,
              "peakMB": 10,
              "memBasis": null,
              "cpuS": 1,
              "diskPeakMB": null,
              "diskPeakSwapMB": null,
              "loadAvg": null
            }
          ],
          "n": 1,
          "failed": 0
        }
      }
    },
    "test-suite": {
      "projects": {
        "other": {
          "ok": [
            {
              "type": "test-suite",
              "durationS": 90,
              "peakMB": 1200,
              "memBasis": null,
              "cpuS": 300,
              "diskPeakMB": null,
              "diskPeakSwapMB": null,
              "loadAvg": null
            }
          ],
          "n": 1,
          "failed": 0
        },
        "shop": {
          "ok": [
            {
              "type": "test-suite",
              "durationS": 30,
              "peakMB": 700,
              "memBasis": null,
              "cpuS": 15,
              "diskPeakMB": null,
              "diskPeakSwapMB": null,
              "loadAvg": 3
            },
            {
              "type": "test-suite",
              "durationS": 60,
              "peakMB": 900.5,
              "memBasis": null,
              "cpuS": 120,
              "diskPeakMB": 300,
              "diskPeakSwapMB": 100,
              "loadAvg": 1.2
            }
          ],
          "n": 2,
          "failed": 1
        }
      }
    }
  },
  "estimates": {
    "test-file": {
      "heavy": false,
      "memMB": 400,
      "cpu": 1,
      "minutes": 1,
      "diskMB": 100,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 0
    },
    "test-suite": {
      "heavy": true,
      "memMB": 1500,
      "cpu": 4,
      "minutes": 10,
      "diskMB": 400,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 3
    },
    "test-suite/other": {
      "heavy": true,
      "memMB": 1200,
      "cpu": 3.3,
      "minutes": 1.5,
      "diskMB": 400,
      "source": "measured",
      "runs": 1,
      "failed": 0,
      "minS": null,
      "maxS": null,
      "load": "load not recorded",
      "diskGuessed": true,
      "basis": "1 run, load not recorded, disk a guess",
      "project": "other",
      "elsewhere": 2
    },
    "test-suite/shop": {
      "heavy": true,
      "memMB": 901,
      "cpu": 1.3,
      "minutes": 1,
      "diskMB": 200,
      "source": "measured",
      "runs": 2,
      "failed": 1,
      "minS": 30,
      "maxS": 60,
      "load": null,
      "diskGuessed": false,
      "basis": "2 runs, 30s to 1m00s",
      "project": "shop",
      "elsewhere": 1
    },
    "rust-build": {
      "heavy": true,
      "memMB": 2500,
      "cpu": 6,
      "minutes": 8,
      "diskMB": 3000,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 0
    },
    "js-build": {
      "heavy": true,
      "memMB": 1500,
      "cpu": 4,
      "minutes": 10,
      "diskMB": 400,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 0
    },
    "jvm-build": {
      "heavy": true,
      "memMB": 2500,
      "cpu": 6,
      "minutes": 8,
      "diskMB": 3000,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 0
    },
    "image-build": {
      "heavy": true,
      "memMB": 2500,
      "cpu": 6,
      "minutes": 8,
      "diskMB": 3000,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 0
    },
    "browser-sweep": {
      "heavy": true,
      "memMB": 1500,
      "cpu": 4,
      "minutes": 10,
      "diskMB": 200,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 0
    },
    "bench": {
      "heavy": true,
      "memMB": 2500,
      "cpu": 4,
      "minutes": 15,
      "diskMB": 5000,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 0
    },
    "xcode": {
      "heavy": true,
      "memMB": 3000,
      "cpu": 6,
      "minutes": 10,
      "diskMB": 3000,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 0
    },
    "install": {
      "heavy": false,
      "memMB": 600,
      "cpu": 2,
      "minutes": 2,
      "diskMB": 500,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 0
    },
    "other": {
      "heavy": false,
      "memMB": 500,
      "cpu": 2,
      "minutes": 2,
      "diskMB": 100,
      "source": "guess",
      "runs": 0,
      "failed": 0,
      "basis": "guess",
      "elsewhere": 0
    }
  },
  "instant": [
    {
      "id": 6,
      "session": "sess-abcdef-1",
      "type": "test-suite",
      "endedAt": "2027-01-15T08:00:00.004Z"
    }
  ],
  "history": [],
  "reading": {
    "readings": {
      "memory": {
        "totalBytes": 8589934592,
        "freePercent": 20,
        "pressureLevel": 2,
        "swapUsedMB": 5000.5,
        "swapTotalMB": 6144,
        "swapouts": 10,
        "pageouts": 20,
        "floorMB": 1393,
        "floorBasis": "17% of memory, no swap onset yet",
        "swapping": false,
        "swapWindowS": 10
      },
      "cpu": {
        "cores": 8,
        "performanceCores": 4,
        "efficiencyCores": 4,
        "load": [
          12.1,
          9,
          8
        ],
        "perCore": 1.51
      },
      "disk": {
        "freeBytes": 11700000000,
        "totalBytes": 245000000000,
        "freeGB": 11.7,
        "usedPercent": 95
      },
      "battery": {
        "present": true,
        "percent": 15,
        "state": "discharging",
        "source": "Battery Power",
        "minutesRemaining": 40
      },
      "thermal": {
        "speedLimit": 80
      },
      "gpu": null,
      "network": {
        "defaultRoute": true,
        "interface": "en0",
        "inBps": 1500000,
        "outBps": 250000
      },
      "processes": {
        "topMemory": [
          {
            "pid": 1,
            "ppid": 0,
            "pgid": 1,
            "ageS": 5,
            "cpuS": 1,
            "pcpu": 2,
            "rssMB": 300,
            "name": "Google Chrome Helper (Renderer) with a long name",
            "cpu": 2
          }
        ],
        "topCpu": [
          {
            "pid": 2,
            "ppid": 1,
            "pgid": 2,
            "ageS": 5,
            "cpuS": 1,
            "pcpu": 50.5,
            "rssMB": 30,
            "name": "node",
            "cpu": 50.5
          }
        ],
        "heavy": {
          "node": 1,
          "cargo": 0,
          "postgres": 0,
          "chrome": 1,
          "vm": 0
        }
      },
      "leftovers": {
        "summary": "1 spinning (1.0 cores), 0 waiting loops, oldest 20m00s",
        "spinningCount": 1,
        "cores": 1,
        "loopCount": 0,
        "oldestS": 1200,
        "longLived": []
      }
    },
    "verdict": "stop",
    "reasons": [
      "battery 15% and discharging",
      "memory 20% free",
      "memory pressure warning",
      "swap 5001 MB used",
      "disk 11.7 GB free",
      "load 12.1 on 8 cores",
      "CPU speed limited to 80%",
      "note: 1 process spinning for over 10 min (headroom procs)"
    ],
    "errors": {
      "gpu": "no GPU"
    }
  },
  "latestKeys": [
    "at",
    "readings",
    "verdict",
    "reasons",
    "errors"
  ],
  "readingsRows": [
    {
      "free_gb": 11.7,
      "memory_free": 20,
      "load_per_core": 1.51,
      "verdict": "stop",
      "reasons": "battery 15% and discharging; memory 20% free; memory pressure warning; swap 5001 MB used; disk 11.7 GB free; load 12.1 on 8 cores; CPU speed limited to 80%; note: 1 process spinning for over 10 min (headroom procs)"
    }
  ],
  "memhist": [
    {
      "free_pct": 20,
      "swap_mb": 5000.5,
      "swapouts": 10,
      "pageouts": 20,
      "pressure": 2
    }
  ],
  "cached": "stop"
}
"""#

  func tempDir() throws -> String {
    let d = NSTemporaryDirectory() + "headroom-test-" + UUID().uuidString
    try mkdirp(d)
    return d
  }

  @Test("schema and migrations equal Node's") func schema() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    let tables = try db.prepare("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name").all()
    let text = try tables.map { t -> String in
      let cols = try db.prepare("PRAGMA table_info(\(t["name"]))").all().map { c in
        "\(c["name"]) \(c["type"])\(c["notnull"].truthy ? "!" : "")\(c["pk"].truthy ? "*" : "")"
      }
      return "\(t["name"]):" + cols.joined(separator: ",")
    }.joined(separator: "\n")
    #expect(text == Self.NODE_SCHEMA)
    #expect(try db.prepare("PRAGMA journal_mode").get()?["journal_mode"] == "wal")
    #expect(try db.prepare("PRAGMA busy_timeout").get()?["timeout"] == 5000)
    #expect(try db.prepare("PRAGMA synchronous").get()?["synchronous"] == 1)
    db.close()
    let again = try Store.open(dir)
    #expect(try again.prepare("SELECT COUNT(*) AS n FROM sqlite_master WHERE type = 'table'").get()?["n"] == 11)
  }

  @Test("old database gains the added columns") func migrate() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let old = try Database(path: joinPath(dir, "headroom.db"))
    try old.exec("CREATE TABLE ledger (id INTEGER PRIMARY KEY, type TEXT NOT NULL, label TEXT, project TEXT, session TEXT, cmd TEXT, forced INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL, waited_s REAL, duration_s REAL, peak_mb REAL, cpu_s REAL, disk_mb REAL, exit_code INTEGER, started_at TEXT, ended_at TEXT, signal TEXT)")
    try old.exec("INSERT INTO ledger (type, status) VALUES ('bench', 'done')")
    old.close()
    let db = try Store.open(dir)
    let cols = try db.prepare("PRAGMA table_info(ledger)").all().map { $0["name"].jsText }
    #expect(cols.contains("job_arrived_at") && cols.contains("instant_fail"))
    #expect(cols.filter { $0 == "signal" }.count == 1)
    #expect(try Store.rows(db).count == 1)
  }

  @Test("queue, sweep, record, rows, runs, estimates, reading equal Node's output") func sameAsNode() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    let T = 1800000000000.0
    let ins = "INSERT INTO jobs (id, state, type, heavy, label, project, session, cmd, priority, forced, pid, child_pid, arrived_at, started_at, heartbeat, peak_mb, cpu_s, tmp_dir, quiet_s, queue_wait_s) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
    try db.prepare(ins).run(1, "waiting", "test-suite", 1, "Run tests", "shop", "sess-abcdef-1", nil, 0, 0, 1, nil, .number(T - 5000), nil, .number(T), nil, nil, nil, nil, nil)
    try db.prepare(ins).run(2, "running", "rust-build", 1, nil, "app", nil, nil, 2, 1, 1, 1, .number(T - 90000), .number(T - 60000), .number(T), 512.5, 30.25, "/tmp/h/x", 12, 3.5)
    try db.prepare(ins).run(3, "running", "install", 0, nil, nil, "sess-2", nil, 0, 0, 2147483, 2147484, .number(T - 9000), .number(T - 8000), .number(T), 100, 1.5, "/tmp/h/y", nil, nil)
    try db.prepare(ins).run(4, "finishing", "other", 0, "x", "shop", nil, nil, 0, 0, 1, nil, .number(T - 3000), .number(T - 2000), .number(T), nil, nil, nil, nil, nil)
    var out: JSON = [:]
    out["queue"] = try Store.queue(db)
    out["swept"] = JSON(try Store.sweep(db, T + 1000))
    let job: JSON = ["id": 11, "type": "test-suite", "label": "Run tests", "project": "shop", "session": "sess-abcdef-1", "cmd": nil, "forced": true, "arrived_at": .number(T - 70000), "started_at": .number(T - 60000)]
    func with(_ j: JSON, _ patch: JSON) -> JSON { var x = j; for (k, v) in patch.entries { x[k] = v }; return x }
    out["ids"] = JSON([
      try Store.record(db, job, ["status": "done", "endedAt": .number(T), "durationS": 60, "peakMB": 900.5, "cpuS": 120, "diskMB": 42, "exitCode": 0, "diskPeakMB": 300, "diskPeakSwapMB": 100,
                                 "loadAvg": 1.2, "watchGrew": ["a": 1], "leftProcs": [["pid": 5, "name": "node"]], "measureMs": ["du": 12], "tmpAtLeast": true, "overdue": false, "signal": nil]),
      try Store.record(db, with(job, ["id": 12, "started_at": nil]), ["status": "done", "endedAt": .number(T + 1), "durationS": 30, "peakMB": 700, "cpuS": 15, "exitCode": 0, "loadAvg": 3]),
      try Store.record(db, with(job, ["id": 13, "project": "other"]), ["status": "done", "endedAt": .number(T + 2), "durationS": 90, "peakMB": 1200, "cpuS": 300, "exitCode": 0]),
      try Store.record(db, with(job, ["id": 14]), ["status": "done", "endedAt": .number(T + 3), "durationS": 10, "exitCode": 1]),
      try Store.record(db, with(job, ["id": 15]), ["status": "done", "endedAt": .number(T + 4), "durationS": 1, "exitCode": 1, "instantFail": true]),
      try Store.record(db, ["type": "cargo-x", "arrived_at": .number(T)], ["status": "done", "endedAt": .number(T + 5), "durationS": 5, "peakMB": 10, "cpuS": 1, "exitCode": 0]),
    ])
    out["rows"] = .array(try Store.rows(db))
    out["rowsWhere"] = .array(try Store.rows(db, "WHERE type = ?", ["test-suite"], 2))
    out["runs"] = try Store.runs(db, Limits.defaults)
    out["estimates"] = try Store.loadEstimates(db, Types.defaultTypes, Limits.defaults)
    out["instant"] = .array(try Store.instantFails(db, "shop", T - 1))
    out["history"] = .array(try Store.history(db, 0))
    let fake = joinPath(dir, "fake.json")
    try writeText(fake, Self.FAKE)
    var env = Env.current
    env["HEADROOM_FAKE_READING"] = fake
    var r = try Store.reading(db, Limits.defaults, fresh: true, env: env)
    r.remove("at")
    out["reading"] = r
    out["latestKeys"] = JSON(try Store.latest(db).keys)
    out["readingsRows"] = .array(try db.prepare("SELECT free_gb, memory_free, load_per_core, verdict, reasons FROM readings").all())
    out["memhist"] = .array(try db.prepare("SELECT free_pct, swap_mb, swapouts, pageouts, pressure FROM memhist").all())
    out["cached"] = try Store.reading(db, Limits.defaults, env: env)["verdict"]
    #expect(out.stringify(2) == Self.NODE_OUT)
    let last = readText(joinPath(dir, "last.txt")) ?? ""
    #expect(last.hasSuffix(" stop: battery 15% and discharging; memory 20% free; memory pressure warning; swap 5001 MB used; disk 11.7 GB free; load 12.1 on 8 cores; CPU speed limited to 80%; note: 1 process spinning for over 10 min (headroom procs)\n"))
  }

  @Test("runs: measured runs grouped by command shape too; jobs carry their shape") func runsByShape() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    let now = nowMs()
    func job(_ cmd: String?) -> JSON { ["type": "other", "project": "native", "cmd": JSON(cmd), "arrived_at": .number(now - 10000), "started_at": .number(now - 5000)] }
    for (cmd, d, code) in [("swift test --filter A", 10.0, 0.0), ("swift test", 60, 0), ("swift test --scratch-path .b", 1, 1), ("swift build", 5, 0), ("cd x", 2, 0), ("sh b.sh", 3, 1)] {
      try Store.record(db, job(cmd), ["status": "done", "endedAt": .number(now), "durationS": .number(d), "exitCode": .number(code)])
    }
    try Store.record(db, job(nil), ["status": "done", "endedAt": .number(now), "durationS": 7, "exitCode": 0])
    try Store.record(db, job("swift test"), ["status": "done", "endedAt": .number(now), "durationS": 1, "exitCode": 1, "instantFail": true])
    let p = try Store.runs(db, Limits.defaults)["other"]["projects"]["native"]
    #expect(p["n"] == 5 && p["failed"] == 2)
    #expect(p["shapes"].keys == ["swift build", "swift test"])
    #expect(p["shapes"]["swift test"]["n"] == 2 && p["shapes"]["swift test"]["failed"] == 1)
    #expect(p["shapes"]["swift test"]["ok"].array.map { $0["durationS"] } == [60, 10])
    #expect(!p["shapes"]["swift test"]["ok"][0].has("cmd"))
    var few = Limits.defaults
    few["queue"]["measuredLastRuns"] = 1
    #expect(try Store.runs(db, few)["other"]["projects"]["native"]["shapes"]["swift test"]["ok"].array.map { $0["durationS"] } == [60])
    let e = try Store.loadEstimates(db, Types.defaultTypes, Limits.defaults)
    #expect(Estimate.estimateOf(e, "other", "native", key: "zzz")["first"] == true)
    for (key, d) in [("aaa", 10.0), ("bbb", 600)] {
      var j = job("swift test"); j["cmd_key"] = .string(key)
      try Store.record(db, j, ["status": "done", "endedAt": .number(now), "durationS": .number(d), "exitCode": 0])
    }
    let keyed = try Store.loadEstimates(db, Types.defaultTypes, Limits.defaults)
    #expect(Estimate.estimateOf(keyed, "other", "native", key: "aaa")["maxS"] == .null)
    #expect(jsRound(Estimate.estimateOf(keyed, "other", "native", key: "aaa")["minutes"].jsNum * 60) == 10)
    #expect(jsRound(Estimate.estimateOf(keyed, "other", "native", key: "bbb")["minutes"].jsNum * 60) == 600)
    let ins = "INSERT INTO jobs (id, state, type, heavy, project, cmd, pid, arrived_at, heartbeat) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)"
    try db.prepare(ins).run(1, "running", "other", 0, "native", "nice -n 19 swift test --filter A", 1, .number(now), .number(now))
    try db.prepare(ins).run(2, "waiting", "other", 0, "native", nil, 1, .number(now), .number(now))
    let q = try Store.queue(db)
    #expect(q["running"][0]["shape"] == "swift test")
    #expect(!q["waiting"][0].has("shape"))
  }

  @Test("today counts runs since local midnight") func today() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    let now = nowMs()
    let job: JSON = ["type": "bench", "arrived_at": .number(now - 10000), "started_at": .number(now - 5000)]
    try Store.record(db, job, ["status": "done", "endedAt": .number(now), "durationS": 5, "exitCode": 2, "tmpState": "kept (x)", "tmpLeftMB": 12.34])
    try Store.record(db, job, ["status": "lost", "endedAt": .number(now)])
    try Store.record(db, job, ["status": "done", "endedAt": .number(now), "exitCode": 1, "instantFail": true])
    try Store.record(db, job, ["status": "done", "endedAt": .number(startOfLocalDay(now) - 1), "exitCode": 1])
    let t = try Store.today(db, now)
    #expect(t.keys == ["since", "runs", "waitedS", "queued", "failed", "failedFast", "lost", "tmpKeptMB"])
    #expect(t["since"] == .string(isoString(startOfLocalDay(now))))
    #expect(t["runs"] == 3 && t["waitedS"] == 15 && t["queued"] == 3 && t["failed"] == 1 && t["failedFast"] == 1 && t["lost"] == 1 && t["tmpKeptMB"] == 12.3)
  }

  @Test("transactions roll back on error; busy timeout gives up") func transactions() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    struct Boom: Error {}
    #expect(throws: Boom.self) {
      try db.tx { try db.prepare("INSERT INTO notes (text, created_at, expires_at) VALUES (?, ?, ?)").run("x", 1, 2); throw Boom() }
    }
    #expect(try db.prepare("SELECT COUNT(*) AS n FROM notes").get()?["n"] == 0)
    let other = try Store.open(dir, busyMs: 50)
    try db.exec("BEGIN IMMEDIATE")
    #expect(throws: SQLiteError.self) { try other.exec("BEGIN IMMEDIATE") }
    try db.exec("COMMIT")
  }

  @Test("sweep: a row is its job only while its supervisor pid has the same start time; rows without one fall back to the pid") func sweepIdentity() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    let me = Double(getpid()), start = Native.startTime(getpid())!, T = nowMs()
    let ins = "INSERT INTO jobs (id, state, type, heavy, pid, pid_start, arrived_at, started_at, heartbeat) VALUES (?, ?, 'test-suite', 1, ?, ?, ?, ?, ?)"
    try db.prepare(ins).run(1, "running", .number(me), .number(start), .number(T), .number(T), .number(T))
    try db.prepare(ins).run(2, "running", .number(me), .number(start - 5000), .number(T), .number(T), .number(T))
    try db.prepare(ins).run(3, "waiting", .number(me), .number(start + 1), .number(T), nil, .number(T))
    try db.prepare(ins).run(4, "running", .number(me), nil, .number(T), .number(T), .number(T))
    try db.prepare(ins).run(5, "finishing", 2147483, .number(start), .number(T), .number(T), .number(T))
    #expect(try Store.sweep(db, T + 1000) == [2, 3, 5])
    #expect(try db.prepare("SELECT status, job_id FROM ledger ORDER BY id").all() == [["status": "lost", "job_id": 2], ["status": "lost", "job_id": 5]])
    let q = try Store.queue(db)
    #expect(q["running"].array.map { [$0["id"], $0["orphan"]] } == [[1, false], [4, false]])
    #expect(Native.startTime(2147483) == nil)
    #expect((Native.footprint(getpid()) ?? 0) > 1_000_000)
    #expect(Native.memory()["availableMB"].jsNum > 0 && Native.memory()["compressedMB"].isNumber)
  }

  @Test("beats: the job's gap between beats is measured; a beat after it went stale does not widen it") func beats() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    let T = 1800000000000.0
    try db.prepare("INSERT INTO jobs (id, state, type, heavy, pid, arrived_at, heartbeat) VALUES (1, 'running', 'x', 1, 1, ?, ?)").run(.number(T), .number(T))
    func row() throws -> JSON { Store.asJob(try db.prepare("SELECT * FROM jobs").get()!) }
    #expect(Store.beatAge(try row(), T + 1_000_000) == nil)
    try Store.beat(db, 1, T + 2100, every: 2000)
    #expect([try row()["beatGap"], try row()["beatEvery"]] == [2100, 2000])
    try Store.beat(db, 1, T + 4000, every: 2000)
    #expect(try row()["beatGap"] == 2100)
    try Store.beat(db, 1, T + 60000, every: 2000, ", peak_mb = ?", [7])
    #expect([try row()["beatGap"], try row()["peakMB"]] == [2100, 7])
    #expect(Store.beatLimit(try row()) == 14000)
    #expect(Store.beatAge(try row(), T + 73000) == nil)
    #expect(Store.beatAge(try row(), T + 75000) == 15)
  }

  @Test("memory history: onsets mark where swapouts started rising; the floor is their p90, else 17% of memory; swapouts in the window mean swapping") func memoryFloor() throws {
    func r(_ at: Double, _ so: Double?, _ avail: Double? = nil) -> JSON { ["at": .number(at), "swapouts": JSON(so), "avail_mb": JSON(avail)] }
    #expect(Shadow.onsetMB([r(0, 10, 900), r(5000, 12)]) == 900)
    #expect(Shadow.onsetMB([r(0, 8, 950), r(5000, 10, 900), r(10000, 12)]) == .null)
    #expect(Shadow.onsetMB([r(0, 10, 950), r(5000, 10, 900), r(10000, 12)]) == 900)
    #expect(Shadow.onsetMB([r(0, 10, 900), r(200_000, 12)]) == .null)
    #expect(Shadow.onsetMB([r(0, 10, 900), r(5000, 10)]) == .null)
    #expect(Shadow.onsetMB([r(0, 10), r(5000, 12)]) == .null)
    let m: JSON = ["totalBytes": 8589934592, "availableMB": 1500, "swapouts": 12]
    let none = Shadow.withFloor(m, [], .null, 10)
    #expect([none["floorMB"], none["floorBasis"], none["swapping"]] == [1393, "17% of memory, no swap onset yet", false])
    let some = Shadow.withFloor(m, [1000, 1100, 900], 12, 10)
    #expect([some["floorMB"], some["floorBasis"], some["swapping"]] == [1100, "p90 of 3 swap onsets", false])
    #expect(Shadow.withFloor(m, [], 11, 10)["swapping"] == true)
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    let T = nowMs()
    try Store.saveMemory(db, T - 20000, ["availableMB": 1300, "swapouts": 100])
    try Store.saveMemory(db, T - 15000, ["availableMB": 1200, "swapouts": 100])
    try Store.saveMemory(db, T - 10000, ["availableMB": 1100, "swapouts": 105])
    try Store.saveMemory(db, T - 5000, ["availableMB": 1000, "swapouts": 109])
    #expect(try db.prepare("SELECT onset_mb FROM memhist ORDER BY at").all().map { $0["onset_mb"] } == [.null, .null, 1200, .null])
    let f = try Store.memoryFacts(db, ["totalBytes": 8589934592, "availableMB": 1000, "swapouts": 109], Limits.defaults, T)
    #expect([f["floorMB"], f["swapping"], f["swapWindowS"]] == [1200, true, 10])
    #expect(try Store.memoryFacts(db, ["totalBytes": 8589934592, "swapouts": 109], Limits.defaults, T + 30000)["swapping"] == false)
  }

  @Test("room counts what stayed available over the settle window: a spike alone does not admit, a steady level does") func steadyRoom() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let db = try Store.open(dir)
    let T = nowMs()
    func facts(_ before: [(Double, Double)], _ now: Double) throws -> JSON {
      try db.exec("DELETE FROM memhist")
      for (ago, mb) in before { try Store.saveMemory(db, T - ago * 1000, ["availableMB": .number(mb)]) }
      return try Store.memoryFacts(db, ["totalBytes": 8589934592, "availableMB": .number(now)], Limits.defaults, T)
    }
    let spike = try facts([(25, 800), (15, 1200), (5, 1300)], 2803)
    #expect([spike["steadyMB"], spike["steadyWindowS"], spike["availableMB"]] == [1200, 20, 2803])
    let steady = try facts([(15, 2700), (5, 2750)], 2803)
    #expect(steady["steadyMB"] == 2700)
    #expect(try facts([], 2803)["steadyMB"] == 2803)
    let running: JSON = ["id": 1, "type": "other", "heavy": false, "priority": 0, "arrivedAt": .number(T - 60000), "startedAt": .number(T - 30000), "footMB": 500]
    let waiting: JSON = ["id": 2, "type": "test-suite", "heavy": true, "priority": 0, "arrivedAt": .number(T - 1000)]
    func decide(_ m: JSON) -> JSON {
      Admit.decide(waiting: [waiting], running: [running], reading: ["memory": m, "cpu": ["cores": 8], "disk": ["freeGB": 50]], verdict: "go", limits: Limits.defaults, now: T)
    }
    #expect(decide(spike)["admit"] == [])
    #expect(decide(spike)["because"]["2"] == "stuck: needs 500 MB, room for 307 MB even after Headroom jobs end")
    #expect(decide(steady)["admit"] == [2])
    var forced = waiting
    forced["force"] = true
    #expect(Admit.decide(waiting: [forced], running: [running], reading: ["memory": spike, "cpu": ["cores": 8], "disk": ["freeGB": 50]], verdict: "go", limits: Limits.defaults, now: T)["admit"] == [2])
    db.close()
  }

  @Test("alive like process.kill(pid, 0)") func alive() {
    #expect(Store.alive(JSON(Int(getpid()))))
    #expect(Store.alive(1))
    #expect(!Store.alive(.null) && !Store.alive(0) && !Store.alive(2147483))
  }
  @Test("two opens of a brand-new database at once both succeed") func openRace() throws {
    let root = NSTemporaryDirectory() + "headroom-race-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: root) }
    for round in 0..<20 {
      let dir = "\(root)/\(round)"
      let lock = NSLock()
      var errors: [String] = []
      let ready = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
      let g = DispatchGroup()
      for _ in 0..<4 {
        g.enter()
        Thread.detachNewThread {
          ready.signal()
          go.wait()
          do {
            let db = try Store.open(dir, busyMs: 2000)
            _ = try Store.queue(db)
            db.close()
          } catch {
            lock.lock()
            errors.append("\(error)")
            lock.unlock()
          }
          g.leave()
        }
      }
      for _ in 0..<4 { ready.wait() }
      for _ in 0..<4 { go.signal() }
      g.wait()
      #expect(errors == [], "round \(round)")
    }
  }
}
