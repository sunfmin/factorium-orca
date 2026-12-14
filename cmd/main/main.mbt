///|
/// Who runs a command: the agent.
let by_the_agent : String = "Run by the agent"

///|
/// The binary's commands, each answering its help.
enum Command {
  Doctor
  Worktree
  Terminal
  Help
}

///|
impl @help.Command for Command with fn help(self) {
  match self {
    Doctor =>
      @help.CommandHelp::new(
        "doctor",
        group=by_the_agent,
        text=(
          #|Says whether this machine can run `factorium-orca`: checks `orca` on PATH and changes nothing.
          #|
          #|Answers `{"findings": [{"finding": "…", "fix": "…"}]}`, empty when there is nothing to fix.
        ),
      )
    Worktree =>
      @help.CommandHelp::new(
        "worktree",
        group=by_the_agent,
        text=(
          #|Creates, lists, updates, clears and removes Orca worktrees.
          #|
          #|Answers one JSON object per verb: `{"path": "…"}` for `create`, `{"worktrees": [{"identity", "path", "name", "comment"}]}` for `list`, and `{"ok": true}` for `set`, `remove` and `clear`.
        ),
        args=[
          @help.Arg::positional("verb", help="The worktree operation to run.", values=[
            (
              "create", "Creates a worktree from `--repo` at `--rev` on `--branch`.",
            ),
            ("list", "Lists every worktree held by Orca."),
            ("set", "Updates `--name` and/or `--comment` on `--path`."),
            (
              "remove", "Removes the worktree at `--path` (path or identity) and its terminals. It refuses a worktree with uncommitted changes (`git status --porcelain` not empty), naming each file, and keeps it; `--force` removes it anyway.",
            ),
            ("clear", "Closes every terminal open in `--path`."),
          ]),
          @help.Arg::option(
            "repo",
            help="Repository path (for `create`).",
            value_name="PATH",
          ),
          @help.Arg::option(
            "name",
            help="Display name (for `create` or `set`).",
            value_name="NAME",
          ),
          @help.Arg::option(
            "branch",
            help="Branch name to create (for `create`).",
            value_name="BRANCH",
          ),
          @help.Arg::option(
            "rev",
            help="Base commit or ref (for `create`).",
            value_name="REV",
          ),
          @help.Arg::option(
            "comment",
            help="Worktree comment (for `create` or `set`).",
            value_name="TEXT",
          ),
          @help.Arg::option(
            "path",
            help="Worktree path, or identity for `remove` (for `set`, `remove`, `clear`).",
            value_name="PATH",
          ),
          @help.Arg::flag(
            "force",
            help="Removes the worktree even with uncommitted changes, discarding them (for `remove`).",
          ),
        ],
      )
    Terminal =>
      @help.CommandHelp::new(
        "terminal",
        group=by_the_agent,
        text=(
          #|Opens, runs, inspects, types at, lists and closes Orca terminals.
          #|
          #|Answers one JSON object per verb: `{"handle": "…"}` for `open`, `{"exit_code": <int|null>, "timed_out": <bool>, "output": "…"}` for `run`, `{"delivery": "submitted"|"queued"}` for `deliver`, `{"status": "running", "lines": […]}` or `{"status": "exited"}` for `screen`, `{"terminals": [{"handle", "title"}]}` for `list`, and `{"ok": true}` for `ready`, `send`, `press` and `close`.
        ),
        args=[
          @help.Arg::positional("verb", help="The terminal operation to run.", values=[
            ("open", "Opens a terminal in `--dir` running `--command`."),
            (
              "run", "Runs `--command` via `/bin/sh -c` in `--dir` with combined output capture and `--timeout`.",
            ),
            ("ready", "Waits for `--handle` to settle at its prompt."),
            ("send", "Types `--text` and Enter into `--handle`."),
            (
              "press", "Sends raw `--key` without Enter to `--handle` and settles.",
            ),
            (
              "deliver", "Types `--text` and Enter, optionally sending `--interrupt` first.",
            ),
            ("screen", "Reads the rendered screen of `--handle`."),
            ("list", "Lists live terminals."),
            ("close", "Closes `--handle`."),
          ]),
          @help.Arg::option(
            "dir",
            help="Working directory (for `open` or `run`).",
            value_name="PATH",
          ),
          @help.Arg::option(
            "title",
            help="Terminal title (for `open` or `run`).",
            value_name="TITLE",
          ),
          @help.Arg::option(
            "command",
            help="Command line to run (for `open` or `run`).",
            value_name="LINE",
          ),
          @help.Arg::option(
            "group",
            help="Optional session group name (ignored by Orca).",
            value_name="GROUP",
          ),
          @help.Arg::option(
            "handle",
            help="Terminal handle.",
            value_name="HANDLE",
          ),
          @help.Arg::option(
            "timeout",
            help="Timeout in seconds (for `ready`, default 60; for `run`, default 1800).",
            value_name="SECS",
          ),
          @help.Arg::option(
            "text",
            help="Text to send (for `send` or `deliver`).",
            value_name="TEXT",
          ),
          @help.Arg::option(
            "key",
            help="Raw key string (for `press`).",
            value_name="KEY",
          ),
          @help.Arg::option(
            "interrupt",
            help="Raw interrupt key sent before `--text` (for `deliver`).",
            value_name="KEY",
          ),
          @help.Arg::option(
            "lines",
            help="Number of screen lines to read (for `screen`, default 200).",
            value_name="N",
          ),
        ],
      )
    Help =>
      @help.CommandHelp::new(
        "help",
        group=by_the_agent,
        text="Shows one topic of this manual, or all of it.",
        args=[
          @help.Arg::positional(
            "topic",
            help="The topic, or `all` for the whole manual; none answers the index.",
            required=false,
          ),
        ],
      )
  }
}

