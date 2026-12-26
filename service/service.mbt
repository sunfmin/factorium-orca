///|
let submit_wait_secs : String = "10"

///|
let press_wait_ms : String = "5000"

///|
priv struct Failed {
  code : String?
  why : String
}

///|
fn orca_bin() -> String {
  match @env.get_env_vars().get("FACTORIUM_ORCA_BIN") {
    Some(bin) if bin != "" => bin
    _ => "orca"
  }
}

///|
fn json_str(v : Json?) -> String {
  match v {
    Some(String(s)) => s
    _ => ""
  }
}

///|
fn json_obj(v : Json?) -> Map[String, Json]? {
  match v {
    Some(Object(m)) => Some(m)
    _ => None
  }
}

///|
async fn call_orca(args : Array[String]) -> Result[Json, Failed] {
  let what = match args {
    [a, b, ..] => "\{a} \{b}"
    [a] => a
    [] => ""
  }
  let all = args.copy()
  all.push("--json")
  let ran = @process.run(
    orca_bin(),
    all,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  ) catch {
    err => return Err({ code: None, why: "orca \{what}: \{err}", })
  }
  let out = ran.stdout_text() catch { _ => "" }
  let err_text = ran.stderr_text() catch { _ => "" }
  let parsed = @json.parse(out) catch {
    _ =>
      return Err({
        code: None,
        why: "orca \{what}: \{err_text.trim().to_owned()}",
      })
  }
  guard parsed is Object(root) else {
    return Err({ code: None, why: "orca \{what}: non-object JSON answer", })
  }
  let ok = match root.get("ok") {
    Some(True) => true
    _ => false
  }
  if ran.exit_code != 0 || !ok {
    let err_obj = json_obj(root.get("error"))
    let code = match err_obj {
      Some(m) =>
        match m.get("code") {
          Some(String(c)) => Some(c)
          _ => None
        }
      None => None
    }
    let message = match err_obj {
      Some(m) =>
        match m.get("message") {
          Some(String(msg)) => msg
          _ => "failed"
        }
      None => "failed"
    }
    return Err({ code, why: "orca \{what}: \{message}", })
  }
  Ok(root.get("result").unwrap_or(Json::null()))
}

///|
async fn settle(terminal : String, ms : String) -> Result[Unit, Failed] {
  match
    call_orca([
      "terminal", "wait", "--terminal", terminal, "--for", "tui-idle", "--timeout-ms",
      ms,
    ]) {
    Ok(_) => Ok(())
    Err(f) => Err(f)
  }
}

///|
async fn pressed(terminal : String) -> Result[Unit, Failed] {
  match settle(terminal, press_wait_ms) {
    Err(f) if f.code == Some("timeout") => Ok(())
    other => other
  }
}

///|
async fn clear_worktree(path : String) -> Result[Unit, Failed] {
  let sel = "path:\{path}"
  match call_orca(["terminal", "close", "--worktree", sel, "--all"]) {
    Err(f) if f.code == Some("selector_not_found") => Ok(())
    Ok(_) => Ok(())
    Err(f) => Err(f)
  }
}

///|
async fn handle_doctor() -> @core.Answer {
  let findings : Array[@core.Finding] = []
  let bin = orca_bin()
  let ran = @process.run(
    bin,
    ["--version"],
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  ) catch {
    err => {
      findings.push({
        finding: "`\{bin}` could not be run: \{err}",
        fix: "install Orca and ensure `orca` is on PATH",
      })
      return @core.Answer::Doctor(findings=FixedArray::from_array(findings))
    }
  }
  if ran.exit_code != 0 {
    let err_text = ran.stderr_text() catch { _ => "" }
    findings.push({
      finding: "`\{bin} --version` exited \{ran.exit_code}: \{err_text.trim().to_owned()}",
      fix: "verify your Orca installation",
    })
  }
  @core.Answer::Doctor(findings=FixedArray::from_array(findings))
}

///|
async fn handle_worktree_create(
  repo : String,
  name : String,
  branch : String,
  rev : String,
  comment : String,
) -> @core.Answer {
  let repo_sel = "path:\{repo}"
  match call_orca(["repo", "show", "--repo", repo_sel]) {
    Ok(_) => ()
    Err(_) =>
      match call_orca(["repo", "add", "--path", repo]) {
        Ok(_) => ()
        Err(f) => return @core.Answer::backend(f.why)
      }
  }
  let made = match
    call_orca([
      "worktree", "create", "--repo", repo_sel, "--name", name, "--branch", branch,
      "--base-branch", rev, "--no-parent", "--setup", "skip", "--comment", comment,
    ]) {
    Ok(v) => v
    Err(f) => return @core.Answer::backend(f.why)
  }
  let wt_path = match json_obj(Some(made)) {
    Some(m) =>
      match json_obj(m.get("worktree")) {
        Some(w) => json_str(w.get("path"))
        None => ""
      }
    None => ""
  }
  let exists = if wt_path != "" {
    @fs.exists(wt_path) catch {
      _ => false
    }
  } else {
    false
  }
  if wt_path == "" || !exists {
    return @core.Answer::backend(
      "orca worktree create returned no usable path: \{made.stringify()}",
    )
  }
  let _ = clear_worktree(wt_path)
  @core.Answer::WorktreeCreated(path=wt_path)
}

