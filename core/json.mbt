///|
/// `{"command": "..."}`: the command's name in snake case under `command`,
/// its fields beside it.
pub impl ToJson for Request with fn to_json(self) {
  match self {
    Doctor => { "command": "doctor" }
    WorktreeCreate(repo~, name~, branch~, rev~, comment~) =>
      {
        "command": "worktree_create",
        "repo": ToJson::to_json(repo),
        "name": ToJson::to_json(name),
        "branch": ToJson::to_json(branch),
        "rev": ToJson::to_json(rev),
        "comment": ToJson::to_json(comment),
      }
    WorktreeList => { "command": "worktree_list" }
    WorktreeSet(path~, name~, comment~) =>
      {
        "command": "worktree_set",
        "path": ToJson::to_json(path),
        "name": optional_json(name),
        "comment": optional_json(comment),
      }
    WorktreeRemove(path~) =>
      { "command": "worktree_remove", "path": ToJson::to_json(path) }
    WorktreeClear(path~) =>
      { "command": "worktree_clear", "path": ToJson::to_json(path) }
    TerminalOpen(dir~, title~, command~, group~) =>
      {
        "command": "terminal_open",
        "dir": ToJson::to_json(dir),
        "title": ToJson::to_json(title),
        "line": ToJson::to_json(command),
        "group": optional_json(group),
      }
    TerminalRun(dir~, title~, command~, group~, timeout~) =>
      {
        "command": "terminal_run",
        "dir": ToJson::to_json(dir),
        "title": ToJson::to_json(title),
        "line": ToJson::to_json(command),
        "group": optional_json(group),
        "timeout": ToJson::to_json(timeout),
      }
    TerminalReady(handle~, timeout~) =>
      {
        "command": "terminal_ready",
        "handle": ToJson::to_json(handle),
        "timeout": ToJson::to_json(timeout),
      }
    TerminalSend(handle~, text~) =>
      {
        "command": "terminal_send",
        "handle": ToJson::to_json(handle),
        "text": ToJson::to_json(text),
      }
    TerminalPress(handle~, key~) =>
      {
        "command": "terminal_press",
        "handle": ToJson::to_json(handle),
        "key": ToJson::to_json(key),
      }
    TerminalDeliver(handle~, text~, interrupt~) =>
      {
        "command": "terminal_deliver",
        "handle": ToJson::to_json(handle),
        "text": ToJson::to_json(text),
        "interrupt": optional_json(interrupt),
      }
    TerminalScreen(handle~, lines~) =>
      {
        "command": "terminal_screen",
        "handle": ToJson::to_json(handle),
        "lines": ToJson::to_json(lines),
      }
    TerminalList => { "command": "terminal_list" }
    TerminalClose(handle~) =>
      { "command": "terminal_close", "handle": ToJson::to_json(handle) }
  }
}

///|
pub impl ToJson for Finding with fn to_json(self) {
  { "finding": ToJson::to_json(self.finding), "fix": ToJson::to_json(self.fix) }
}

///|
pub impl @json.FromJson for Finding with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("finding") is Some(String(finding)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a finding is `{\"finding\", \"fix\"}`")
  }
  { finding, fix, }
}

///|
pub impl ToJson for WorktreeEntry with fn to_json(self) {
  {
    "identity": ToJson::to_json(self.identity),
    "path": ToJson::to_json(self.path),
    "name": ToJson::to_json(self.name),
    "comment": ToJson::to_json(self.comment),
  }
}

///|
pub impl @json.FromJson for WorktreeEntry with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("identity") is Some(String(identity)) &&
    object.get("path") is Some(String(p)) &&
    object.get("name") is Some(String(name)) &&
    object.get("comment") is Some(String(comment)) else {
    raise path.error(
      "a worktree is `{\"identity\", \"path\", \"name\", \"comment\"}`",
    )
  }
  { identity, path: p, name, comment, }
}

///|
pub impl ToJson for TerminalEntry with fn to_json(self) {
  {
    "handle": ToJson::to_json(self.handle),
    "title": ToJson::to_json(self.title),
  }
}

///|
pub impl @json.FromJson for TerminalEntry with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("handle") is Some(String(handle)) &&
    object.get("title") is Some(String(title)) else {
    raise path.error("a terminal is `{\"handle\", \"title\"}`")
  }
  { handle, title, }
}

