///|
/// Cached path of the built native binary and the lock guarding its build, so
/// concurrent async tests run `moon build` once per test process instead of
/// racing ten builds at once.
let cached_binary : Ref[String?] = { val: None, }

///|
let binary_lock : @async.Semaphore = @async.Semaphore(1)

///|
/// The binary built for native: the path of its executable.
async fn binary() -> String {
  match cached_binary.val {
    Some(path) => path
    None => {
      binary_lock.acquire()
      defer binary_lock.release()
      match cached_binary.val {
        Some(path) => path
        None => {
          let built = @process.run(
            "moon",
            ["build", "--target", "native", "cmd/main"],
            stdout=Collect,
            stderr=Collect,
          )
          let path = built
            .stdout_text()
            .split("\n")
            .filter_map(line => {
              let line = line.trim()
              if line.has_suffix("main.exe") {
                line.split(" ").to_array().last().map(path => path.to_owned())
              } else {
                None
              }
            })
          guard path.next() is Some(path) else {
            fail("`moon build` named no main.exe: \{built.stdout_text()}")
          }
          cached_binary.val = Some(path)
          path
        }
      }
    }
  }
}

///|
/// What the real binary answers `args`: its exit code, stdout and stderr.
/// Its `TMPDIR` is a directory of this run's own, removed after, and one it
/// left anything in fails here (for instance under a mutant that breaks
/// `handle_terminal_run`'s cleanup). Never a listing of `/tmp`, which every
/// program shares: with 490,000 entries there one took 17 s.
async fn run(
  args : Array[String],
  exe? : String,
  extra_env~ : Map[String, String] = {},
) -> (Int32, String, String) {
  let exe = match exe {
    Some(exe) => exe
    None => binary()
  }
  @scratch.with_dir("tmp", async fn(tmp) {
    let mut exit_code : Int32 = 0
    let mut out = ""
    let mut err = ""
    @async.with_task_group(group => {
      let child = @process.spawn(
        group,
        exe,
        args,
        extra_env={ "TMPDIR": tmp }.merge(extra_env),
        stdin=Empty,
        stdout=Collect,
        stderr=Collect,
        accepted_exit_code=_ => true,
      )
      let out_task = group.spawn(() => {
        defer child.stdout.close()
        child.stdout.text.read_all()
      })
      let err_task = group.spawn(() => {
        defer child.stderr.close()
        child.stderr.text.read_all()
      })
      exit_code = child.wait()
      out = out_task.wait()
      err = err_task.wait()
    })
    assert_eq(@fs.readdir(tmp), [])
    (exit_code, out, err)
  })
}

///|
/// Makes `dir` an empty git repository, as a worktree with nothing
/// uncommitted.
async fn git_init(dir : String) -> Unit {
  let _ = @process.run(
    "git",
    ["init", "-q", dir],
    stdout=Collect,
    stderr=Collect,
  )
}

