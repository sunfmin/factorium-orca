///|
/// The binary's name, as its messages write it.
pub let binary : String = "factorium-orca"

///|
/// Default timeout in seconds for `terminal ready`.
pub let default_ready_timeout : Int32 = 60

///|
/// Default timeout in seconds for `terminal run`.
pub let default_run_timeout : Int32 = 1800

///|
/// Default line count for `terminal screen`.
pub let default_screen_lines : Int32 = 200

///|
/// A command, as data: what the binary parsed.
#derive(Eq, Debug)
pub(all) enum Request {
  /// `factorium-orca doctor`.
  Doctor
  /// `factorium-orca worktree create`.
  WorktreeCreate(
    repo~ : String,
    name~ : String,
    branch~ : String,
    rev~ : String,
    comment~ : String,
  )
  /// `factorium-orca worktree list`.
  WorktreeList
  /// `factorium-orca worktree set`.
  WorktreeSet(path~ : String, name~ : String?, comment~ : String?)
  /// `factorium-orca worktree remove`.
  WorktreeRemove(path~ : String, force~ : Bool)
  /// `factorium-orca worktree clear`.
  WorktreeClear(path~ : String)
  /// `factorium-orca terminal open`.
  TerminalOpen(
    dir~ : String,
    title~ : String,
    command~ : String,
    group~ : String?,
  )
  /// `factorium-orca terminal run`.
  TerminalRun(
    dir~ : String,
    title~ : String,
    command~ : String,
    group~ : String?,
    timeout~ : Int32,
  )
  /// `factorium-orca terminal ready`.
  TerminalReady(handle~ : String, timeout~ : Int32)
  /// `factorium-orca terminal send`.
  TerminalSend(handle~ : String, text~ : String)
  /// `factorium-orca terminal press`.
  TerminalPress(handle~ : String, key~ : String)
  /// `factorium-orca terminal deliver`.
  TerminalDeliver(handle~ : String, text~ : String, interrupt~ : String?)
  /// `factorium-orca terminal screen`.
  TerminalScreen(handle~ : String, lines~ : Int32)
  /// `factorium-orca terminal list`.
  TerminalList
  /// `factorium-orca terminal close`.
  TerminalClose(handle~ : String)
}

///|
/// What `doctor` found, and the line that fixes it.
#derive(Eq, Debug)
pub(all) struct Finding {
  finding : String
  fix : String
}

///|
/// One worktree as listed by the backend.
#derive(Eq, Debug)
pub(all) struct WorktreeEntry {
  identity : String
  path : String
  name : String
  comment : String
}

///|
/// One live terminal as listed by the backend.
#derive(Eq, Debug)
pub(all) struct TerminalEntry {
  handle : String
  title : String
}

///|
/// Why `factorium-orca` refused a command.
#derive(Eq, Debug)
pub(all) enum Refusal {
  /// The arguments do not parse.
  Usage
  /// The underlying `orca` CLI failed or returned an unreadable answer.
  Backend
  /// The worktree holds uncommitted changes, which removing it would lose.
  Dirty
}

///|
/// Every refusal, in the order the manual lists them.
pub fn Refusal::all() -> Array[Refusal] {
  [Usage, Backend, Dirty]
}

///|
pub impl @help.Table for Refusal with fn code(self) {
  match self {
    Usage => "usage"
    Backend => "backend"
    Dirty => "dirty"
  }
}

///|
pub impl @help.Table for Refusal with fn help(self) {
  match self {
    Usage =>
      "The arguments do not parse: the message names what is wrong, and the command's `--help` says what it takes."
    Backend =>
      "The underlying `orca` command failed or returned an unreadable answer: check `factorium-orca doctor`."
    Dirty =>
      "`worktree remove` found uncommitted changes in the worktree: the message names each file; commit or move them, or pass `--force` to discard them."
  }
}

///|
/// One reason a command was refused: its code, what happened, its fix.
#derive(Eq, Debug)
pub(all) struct Fault {
  code : Refusal
  message : String
  fix : String
}