///|
/// The binary's manual, assembled from the help written on each type.
fn manual() -> @help.Help[Command] {
  @help.Help::new(
    @core.binary,
    text=(
      #|Orca workspace and terminal backend for factorium: implements the factorium backend CLI contract over `orca`.
      #|
      #|Every command answers one JSON object on stdout. A refusal is `{"error": "…", "faults": [{"code": "…", "message": "…", "fix": "…"}]}`, its exit code the first fault's; each code is one of:
      #|
      #|{table:refusal}
      #|
      #|Run `factorium-orca doctor` first on a new host.
    ),
    commands=[Doctor, Worktree, Terminal, Help],
  ).table("refusal", @core.Refusal::all())
}

///|
/// Prints `answer` and exits with its code.
fn finish(answer : @core.Answer) -> Unit {
  @output.answer(ToJson::to_json(answer))
  exit(answer)
}

///|
/// Exits with `answer`'s code, once it is printed.
fn exit(answer : @core.Answer) -> Unit {
  let code = answer.exit_code().get()
  if code != 0 {
    @env.exit(code)
  }
}

///|
/// Answers `help`: the index with no topic, else the topic, `all` the whole
/// manual.
fn help(manual : @help.Help[Command], args : @argparse.Matches) -> Unit {
  let topic = value(args, "topic")
  let answer = try {
    if topic == "" {
      manual.index()
    } else {
      manual.topic_help(topic)
    }
  } catch {
    Faults(faults) => return finish(@core.Answer::usage(faults.join("; ")))
  }
  @output.markdown(answer)
}

///|
fn required(
  args : @argparse.Matches,
  name : String,
  verb : String,
) -> Result[String, String] {
  let v = value(args, name)
  if v == "" {
    Err("`\{verb}` requires `--\{name}`")
  } else {
    Ok(v)
  }
}

///|
fn parse_worktree(args : @argparse.Matches) -> Result[@core.Request, String] {
  let verb = value(args, "verb")
  match verb {
    "create" => {
      let repo = match required(args, "repo", "worktree create") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let name = match required(args, "name", "worktree create") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let branch = match required(args, "branch", "worktree create") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let rev = match required(args, "rev", "worktree create") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(
        @core.Request::WorktreeCreate(
          repo~,
          name~,
          branch~,
          rev~,
          comment=value(args, "comment"),
        ),
      )
    }
    "list" => Ok(@core.Request::WorktreeList)
    "set" => {
      let path = match required(args, "path", "worktree set") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let name = optional_value(args, "name")
      let comment = optional_value(args, "comment")
      Ok(@core.Request::WorktreeSet(path~, name~, comment~))
    }
    "remove" => {
      let path = match required(args, "path", "worktree remove") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(
        @core.Request::WorktreeRemove(
          path~,
          force=args.flags.get("force").unwrap_or(false),
        ),
      )
    }
    "clear" => {
      let path = match required(args, "path", "worktree clear") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(@core.Request::WorktreeClear(path~))
    }
    _ => Err("unknown worktree verb `\{verb}`")
  }
}