///|
/// Runs `body` with an executable fake `orca` script in a scratch directory
/// removed when `body` returns, raises or is cancelled, passing
/// `(dir, script_path, wt_dir)`.
async fn[T] with_fake_orca(
  tag : String,
  body : async (String, String, String) -> T,
) -> T {
  @scratch.with_dir("test-\{tag}", async fn(dir) {
    let wt = "\{dir}/wt-1"
    @fs.mkdir(wt, recursive=true, allow_existing=true)
    git_init(wt)
    let script = "\{dir}/fake-orca.sh"
    let fake_script =
      $|#!/bin/sh
      $|case "$1 $2" in
      $|  "--version "*)
      $|    echo "orca 1.0.0-fake"
      $|    exit 0
      $|    ;;
      $|  "repo show")
      $|    echo '{"ok":true,"result":{"repo":{"id":"r1"}}}'
      $|    ;;
      $|  "worktree create")
      $|    echo '{"ok":true,"result":{"worktree":{"path":"\{wt}"}}}'
      $|    ;;
      $|  "worktree list")
      $|    echo '{"ok":true,"result":{"worktrees":[{"id":"r1::\{wt}","path":"\{wt}","displayName":"web#1","comment":"test"},{"path":"\{dir}/wt-no-id","displayName":"web#2","comment":"fallback"}],"truncated":false,"totalCount":2}}'
      $|    ;;
      $|  "worktree set")
      $|    echo '{"ok":true,"result":{}}'
      $|    ;;
      $|  "worktree rm")
      $|    echo "$*" >> "\{dir}/rm.log"
      $|    case "$*" in
      $|      *fail-id*|*missing-path*|*fail-existing*)
      $|        echo '{"ok":false,"error":{"code":"selector_not_found","message":"not found"}}'
      $|        exit 1
      $|        ;;
      $|      *)
      $|        echo '{"ok":true,"result":{}}'
      $|        ;;
      $|    esac
      $|    ;;
      $|  "terminal create")
      $|    echo '{"ok":true,"result":{"terminal":{"handle":"term-1"}}}'
      $|    ;;
      $|  "terminal wait")
      $|    echo '{"ok":true,"result":{}}'
      $|    ;;
      $|  "terminal send")
      $|    echo '{"ok":true,"result":{"send":{"prompt":{"stages":["turn_started"]}}}}'
      $|    ;;
      $|  "terminal read")
      $|    case "$*" in
      $|      *stale*)
      $|        echo '{"ok":false,"error":{"code":"terminal_handle_stale","message":"stale"}}'
      $|        exit 1
      $|        ;;
      $|      *exited*)
      $|        echo '{"ok":true,"result":{"terminal":{"status":"exited","tail":[]}}}'
      $|        ;;
      $|      *)
      $|        echo '{"ok":true,"result":{"terminal":{"status":"running","tail":["line1","line2"]}}}'
      $|        ;;
      $|    esac
      $|    ;;
      $|  "terminal list")
      $|    echo '{"ok":true,"result":{"terminals":[{"handle":"term-1","title":"web#1"}]}}'
      $|    ;;
      $|  "terminal close")
      $|    echo '{"ok":true,"result":{}}'
      $|    ;;
      $|  *)
      $|    echo '{"ok":false,"error":{"code":"unknown","message":"unexpected"}}'
      $|    exit 1
      $|    ;;
      $|esac
      $|
    @fs.write_text(
      script,
      fake_script,
      create_mode=CreateOrTruncate,
      permission=0o755,
    )
    body(dir, script, wt)
  })
}

///|
async test "doctor answers empty findings when orca runs, exit 0" {
  with_fake_orca("doctor", async fn(_, script, _) {
    let (code, out, err) = run(["doctor"], extra_env={
      "FACTORIUM_ORCA_BIN": script,
    })
    assert_eq((code, err), (0, ""))
    assert_eq(@json.parse(out), { "findings": [] })
  })
}