///|
async fn handle_worktree_list() -> @core.Answer {
  let listed = match call_orca(["worktree", "list", "--limit", "10000"]) {
    Ok(v) => v
    Err(f) => return @core.Answer::backend(f.why)
  }
  guard listed is Object(m) && m.get("worktrees") is Some(Array(rows)) else {
    return @core.Answer::backend(
      "orca worktree list gave no rows: \{listed.stringify()}",
    )
  }
  if m.get("truncated") is Some(True) {
    let total = match m.get("totalCount") {
      Some(v) => v.stringify()
      None => "?"
    }
    return @core.Answer::backend(
      "orca worktree list left rows out: \{rows.length()} of \{total}",
    )
  }
  let out : Array[@core.WorktreeEntry] = []
  for row in rows {
    match json_obj(Some(row)) {
      Some(w) => {
        let path = json_str(w.get("path"))
        let id = json_str(w.get("id"))
        let identity = if id != "" { id } else { path }
        out.push({
          identity,
          path,
          name: json_str(w.get("displayName")),
          comment: json_str(w.get("comment")),
        })
      }
      None => ()
    }
  }
  @core.Answer::Worktrees(worktrees=FixedArray::from_array(out))
}

///|
async fn handle_worktree_set(
  path : String,
  name : String?,
  comment : String?,
) -> @core.Answer {
  let sel = "path:\{path}"
  if name is None && comment is None {
    return @core.Answer::usage(
      "worktree set requires at least one of --name or --comment",
    )
  }
  if name is Some(display) {
    match
      call_orca([
        "worktree", "set", "--worktree", sel, "--display-name", display,
      ]) {
      Ok(_) => ()
      Err(f) => return @core.Answer::backend(f.why)
    }
  }
  if comment is Some(text) {
    match call_orca(["worktree", "set", "--worktree", sel, "--comment", text]) {
      Ok(_) => ()
      Err(f) => return @core.Answer::backend(f.why)
    }
  }
  @core.Answer::Ok
}

///|
/// The files `git status --porcelain` names in the worktree at `path`; none
/// when `path` is an identity or already gone, so a remove that finishes a
/// removal goes on.
async fn uncommitted(path : String) -> Result[Array[String], String] {
  guard path.has_prefix("/") && (@fs.exists(path) catch { _ => false }) else {
    Ok([])
  }
  let ran = @process.run(
    "git",
    ["-C", path, "status", "--porcelain"],
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  ) catch {
    err => return Err("git status \{path}: \{err}")
  }
  guard ran.exit_code == 0 else {
    Err(
      "git status \{path} exited \{ran.exit_code}: \{(ran.stderr_text() catch { _ => "" }).trim()}; pass `--force` to remove it unread",
    )
  }
  Ok(
    (ran.stdout_text() catch { _ => "" })
    .split("\n")
    .filter(line => line.length() > 3)
    .map(line => line[3:].to_owned())
    .collect(),
  )
}

///|
async fn handle_worktree_remove(path : String, force~ : Bool) -> @core.Answer {
  if !force {
    match uncommitted(path) {
      Ok([]) => ()
      Ok(files) => return @core.Answer::dirty(path, files)
      Err(e) => return @core.Answer::backend(e)
    }
  }
  let by_path = path.has_prefix("/")
  let sel = if by_path { "path:\{path}" } else { path }
  match call_orca(["worktree", "rm", "--worktree", sel, "--force"]) {
    Ok(_) => @core.Answer::Ok
    Err(f) =>
      if by_path {
        let exists = @fs.exists(path) catch { _ => false }
        if !exists {
          @core.Answer::Ok
        } else {
          @core.Answer::backend(f.why)
        }
      } else {
        @core.Answer::backend(f.why)
      }
  }
}

