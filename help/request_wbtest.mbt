///|
priv enum ReqCommand {
  Status
  Worktree
  Help
}

///|
impl Command for ReqCommand with fn help(self) {
  match self {
    Status =>
      CommandHelp::new(
        "status",
        group="Run by the agent",
        text="Shows current status.",
        args=[
          Arg::option("name", help="Target name.", field=Text),
          Arg::flag("verbose", help="Verbose output.", field=Switch),
        ],
      )
    Worktree =>
      CommandHelp::new(
        "worktree",
        group="Run by the agent",
        text="Manages worktrees.",
        args=[
          Arg::positional("verb", help="Action.", values=[
            ("create", "Creates one."),
            ("list", "Lists all."),
          ]),
          Arg::option("path", help="Worktree path.", field=Text, verbs=[
            "create",
          ]),
          Arg::flag("quiet", help="Suppress details.", field=Switch),
        ],
      )
    Help =>
      CommandHelp::new(
        "help",
        group="Run by the agent",
        text="Shows manual topics.",
        request=false,
      )
  }
}

///|
fn req_help() -> Help[ReqCommand] {
  Help::new("demo", text="Demo tool.", commands=[Status, Worktree, Help])
}

///|
test "request_source emits variants, verb docs, and honors CommandHelp request default" {
  let h = req_help()
  check(h)
  let src = h.request_source(rewrite="demo gen")
  assert_true(
    src.contains("  Status(name~ : String, verbose~ : Bool)\n"),
    msg=src,
  )
  assert_true(
    src.contains("  Worktree(WorktreeVerb, quiet~ : Bool)\n"),
    msg=src,
  )
  assert_true(!src.contains("  Help\n"), msg=src)
  assert_true(
    src.contains(
      "  /// `worktree create`: Creates one.\n  Create(path~ : String)\n",
    ),
    msg=src,
  )
  assert_true(
    src.contains("  /// `worktree list`: Lists all.\n  List\n"),
    msg=src,
  )
}

///|
test "request builds JSON fields for a command without verbs" {
  let h = req_help()
  guard h.parse(["status", "--name", "alpha", "--verbose"]) is Run(cmd, matches) else {
    fail("expected parsed Run")
  }
  assert_eq(
    h.request(cmd, matches),
    Ok(
      tagged("status", [
        ("name", Json::string("alpha")),
        ("verbose", Json::boolean(true)),
      ]),
    ),
  )
}

///|
#derive(Eq, Debug)
priv struct TestReq {
  command : String
  name : String
}

///|
impl @json.FromJson for TestReq with fn from_json(json, path) {
  let fields = Fields::new(json, path)
  let command = fields.command()
  let name : String = fields.need("name")
  fields.end()
  { command, name, }
}

///|
test "Fields::end accepts fully read requests and rejects unknown keys" {
  let valid = tagged("status", [("name", Json::string("alpha"))])
  let parsed : TestReq = @json.from_json(valid)
  assert_eq(parsed, { command: "status", name: "alpha", })

  let extra = tagged("status", [
    ("name", Json::string("alpha")),
    ("rogue", Json::number(1.0)),
  ])
  let err = try {
    let _ : TestReq = @json.from_json(extra)
    None
  } catch {
    e => Some(e.to_string())
  }
  match err {
    Some(msg) => assert_true(msg.contains("`rogue`"), msg~)
    None => fail("expected unknown key error from Fields::end")
  }
}

///|
priv enum CollidingCommand {
  Worktree
}

///|
impl Command for CollidingCommand with fn help(self) {
  match self {
    Worktree =>
      CommandHelp::new(
        "worktree",
        group="Run by the agent",
        text="Manages worktrees.",
        args=[
          Arg::positional("verb", help="Action.", values=[
            ("create", "Creates one."),
            ("list", "Lists all."),
          ]),
          Arg::option("name", help="Common name.", field=Text),
          Arg::option("alias", help="Verb name.", field=Text, key="name", verbs=[
            "create",
          ]),
        ],
      )
  }
}

///|
test "check reports duplicate field when common and verb-scoped keys collide" {
  let h = Help::new("demo", text="Demo tool.", commands=[
    CollidingCommand::Worktree,
  ])
  let faults = try {
    check(h)
    None
  } catch {
    Faults(faults) => Some(faults)
  }
  assert_eq(
    faults,
    Some(["`--alias <alias>` of `demo worktree`: a second field `name`"]),
  )
}

///|
/// A command without verbs opens no verb enum and closes none; a command
/// with verbs closes its own, before the `ToJson` that follows.
test "request_source declares a verb enum, opened and closed, only for a command with verbs" {
  let src = req_help().request_source(rewrite="demo gen")
  let declared =
    #|pub(all) enum Request {
    #|  /// `status`, as `--help` says.
    #|  Status(name~ : String, verbose~ : Bool)
    #|  /// `worktree`, as `--help` says.
    #|  Worktree(WorktreeVerb, quiet~ : Bool)
    #|}
    #|
    #|///|
    #|/// The verbs of `worktree`.
    #|#derive(Eq, Debug)
    #|pub(all) enum WorktreeVerb {
    #|  /// `worktree create`: Creates one.
    #|  Create(path~ : String)
    #|  /// `worktree list`: Lists all.
    #|  List
    #|}
    #|
    #|///|
    #|/// The request as JSON
  assert_true(src.contains(declared), msg=src)
  assert_true(!src.contains("StatusVerb"), msg=src)
}