///|
pub impl ToJson for Refusal with fn to_json(self) {
  Json::string(@help.Table::code(self))
}

///|
pub impl @json.FromJson for Refusal with fn from_json(json, path) {
  guard json is String(code) else { raise path.error("a code is a string") }
  match
    Refusal::all().search_by(refusal => @help.Table::code(refusal) == code) {
    Some(i) => Refusal::all()[i]
    None => raise path.error("no refusal `\{code}`")
  }
}

///|
pub impl ToJson for Fault with fn to_json(self) {
  {
    "code": ToJson::to_json(self.code),
    "message": ToJson::to_json(self.message),
    "fix": ToJson::to_json(self.fix),
  }
}

///|
pub impl @json.FromJson for Fault with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("code") is Some(code) &&
    object.get("message") is Some(String(message)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a fault is `{\"code\", \"message\", \"fix\"}`")
  }
  { code: @json.from_json(code, path~), message, fix, }
}

///|
/// An answer prints its fields alone, with no tag naming it.
pub impl ToJson for Answer with fn to_json(self) {
  match self {
    Doctor(findings~) => { "findings": ToJson::to_json(findings) }
    Ok => { "ok": true }
    WorktreeCreated(path~) => { "path": ToJson::to_json(path) }
    Worktrees(worktrees~) => { "worktrees": ToJson::to_json(worktrees) }
    TerminalOpened(handle~) => { "handle": ToJson::to_json(handle) }
    TerminalRan(exit_code~, timed_out~, output~) =>
      {
        "exit_code": optional_json(exit_code),
        "timed_out": ToJson::to_json(timed_out),
        "output": ToJson::to_json(output),
      }
    Delivered(delivery~) => { "delivery": ToJson::to_json(delivery) }
    ScreenRunning(lines~) =>
      { "status": "running", "lines": ToJson::to_json(lines) }
    ScreenExited => { "status": "exited" }
    Terminals(terminals~) => { "terminals": ToJson::to_json(terminals) }
    Refused(error~, faults~) =>
      { "error": ToJson::to_json(error), "faults": ToJson::to_json(faults) }
  }
}

///|
/// Reads the first variant whose fields fit.
pub impl @json.FromJson for Answer with fn from_json(json, path) {
  guard json is Object(object) else {
    raise path.error("an answer is an object")
  }
  if object.get("findings") is Some(findings) {
    Doctor(findings=@json.from_json(findings, path~))
  } else if object.get("error") is Some(String(error)) &&
    object.get("faults") is Some(faults) {
    Refused(error~, faults=@json.from_json(faults, path~))
  } else if object.get("ok") is Some(True) {
    Ok
  } else if object.get("path") is Some(String(p)) {
    WorktreeCreated(path=p)
  } else if object.get("worktrees") is Some(worktrees) {
    Worktrees(worktrees=@json.from_json(worktrees, path~))
  } else if object.get("handle") is Some(String(handle)) {
    TerminalOpened(handle~)
  } else if object.get("exit_code") is Some(_) &&
    object.get("timed_out") is Some(timed_out) &&
    object.get("output") is Some(String(output)) {
    TerminalRan(
      exit_code=optional_from(object.get("exit_code"), path),
      timed_out=@json.from_json(timed_out, path~),
      output~,
    )
  } else if object.get("delivery") is Some(String(delivery)) {
    Delivered(delivery~)
  } else if object.get("status") is Some(String("running")) &&
    object.get("lines") is Some(lines) {
    ScreenRunning(lines=@json.from_json(lines, path~))
  } else if object.get("status") is Some(String("exited")) {
    ScreenExited
  } else if object.get("terminals") is Some(terminals) {
    Terminals(terminals=@json.from_json(terminals, path~))
  } else {
    raise path.error("no answer has these fields")
  }
}

///|
/// An optional field, as JSON: its value, or `null`.
pub fn[T : ToJson] optional_json(value : T?) -> Json {
  match value {
    Some(value) => ToJson::to_json(value)
    None => Json::null()
  }
}

///|
/// An optional field read back from `optional_json`.
pub fn[T : @json.FromJson] optional_from(
  json : Json?,
  path : @json.JsonPath,
) -> T? raise @json.JsonDecodeError {
  match json {
    None | Some(Null) => None
    Some(json) => Some(@json.from_json(json, path~))
  }
}