///|
async fn handle_terminal_open(
  dir : String,
  title : String,
  command : String,
) -> @core.Answer {
  let path_sel = "path:\{dir}"
  let first = call_orca([
    "terminal", "create", "--worktree", path_sel, "--title", title, "--command",
    command,
  ])
  let made = match first {
    Ok(v) => v
    Err(f) if f.code == Some("selector_not_found") => {
      let repo = match call_orca(["repo", "add", "--path", dir]) {
        Ok(v) => v
        Err(e) => return @core.Answer::backend(e.why)
      }
      let id = match json_obj(Some(repo)) {
        Some(m) =>
          match json_obj(m.get("repo")) {
            Some(r) => json_str(r.get("id"))
            None => ""
          }
        None => ""
      }
      if id == "" {
        return @core.Answer::backend("orca repo add gave no id")
      }
      let id_sel = "id:\{id}::\{dir}"
      let mut tries = 0
      let mut result : Result[Json, Failed] = Err(f)
      while tries <= 5 {
        result = call_orca([
          "terminal", "create", "--worktree", id_sel, "--title", title, "--command",
          command,
        ])
        match result {
          Err(e) if e.code == Some("selector_not_found") && tries < 5 => {
            tries += 1
            @async.sleep(1000)
          }
          _ => break
        }
      }
      match result {
        Ok(v) => v
        Err(e) => return @core.Answer::backend(e.why)
      }
    }
    Err(f) => return @core.Answer::backend(f.why)
  }
  let handle = match json_obj(Some(made)) {
    Some(m) =>
      match json_obj(m.get("terminal")) {
        Some(t) => json_str(t.get("handle"))
        None => ""
      }
    None => ""
  }
  if handle == "" {
    return @core.Answer::backend("orca gave no terminal handle")
  }
  @core.Answer::TerminalOpened(handle~)
}

///|
async fn handle_terminal_deliver(
  handle : String,
  text : String,
  interrupt : String?,
) -> @core.Answer {
  if interrupt is Some(key) {
    match call_orca(["terminal", "send", "--terminal", handle, "--text", key]) {
      Ok(_) => ()
      Err(f) => return @core.Answer::backend(f.why)
    }
    match pressed(handle) {
      Ok(_) => ()
      Err(f) =>
        return @core.Answer::backend(
          "\{f.why}; its running turn was stopped first",
        )
    }
  }
  let sent = match
    call_orca([
      "terminal", "send", "--terminal", handle, "--text", text, "--enter", "--wait-submit",
      submit_wait_secs,
    ]) {
    Ok(v) => v
    Err(f) => {
      let why = match interrupt {
        Some(_) => "\{f.why}; its running turn was stopped first"
        None => f.why
      }
      return @core.Answer::backend(why)
    }
  }
  let mut started = false
  match json_obj(Some(sent)) {
    Some(m) =>
      match json_obj(m.get("send")) {
        Some(s) =>
          match json_obj(s.get("prompt")) {
            Some(p) =>
              match p.get("stages") {
                Some(Array(stages)) =>
                  for stage in stages {
                    if stage is String("turn_started") {
                      started = true
                    }
                  }
                _ => ()
              }
            None => ()
          }
        None => ()
      }
    None => ()
  }
  let delivery = if started { "submitted" } else { "queued" }
  @core.Answer::Delivered(delivery~)
}

///|
async fn handle_terminal_screen(handle : String, lines : Int32) -> @core.Answer {
  let read = match
    call_orca([
      "terminal",
      "read",
      "--terminal",
      handle,
      "--screen",
      "--limit",
      lines.to_string(),
    ]) {
    Ok(v) => v
    Err(f) if f.code == Some("terminal_handle_stale") =>
      return @core.Answer::ScreenExited
    Err(f) => return @core.Answer::backend(f.why)
  }
  guard json_obj(Some(read)) is Some(m) &&
    json_obj(m.get("terminal")) is Some(t) else {
    return @core.Answer::backend(
      "orca terminal read gave no terminal: \{read.stringify()}",
    )
  }
  if t.get("status") is Some(String("exited")) {
    return @core.Answer::ScreenExited
  }
  guard t.get("tail") is Some(Array(rows)) else {
    return @core.Answer::backend(
      "orca terminal read gave no rows: \{read.stringify()}",
    )
  }
  let out : Array[String] = []
  for row in rows {
    out.push(json_str(Some(row)))
  }
  @core.Answer::ScreenRunning(lines=FixedArray::from_array(out))
}

///|
async fn handle_terminal_list() -> @core.Answer {
  let listed = match call_orca(["terminal", "list"]) {
    Ok(v) => v
    Err(f) => return @core.Answer::backend(f.why)
  }
  guard json_obj(Some(listed)) is Some(m) &&
    m.get("terminals") is Some(Array(rows)) else {
    return @core.Answer::backend(
      "orca terminal list gave no rows: \{listed.stringify()}",
    )
  }
  let out : Array[@core.TerminalEntry] = []
  for row in rows {
    match json_obj(Some(row)) {
      Some(t) =>
        out.push({
          handle: json_str(t.get("handle")),
          title: json_str(t.get("title")),
        })
      None => ()
    }
  }
  @core.Answer::Terminals(terminals=FixedArray::from_array(out))
}