///|
fn parse_terminal(args : @argparse.Matches) -> Result[@core.Request, String] {
  let verb = value(args, "verb")
  match verb {
    "open" | "run" => {
      let label = "terminal \{verb}"
      let dir = match required(args, "dir", label) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let title = match required(args, "title", label) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let command = match required(args, "command", label) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let group = optional_value(args, "group")
      if verb == "open" {
        Ok(@core.Request::TerminalOpen(dir~, title~, command~, group~))
      } else {
        match
          @core.parse_positive(
            value(args, "timeout"),
            @core.default_run_timeout,
          ) {
          Some(timeout) =>
            Ok(
              @core.Request::TerminalRun(
                dir~,
                title~,
                command~,
                group~,
                timeout~,
              ),
            )
          None => Err("`--timeout` must be a positive integer")
        }
      }
    }
    "ready" => {
      let handle = match required(args, "handle", "terminal ready") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let timeout = match
        @core.parse_positive(
          value(args, "timeout"),
          @core.default_ready_timeout,
        ) {
        Some(n) => n
        None => return Err("`--timeout` must be a positive integer")
      }
      Ok(@core.Request::TerminalReady(handle~, timeout~))
    }
    "send" => {
      let handle = match required(args, "handle", "terminal send") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let text = match required(args, "text", "terminal send") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(@core.Request::TerminalSend(handle~, text~))
    }
    "press" => {
      let handle = match required(args, "handle", "terminal press") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let key = match required(args, "key", "terminal press") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(@core.Request::TerminalPress(handle~, key~))
    }
    "deliver" => {
      let handle = match required(args, "handle", "terminal deliver") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let text = match required(args, "text", "terminal deliver") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(
        @core.Request::TerminalDeliver(
          handle~,
          text~,
          interrupt=optional_value(args, "interrupt"),
        ),
      )
    }
    "screen" => {
      let handle = match required(args, "handle", "terminal screen") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let lines = match
        @core.parse_positive(value(args, "lines"), @core.default_screen_lines) {
        Some(n) => n
        None => return Err("`--lines` must be a positive integer")
      }
      Ok(@core.Request::TerminalScreen(handle~, lines~))
    }
    "list" => Ok(@core.Request::TerminalList)
    "close" => {
      let handle = match required(args, "handle", "terminal close") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(@core.Request::TerminalClose(handle~))
    }
    _ => Err("unknown terminal verb `\{verb}`")
  }
}

///|
/// Entry point: parse argv into a `Request`, carry it to `handle`, print its
/// `Answer` with the exit code it derives.
fn main {
  let argv = @env.args()[1:].to_owned()
  if argv == ["--version"] {
    @output.markdown("\{@core.binary} \{version}")
    return
  }
  let manual = manual()
  match manual.parse(argv, env=@env.get_env_vars()) {
    Answer(text) => @output.markdown(text)
    Refused(why) => finish(@core.Answer::usage(why))
    Run(Help, args) => help(manual, args)
    Run(Doctor, _) =>
      @async.run_async_main(async fn() { finish(@service.handle(Doctor)) })
    Run(Worktree, args) =>
      match parse_worktree(args) {
        Ok(req) =>
          @async.run_async_main(async fn() { finish(@service.handle(req)) })
        Err(why) => finish(@core.Answer::usage(why))
      }
    Run(Terminal, args) =>
      match parse_terminal(args) {
        Ok(req) =>
          @async.run_async_main(async fn() { finish(@service.handle(req)) })
        Err(why) => finish(@core.Answer::usage(why))
      }
  }
}

///|
/// The one value an argument was given; empty when it was given none.
fn value(args : @argparse.Matches, name : String) -> String {
  match args.values.get(name) {
    Some([value, ..]) => value
    _ => ""
  }
}

///|
/// Optional value: `Some(v)` when present in `args`, else `None`.
fn optional_value(args : @argparse.Matches, name : String) -> String? {
  match args.values.get(name) {
    Some([value, ..]) => Some(value)
    _ => None
  }
}