///|
async test "worktree and terminal commands round-trip against fake orca" {
  let exe = binary()
  with_fake_orca("full", async fn(dir, script, wt) {
    let env = { "FACTORIUM_ORCA_BIN": script }

    let (c1, o1, _) = run(
      [
        "worktree", "create", "--repo", dir, "--name", "web#1", "--branch", "b1",
        "--rev", "HEAD", "--comment", "test",
      ],
      exe~,
      extra_env=env,
    )
    assert_eq(c1, 0)
    assert_eq(@json.parse(o1), { "path": ToJson::to_json(wt) })

    let (c2, o2, _) = run(["worktree", "list"], exe~, extra_env=env)
    assert_eq(c2, 0)
    assert_eq(@json.parse(o2), {
      "worktrees": [
        {
          "identity": ToJson::to_json("r1::\{wt}"),
          "path": ToJson::to_json(wt),
          "name": "web#1",
          "comment": "test",
        },
        {
          "identity": ToJson::to_json("\{dir}/wt-no-id"),
          "path": ToJson::to_json("\{dir}/wt-no-id"),
          "name": "web#2",
          "comment": "fallback",
        },
      ],
    })

    let (c3, o3, _) = run(
      ["worktree", "set", "--path", wt, "--name", "web#2", "--comment", "upd"],
      exe~,
      extra_env=env,
    )
    assert_eq(c3, 0)
    assert_eq(@json.parse(o3), { "ok": true })

    let (c4, o4, _) = run(
      ["worktree", "clear", "--path", wt],
      exe~,
      extra_env=env,
    )
    assert_eq(c4, 0)
    assert_eq(@json.parse(o4), { "ok": true })

    let (c5, o5, _) = run(
      [
        "terminal", "open", "--dir", wt, "--title", "web#1", "--command", "claude",
        "--group", "factorium:web",
      ],
      exe~,
      extra_env=env,
    )
    assert_eq(c5, 0)
    assert_eq(@json.parse(o5), { "handle": "term-1" })

    let (c6, o6, _) = run(
      ["terminal", "ready", "--handle", "term-1"],
      exe~,
      extra_env=env,
    )
    assert_eq(c6, 0)
    assert_eq(@json.parse(o6), { "ok": true })

    let (c7, o7, _) = run(
      ["terminal", "send", "--handle", "term-1", "--text", "hi"],
      exe~,
      extra_env=env,
    )
    assert_eq(c7, 0)
    assert_eq(@json.parse(o7), { "ok": true })

    let (c8, o8, _) = run(
      ["terminal", "press", "--handle", "term-1", "--key", "\u{03}"],
      exe~,
      extra_env=env,
    )
    assert_eq(c8, 0)
    assert_eq(@json.parse(o8), { "ok": true })

    let (c9, o9, _) = run(
      ["terminal", "deliver", "--handle", "term-1", "--text", "go"],
      exe~,
      extra_env=env,
    )
    assert_eq(c9, 0)
    assert_eq(@json.parse(o9), { "delivery": "submitted" })

    let (c10, o10, _) = run(
      ["terminal", "screen", "--handle", "term-1"],
      exe~,
      extra_env=env,
    )
    assert_eq(c10, 0)
    assert_eq(@json.parse(o10), {
      "status": "running",
      "lines": ["line1", "line2"],
    })

    let (c11, o11, _) = run(
      ["terminal", "screen", "--handle", "stale-1"],
      exe~,
      extra_env=env,
    )
    assert_eq(c11, 0)
    assert_eq(@json.parse(o11), { "status": "exited" })

    let (c12, o12, _) = run(["terminal", "list"], exe~, extra_env=env)
    assert_eq(c12, 0)
    assert_eq(@json.parse(o12), {
      "terminals": [{ "handle": "term-1", "title": "web#1" }],
    })

    let (c13, o13, _) = run(
      ["terminal", "close", "--handle", "term-1"],
      exe~,
      extra_env=env,
    )
    assert_eq(c13, 0)
    assert_eq(@json.parse(o13), { "ok": true })

    let (c14, o14, _) = run(
      ["worktree", "remove", "--path", wt],
      exe~,
      extra_env=env,
    )
    assert_eq(c14, 0)
    assert_eq(@json.parse(o14), { "ok": true })
    let rm_log = @fs.read_text("\{dir}/rm.log")
    assert_eq(rm_log, "worktree rm --worktree path:\{wt} --force --json\n")
  })
}