///|
/// A new, empty directory under `$TMPDIR`, `/tmp` where it is unset. Not
/// `@fs.tmpdir`'s, which is `/tmp`'s whatever `$TMPDIR` says: a caller could
/// not see what a run left without listing all that every program put there.
async fn run_dir() -> String {
  let base = @env.get_env_var("TMPDIR").unwrap_or("/tmp")
  let made = @process.run(
    "/usr/bin/mktemp",
    ["-d", "\{base}/factorium-orca.run-XXXXXXXX"],
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  guard made.exit_code == 0 else {
    fail("no directory for its output: \{made.stderr_text().trim()}")
  }
  made.stdout_text().trim_end(chars="\n").to_owned()
}

///|
/// Runs `command` under `/bin/sh` in `dir`, its stdout and stderr together
/// into a file of a fresh temporary directory. The answer's output is that
/// file read once the shell has exited, or once `timeout` seconds have passed
/// and it was told to stop: a write the shell made before then is already in
/// the file, so the output is a settled state, not a race of a pipe's reader
/// against the deadline (read from a pipe, `echo before; sleep 10` with a
/// 1s or 3s timeout now and then answered without `before`). What a
/// background child writes after that moment is not in it.
async fn handle_terminal_run(
  dir : String,
  command : String,
  timeout : Int32,
) -> @core.Answer {
  let timeout_ms = if timeout > 2147483 { 2147483647 } else { timeout * 1000 }
  let mut waited : Int32? = None
  let mut output = b""
  let scratch = run_dir() catch {
    err => return @core.Answer::backend("terminal run: \{err}")
  }
  defer (@fs.remove(scratch, recursive=true, allow_missing=true) catch {
    _ => ()
  })
  let out_file = "\{scratch}/output"
  @async.with_task_group(group => {
    let child = @process.spawn(
      group,
      "/bin/sh",
      ["-c", command],
      cwd=dir,
      stdin=Empty,
      stdout=ToFile(out_file),
      stderr=DuplicateStdout,
      cancel_handler=@process.graceful_cancel(timeout=2000),
      accepted_exit_code=_ => true,
    )
    waited = @async.with_timeout_opt(timeout_ms, () => child.wait())
    if waited is None {
      child.cancel()
      ignore(child.wait() catch { _ => 0 })
    }
    output = @fs.read_binary(out_file)
  }) catch {
    err => return @core.Answer::backend("terminal run: \{err}")
  }
  @core.Answer::TerminalRan(
    exit_code=waited.filter(code => code >= 0),
    timed_out=waited is None,
    output=@utf8.decode_lossy(output),
  )
}

///|
/// Answers every command: the one function the binary carries a `Request` to.
pub async fn handle(request : @core.Request) -> @core.Answer {
  match request {
    Doctor => handle_doctor()
    WorktreeCreate(repo~, name~, branch~, rev~, comment~) =>
      handle_worktree_create(repo, name, branch, rev, comment)
    WorktreeList => handle_worktree_list()
    WorktreeSet(path~, name~, comment~) =>
      handle_worktree_set(path, name, comment)
    WorktreeRemove(path~, force~) => handle_worktree_remove(path, force~)
    WorktreeClear(path~) =>
      match clear_worktree(path) {
        Ok(_) => @core.Answer::Ok
        Err(f) => @core.Answer::backend(f.why)
      }
    TerminalOpen(dir~, title~, command~, group=_) =>
      handle_terminal_open(dir, title, command)
    TerminalRun(dir~, title=_, command~, group=_, timeout~) =>
      handle_terminal_run(dir, command, timeout)
    TerminalReady(handle~, timeout~) =>
      match settle(handle, (timeout * 1000).to_string()) {
        Ok(_) => @core.Answer::Ok
        Err(f) => @core.Answer::backend(f.why)
      }
    TerminalSend(handle~, text~) =>
      match
        call_orca([
          "terminal", "send", "--terminal", handle, "--text", text, "--enter",
        ]) {
        Ok(_) => @core.Answer::Ok
        Err(f) => @core.Answer::backend(f.why)
      }
    TerminalPress(handle~, key~) =>
      match
        call_orca(["terminal", "send", "--terminal", handle, "--text", key]) {
        Err(f) => @core.Answer::backend(f.why)
        Ok(_) =>
          match pressed(handle) {
            Ok(_) => @core.Answer::Ok
            Err(f) => @core.Answer::backend(f.why)
          }
      }
    TerminalDeliver(handle~, text~, interrupt~) =>
      handle_terminal_deliver(handle, text, interrupt)
    TerminalScreen(handle~, lines~) => handle_terminal_screen(handle, lines)
    TerminalList => handle_terminal_list()
    TerminalClose(handle~) =>
      match call_orca(["terminal", "close", "--terminal", handle]) {
        Ok(_) => @core.Answer::Ok
        Err(f) => @core.Answer::backend(f.why)
      }
  }
}