///|
/// What a command answers: the one JSON object it prints. Its lists are
/// `FixedArray`s: `moon prove` cannot read an `Array` in an enum's payload.
#derive(Eq, Debug)
pub(all) enum Answer {
  /// `doctor`'s answer: each finding with its fix.
  Doctor(findings~ : FixedArray[Finding])
  /// A mutation succeeded.
  Ok
  /// `worktree create`'s answer: the new worktree path.
  WorktreeCreated(path~ : String)
  /// `worktree list`'s answer: every worktree held by the backend.
  Worktrees(worktrees~ : FixedArray[WorktreeEntry])
  /// `terminal open`'s answer: the new terminal handle.
  TerminalOpened(handle~ : String)
  /// `terminal run`'s answer: exit code (null on timeout or signal), timeout flag, and combined output.
  TerminalRan(exit_code~ : Int32?, timed_out~ : Bool, output~ : String)
  /// `terminal deliver`'s answer: `"submitted"` or `"queued"`.
  Delivered(delivery~ : String)
  /// `terminal screen`'s answer while running: rendered lines.
  ScreenRunning(lines~ : FixedArray[String])
  /// `terminal screen`'s answer once exited or unknown.
  ScreenExited
  /// `terminal list`'s answer: every live terminal.
  Terminals(terminals~ : FixedArray[TerminalEntry])
  /// A refusal, naming every fault at once.
  Refused(error~ : String, faults~ : FixedArray[Fault])
}

///|
/// An exit code: 0 for an answer, 1 to 125 for a refusal, so it never reads
/// as a signal or a shell's own code. Its one constructor checks the bound.
#derive(Eq, Debug)
pub struct ExitCode {
  code : Int32
}

///|
/// The only way to make an exit code: `moon prove` refuses one past 125.
pub fn ExitCode::new(
  code : Int32,
) -> ExitCode where {
  proof_require: 0 <= code && code <= 125,
} {
  { code, }
}

///|
/// The code, for the process to exit with.
pub fn ExitCode::get(self : ExitCode) -> Int32 {
  self.code
}

///|
/// The exit code a command refused for this reason exits with.
pub fn Refusal::exit_code(
  self : Refusal,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    Usage => ExitCode::new(2)
    Backend => ExitCode::new(1)
    Dirty => ExitCode::new(3)
  }
}

///|
/// The answer when the arguments did not parse: `message` says why.
pub fn Answer::usage(message : String) -> Answer {
  Answer::refuse(
    Usage,
    message,
    "run `\{binary} --help`, then the command with what it takes",
  )
}

///|
/// The answer when the underlying `orca` command failed.
pub fn Answer::backend(message : String) -> Answer {
  Answer::refuse(
    Backend,
    message,
    "ensure Orca is running and `orca` is on PATH; run `\{binary} doctor`",
  )
}

///|
/// The answer when `worktree remove` finds `files` uncommitted at `path`.
pub fn Answer::dirty(path : String, files : Array[String]) -> Answer {
  Answer::refuse(
    Dirty,
    "\{path} has uncommitted changes: \{files.join(", ")}",
    "commit or move them, then remove it again; or run `\{binary} worktree remove --path \{path} --force` to discard them",
  )
}

///|
/// The answer refusing for `code`: `message` says what happened, `fix` what
/// to do.
pub fn Answer::refuse(code : Refusal, message : String, fix : String) -> Answer {
  Refused(error=message, faults=[{ code, message, fix, }])
}

///|
/// The exit code: derived here, from the first fault's refusal.
pub fn Answer::exit_code(
  self : Answer,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    Refused(faults~, ..) =>
      if faults.length() > 0 {
        faults[0].code.exit_code()
      } else {
        ExitCode::new(1)
      }
    _ => ExitCode::new(0)
  }
}

///|
/// Parses a positive integer option with a fallback default.
pub fn parse_positive(text : String, default : Int32) -> Int32? {
  if text == "" {
    return Some(default)
  }
  let mut acc : Int32 = 0
  for ch in text {
    if ch < '0' || ch > '9' {
      return None
    }
    let digit = ch.to_int() - '0'.to_int()
    if acc > (2147483647 - digit) / 10 {
      return None
    }
    acc = acc * 10 + digit
  }
  if acc <= 0 {
    None
  } else {
    Some(acc)
  }
}