///|
async test "worktree list returns identity and worktree remove removes by identity" {
  let exe = binary()
  with_fake_orca("identity", async fn(dir, script, wt) {
    let env = { "FACTORIUM_ORCA_BIN": script }
    let identity = "r1::\{wt}"

    let (c1, o1, _) = run(["worktree", "list"], exe~, extra_env=env)
    assert_eq(c1, 0)
    let listed : @core.Answer = @json.from_json(@json.parse(o1))
    assert_eq(
      listed,
      Worktrees(worktrees=[
        { identity, path: wt, name: "web#1", comment: "test", },
        {
          identity: "\{dir}/wt-no-id",
          path: "\{dir}/wt-no-id",
          name: "web#2",
          comment: "fallback",
        },
      ]),
    )

    let (c2, o2, _) = run(
      ["worktree", "remove", "--path", identity],
      exe~,
      extra_env=env,
    )
    assert_eq(c2, 0)
    assert_eq(@json.parse(o2), { "ok": true })

    let (c3, o3, _) = run(
      ["worktree", "remove", "--path", "fail-id"],
      exe~,
      extra_env=env,
    )
    assert_eq(c3, 1)
    let refused : @core.Answer = @json.from_json(@json.parse(o3))
    guard refused is Refused(faults~, ..) &&
      faults.length() == 1 &&
      faults[0].code == Backend else {
      fail("expected backend refusal when removing by identity fails: \{o3}")
    }

    let (c4, o4, _) = run(
      ["worktree", "remove", "--path", "\{dir}/missing-path"],
      exe~,
      extra_env=env,
    )
    assert_eq(c4, 0)
    assert_eq(@json.parse(o4), { "ok": true })

    let existing_fail = "\{dir}/fail-existing"
    @fs.mkdir(existing_fail, recursive=true, allow_existing=true)
    git_init(existing_fail)
    let (c5, o5, _) = run(
      ["worktree", "remove", "--path", existing_fail],
      exe~,
      extra_env=env,
    )
    assert_eq(c5, 1)
    let refused_existing : @core.Answer = @json.from_json(@json.parse(o5))
    guard refused_existing is Refused(faults~, ..) &&
      faults.length() == 1 &&
      faults[0].code == Backend else {
      fail("expected backend refusal when existing path fails to remove: \{o5}")
    }

    let unstatable_path = "\{script}/missing-path"
    let (c6, o6, _) = run(
      ["worktree", "remove", "--path", unstatable_path],
      exe~,
      extra_env=env,
    )
    assert_eq(c6, 0)
    assert_eq(@json.parse(o6), { "ok": true })

    let rm_log = @fs.read_text("\{dir}/rm.log")
    assert_eq(
      rm_log,
      "worktree rm --worktree \{identity} --force --json\n" +
      "worktree rm --worktree fail-id --force --json\n" +
      "worktree rm --worktree path:\{dir}/missing-path --force --json\n" +
      "worktree rm --worktree path:\{existing_fail} --force --json\n" +
      "worktree rm --worktree path:\{unstatable_path} --force --json\n",
    )
  })
}

///|
async test "--version names the binary and its stamped version" {
  let (code, out, err) = run(["--version"])
  assert_eq((code, err), (0, ""))
  assert_true(out.has_prefix("\{@core.binary} 0.1.0"), msg=out)
}

///|
async test "--help answers the manual's index" {
  let (code, out, err) = run(["--help"])
  assert_eq((code, err), (0, ""))
  assert_eq(out, manual().index())
}

///|
async test "a command there is not is refused: usage, exit 2" {
  let (code, out, err) = run(["nosuch"])
  assert_eq((code, err), (2, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Refused(faults~, ..) && faults.length() == 1 else {
    fail("not one fault: \{out}")
  }
  assert_eq(faults[0].code, Usage)
  assert_eq(
    faults[0].fix,
    "run `\{@core.binary} --help`, then the command with what it takes",
  )
}

///|
async test "terminal run captures combined output, working directory, and exit code" {
  let exe = binary()
  let (c1, o1, e1) = run(
    [
      "terminal", "run", "--dir", "/tmp", "--title", "test", "--command", "echo hi",
    ],
    exe~,
  )
  assert_eq((c1, e1), (0, ""))
  assert_eq(o1, "{\"exit_code\":0,\"timed_out\":false,\"output\":\"hi\\n\"}\n")

  @scratch.with_dir("run", async fn(dir) {
    let (c2, o2, e2) = run(
      [
        "terminal", "run", "--dir", dir, "--title", "landing", "--group", "factorium:orca",
        "--command", "pwd; echo out; echo err >&2; exit 7",
      ],
      exe~,
    )
    assert_eq((c2, e2), (0, ""))
    let answer : @core.Answer = @json.from_json(@json.parse(o2))
    guard answer is TerminalRan(exit_code=Some(7), timed_out=false, output~) else {
      fail("unexpected answer: \{o2}")
    }
    assert_true(output.contains(dir), msg=output)
    assert_true(output.contains("out\n"), msg=output)
    assert_true(output.contains("err\n"), msg=output)
  })
}

///|
async test "terminal run enforces timeout and validates options" {
  let exe = binary()
  // The shell touches `marker` only after `echo` has written: a marker there
  // once the answer is in proves the write came before the shell was stopped,
  // so it must be in the output, however the deadline fell.
  @scratch.with_dir("run-timeout", dir => {
    let marker = "\{dir}/echoed"
    let after = "\{dir}/after"
    let (c1, o1, e1) = run(
      [
        "terminal",
        "run",
        "--dir",
        dir,
        "--title",
        "slow",
        "--command",
        "echo before; touch \{marker}; sleep 10; touch \{after}",
        "--timeout",
        "1",
      ],
      exe~,
    )
    assert_eq((c1, e1), (0, ""))
    let answer : @core.Answer = @json.from_json(@json.parse(o1))
    guard answer is TerminalRan(exit_code=None, timed_out=true, output~) else {
      fail("unexpected timeout answer: \{o1}")
    }
    assert_false(@fs.exists(after))
    if @fs.exists(marker) {
      assert_eq(output, "before\n")
    } else {
      assert_true(output == "" || output == "before\n", msg=output)
    }
  })

  let (c2, o2, e2) = run(
    [
      "terminal", "run", "--dir", "/tmp", "--title", "bad", "--command", "echo hi",
      "--timeout", "0",
    ],
    exe~,
  )
  assert_eq((c2, e2), (2, ""))
  let refused : @core.Answer = @json.from_json(@json.parse(o2))
  guard refused is Refused(faults~, ..) && faults.length() == 1 else {
    fail("expected usage refusal: \{o2}")
  }
  assert_eq(faults[0].code, Usage)
}

///|
async test "terminal run keeps its output under TMPDIR, and names one that is not there" {
  let (code, out, err) = run(
    [
      "terminal", "run", "--dir", "/tmp", "--title", "test", "--command", "echo hi",
    ],
    extra_env={ "TMPDIR": "/no-such-tmpdir" },
  )
  assert_eq((code, err), (1, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Refused(faults~, ..) && faults.length() == 1 else {
    fail("expected a backend refusal: \{out}")
  }
  assert_true(faults[0].message.contains("/no-such-tmpdir"), msg=out)
}

///|
test "the manual is whole" {
  @help.check(manual())
}

///|
async test "worktree remove refuses uncommitted changes, naming them; --force removes" {
  let exe = binary()
  with_fake_orca("dirty", async fn(dir, script, wt) {
    let env = { "FACTORIUM_ORCA_BIN": script }
    @fs.write_text("\{wt}/new.txt", "new\n", create_mode=CreateOrTruncate)

    // 1. Refused while it holds an untracked file: named, the tree kept, orca not asked.
    let (c1, o1, e1) = run(
      ["worktree", "remove", "--path", wt],
      exe~,
      extra_env=env,
    )
    assert_eq((c1, e1), (3, ""))
    let refused : @core.Answer = @json.from_json(@json.parse(o1))
    guard refused is Refused(faults~, ..) && faults.length() == 1 else {
      fail("expected Refused, got \{o1}")
    }
    assert_eq(faults[0].code, Dirty)
    assert_true(faults[0].message.contains("new.txt"), msg=o1)
    assert_true(faults[0].fix.contains("--force"), msg=o1)
    assert_true(@fs.exists("\{wt}/new.txt"))
    assert_false(@fs.exists("\{dir}/rm.log"))

    // 2. `--force` removes it anyway.
    let (c2, o2, e2) = run(
      ["worktree", "remove", "--path", wt, "--force"],
      exe~,
      extra_env=env,
    )
    assert_eq((c2, e2), (0, ""))
    assert_eq(@json.parse(o2), { "ok": true })
    assert_eq(
      @fs.read_text("\{dir}/rm.log"),
      "worktree rm --worktree path:\{wt} --force --json\n",
    )
  })
}

///|
async test "worktree remove --help names --force" {
  let (code, out, _) = run(["worktree", "remove", "--help"])
  assert_eq(code, 0)
  assert_true(out.contains("--force"), msg=out)
}
