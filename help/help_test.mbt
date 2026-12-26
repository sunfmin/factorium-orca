///|
#derive(Eq, Debug)
enum TestCommand {
  Doctor
  Worktree
  Help
}

///|
impl @help.Command for TestCommand with fn help(self) {
  match self {
    Doctor =>
      @help.CommandHelp::new(
        "doctor",
        group="Run by the agent",
        text="Checks the host.\n\nMore details.",
      )
    Worktree =>
      @help.CommandHelp::new(
        "worktree",
        group="Run by the agent",
        text="Manages worktrees.\n\nMore details.",
        args=[
          @help.Arg::positional("verb", help="Action.", values=[
            ("create", "Creates one."),
            ("list", "Lists all."),
          ]),
        ],
      )
    Help =>
      @help.CommandHelp::new(
        "help",
        group="Run by the agent",
        text="Shows manual topics.",
      )
  }
}

///|
/// A command with a `--json` of its own, so its tool gets no shared one.
enum OwnJsonCommand {
  Report
}

///|
impl @help.Command for OwnJsonCommand with fn help(self) {
  match self {
    Report =>
      @help.CommandHelp::new(
        "report",
        group="Run by the agent",
        text="Reports.",
        args=[@help.Arg::flag("json", help="Its own.")],
      )
  }
}

///|
fn sample_help() -> @help.Help[TestCommand] {
  @help.Help::new("demo", text="Demo tool.", commands=[Doctor, Worktree, Help]).topic(
    @help.Topic::new("output", "Output contract.\n\nJSON on stdout."),
  )
}

///|
test "manual, command_help, and topic_help render pages and report unknown names" {
  let h = sample_help()
  let full = h.manual()
  assert_true(full.contains("# `demo`"), msg=full)
  assert_true(full.contains("## `demo doctor`"), msg=full)
  assert_true(full.contains("## `demo worktree`"), msg=full)
  assert_true(full.contains("## `demo help output`"), msg=full)

  let cmd = h.command_help("doctor")
  assert_true(cmd.contains("# `demo doctor`"), msg=cmd)
  assert_true(cmd.contains("Checks the host."), msg=cmd)
  assert_true(!cmd.contains("Manages worktrees."), msg=cmd)

  let bad_cmd = try {
    ignore(h.command_help("missing"))
    None
  } catch {
    @help.Faults(faults) => Some(faults)
  }
  assert_eq(
    bad_cmd,
    Some(["no command `missing`; commands are `doctor`, `worktree`, `help`"]),
  )

  assert_eq(h.topic_help("all"), full)
  let topic = h.topic_help("output")
  assert_true(topic.contains("# `demo help output`"), msg=topic)
  assert_true(topic.contains("JSON on stdout."), msg=topic)

  let bad_topic = try {
    ignore(h.topic_help("nope"))
    None
  } catch {
    @help.Faults(faults) => Some(faults)
  }
  assert_eq(bad_topic, Some(["no topic `nope`; topics are `output`"]))
}

///|
test "manual lists the shared arguments once, on the tool's page, and says each command takes them" {
  let tool = @help.Help::new(
    "demo",
    text="Demo tool.",
    args=[@help.Arg::option("db", value_name="PATH", help="The store.")],
    commands=[Doctor],
  )
  let manual = tool.manual()
  guard manual.find("\n## Commands\n") is Some(at) else { fail(manual) }
  assert_true(manual[:at].contains("- `--db <PATH>`: The store.\n"), msg=manual)
  assert_eq(
    manual[at:].to_owned(),
    (
      #|
      #|## Commands
      #|
      #|Each command takes the arguments of `demo` above too; they are not repeated under it.
      #|
      #|### Run by the agent
      #|
      #|#### `demo doctor`
      #|
      #|Checks the host.
      #|
      #|More details.
      #|
      #|##### Usage
      #|
      #|```
      #|demo doctor [OPTIONS]
      #|```
      #|
    ),
  )
}

///|
test "manual says nothing of shared arguments when the tool has none" {
  let tool = @help.Help::new("demo", text="Demo tool.", commands=[
    OwnJsonCommand::Report,
  ])
  let manual = tool.manual()
  assert_true(
    manual.contains("\n## Commands\n\n### Run by the agent\n"),
    msg=manual,
  )
}

///|
test "paths filters served commands and expands positional verbs" {
  let h = sample_help()
  let paths = h.paths(served=cmd => !(cmd is Help))
  assert_eq(paths, [
    (Doctor, "/doctor", "Checks the host."),
    (Worktree, "/worktree/create", "Manages worktrees."),
    (Worktree, "/worktree/list", "Manages worktrees."),
  ])
}

///|
test "index extracts topic first sentences and validates help links" {
  let h = @help.Help::new(
      "demo",
      text="Demo tool; see [output](help:output) and [ignored](help:has space).",
      commands=[Doctor],
    )
    .topic(
      @help.Topic::new(
        "output", "Reads `a.b` first. Second sentence stays off the index.",
      ),
    )
    .topic(@help.Topic::new("question", "Need help?"))
    .topic(@help.Topic::new("list-open", "- starts with a list."))
    .topic(@help.Topic::new("plain", "No ending punctuation"))
  let idx = h.index()
  assert_true(
    idx.contains("- `demo help output`: Reads `a.b` first.\n"),
    msg=idx,
  )
  assert_true(!idx.contains("Second sentence stays off the index."), msg=idx)
  assert_true(idx.contains("- `demo help question`: Need help?\n"), msg=idx)
  assert_true(idx.contains("- `demo help list-open`\n"), msg=idx)
  assert_true(idx.contains("- `demo help plain`\n"), msg=idx)

  let broken = @help.Help::new("demo", text="See [missing](help:nope).", commands=[
    Doctor,
  ]).topic(@help.Topic::new("output", "Output contract."))
  let faults = try {
    ignore(broken.index())
    None
  } catch {
    @help.Faults(faults) => Some(faults)
  }
  assert_eq(
    faults,
    Some(["`demo`: the link `help:nope` names no topic; topics are `output`"]),
  )
}

///|
enum TestCode {
  OkCode
  BlankCode
}

///|
impl @help.Table for TestCode with fn code(self) {
  match self {
    OkCode => "ok_code"
    BlankCode => "blank_code"
  }
}

///|
impl @help.Table for TestCode with fn help(self) {
  match self {
    OkCode => "Described code."
    BlankCode => "   "
  }
}

///|
test "check reports missing code help, reserved or duplicate topic names, and missing opening sentences" {
  let valid = sample_help().table("codes", [OkCode])
  @help.check(valid)

  let invalid = @help.Help::new("demo", text="Demo tool.", commands=[Doctor])
    .table("codes", [OkCode, BlankCode])
    .topic(@help.Topic::new("all", "Reserved name."))
    .topic(@help.Topic::new("dup", "First copy."))
    .topic(@help.Topic::new("dup", "Second copy."))
    .topic(@help.Topic::new("bad", "- not a sentence"))
  let faults = try {
    @help.check(invalid)
    None
  } catch {
    @help.Faults(faults) => Some(faults)
  }
  assert_eq(
    faults,
    Some([
      "the code `blank_code` has no help", "a topic is named `all`, which `demo help all` answers with the whole manual",
      "two topics are named `dup`", "topic `bad` does not open with a sentence",
    ]),
  )
}

///|
test "manual rejects level-1 headings and headings nested past h6 outside fences" {
  let valid = @help.Help::new("demo", text="Demo tool.", commands=[Doctor]).topic(
    @help.Topic::new(
      "guide", "Guide overview.\n\n## Details\n\n```sh\n# fenced comment\n```",
    ),
  )
  let manual = valid.manual()
  assert_true(manual.contains("#### Details\n"), msg=manual)
  assert_true(manual.contains("# fenced comment\n"), msg=manual)

  let invalid = @help.Help::new("demo", text="Demo tool.", commands=[Doctor]).topic(
    @help.Topic::new("bad", "Bad headings.\n\n# Top\n\n##### Too deep"),
  )
  let faults = try {
    ignore(invalid.manual())
    None
  } catch {
    @help.Faults(faults) => Some(faults)
  }
  assert_eq(
    faults,
    Some([
      "topic `bad`: a `#` heading; the manual writes the title, start sections at `##`",
      "topic `bad`: the heading `##### Too deep` would sit past `######` in the manual",
    ]),
  )
}

///|
test "command_help renders repeatable, default, and env metadata for options" {
  let h = @help.Help::new(
    "demo",
    text="Demo tool.",
    args=[
      @help.Arg::option(
        "tag",
        help="Tag to attach.",
        value_name="TAG",
        default="latest",
        env="DEMO_TAG",
        repeatable=true,
      ),
      @help.Arg::option("plain", help="Plain option."),
    ],
    commands=[Doctor],
  )
  let page = h.command_help("doctor")
  assert_true(
    page.contains(
      "- `--tag <TAG>`: Tag to attach.\n" +
      "  - Repeatable: give it once per value\n" +
      "  - Default: `latest`\n" +
      "  - Environment: `DEMO_TAG`\n" +
      "- `--plain <plain>`: Plain option.\n",
    ),
    msg=page,
  )
}

///|
enum BlankArgCommand {
  Run
}

///|
impl @help.Command for BlankArgCommand with fn help(self) {
  match self {
    Run =>
      @help.CommandHelp::new(
        "run",
        group="Run by the agent",
        text="Runs a job.",
        args=[
          @help.Arg::option("target", help="   "),
          @help.Arg::flag("quiet", help="Suppress output."),
        ],
      )
  }
}

///|
test "check reports missing help on command and top-level arguments" {
  let invalid = @help.Help::new(
    "demo",
    text="Demo tool.",
    args=[
      @help.Arg::flag("verbose", help=""),
      @help.Arg::flag("quiet", help="Suppress output."),
    ],
    commands=[Run],
  )
  let faults = try {
    @help.check(invalid)
    None
  } catch {
    @help.Faults(faults) => Some(faults)
  }
  assert_eq(
    faults,
    Some([
      "`--target <target>` of `demo run` has no help", "`--verbose` of `demo` has no help",
    ]),
  )
}

///|
test "Faults Show formats each fault on its own line" {
  let multi = @help.Faults(["first fault", "second fault"])
  assert_eq(Show::to_string(multi), "first fault\nsecond fault")
  assert_eq("\{multi}", "first fault\nsecond fault")
  assert_eq(Show::to_string(@help.Faults(["only fault"])), "only fault")
  assert_eq(Show::to_string(@help.Faults([])), "")
}

///|
test "manual expands constant placeholders and rejects unknown placeholders" {
  let valid = @help.Help::new("demo", text="Limit is {const:limit}.", commands=[
    Doctor,
  ]).constant("limit", 42)
  let manual = valid.manual()
  assert_true(manual.contains("Limit is 42."), msg=manual)

  let invalid = @help.Help::new(
    "demo",
    text="Missing {const:nope} and {table:none}.",
    commands=[Doctor],
  ).constant("limit", 42)
  let faults = try {
    ignore(invalid.manual())
    None
  } catch {
    @help.Faults(faults) => Some(faults)
  }
  assert_eq(
    faults,
    Some([
      "`demo`: `{const:nope}` names no constant; registered are `limit`", "`demo`: `{table:none}` names no table; registered are none",
    ]),
  )
}

///|
test "command_help indents multiline item descriptions without padding blank lines" {
  let h = @help.Help::new(
    "demo",
    text="Demo tool.",
    args=[
      @help.Arg::option(
        "mode",
        help="Selects the mode.\n\nContinues on a second paragraph.",
        values=[("fast", "Quick mode.\n\nSkips slow checks.")],
      ),
    ],
    commands=[Doctor],
  )
  let page = h.command_help("doctor")
  assert_true(
    page.contains(
      "- `--mode <mode>`: Selects the mode.\n" +
      "\n" +
      "  Continues on a second paragraph.\n" +
      "  - Values:\n" +
      "    - `fast`: Quick mode.\n" +
      "\n" +
      "      Skips slow checks.\n",
    ),
    msg=page,
  )
}

///|
test "parse refuses disallowed positional and option values and formats argparse failures" {
  let h = @help.Help::new(
    "demo",
    text="Demo tool.",
    args=[
      @help.Arg::option("format", help="Output format.", values=[
        ("json", "JSON output."),
        ("text", "Plain text."),
      ]),
    ],
    commands=[Doctor, Worktree, Help],
  )
  match h.parse(["worktree", "bogus", "--format", "xml"]) {
    Refused(why) =>
      assert_eq(
        why, "`<verb>` takes `create`, `list`, not `bogus`; `--format` takes `json`, `text`, not `xml`; run `demo worktree --help`",
      )
    _ => fail("expected Refused for disallowed values")
  }
  match h.parse(["nosuch"]) {
    Refused(why) => {
      assert_true(!why.has_prefix("error: "), msg=why)
      assert_true(why.contains("nosuch"), msg=why)
      assert_true(why.has_suffix("; run `demo --help`"), msg=why)
      assert_true(!why.contains("\n"), msg=why)
    }
    _ => fail("expected Refused for unknown subcommand")
  }
}

///|
enum RequestCommand {
  Job
}

///|
impl @help.Command for RequestCommand with fn help(self) {
  match self {
    Job =>
      @help.CommandHelp::new(
        "job",
        group="Run by the agent",
        text="Runs a job.",
        args=[
          @help.Arg::positional("verb", help="Action.", values=[
            ("run", "Starts a job."),
          ]),
          @help.Arg::option(
            "name",
            help="Job name.",
            value_name="NAME",
            field=Text,
            verbs=["run"],
          ),
          @help.Arg::option(
            "limit",
            help="Optional cap.",
            field=Optional(Whole),
            verbs=["run"],
          ),
          @help.Arg::option(
            "id",
            help="Item ID.",
            repeatable=true,
            field=List(Whole),
            verbs=["run"],
          ),
          @help.Arg::option(
            "retries",
            help="Retry count.",
            default="3",
            field=Whole,
            verbs=["run"],
          ),
        ],
      )
  }
}

///|
test "request encodes optional, list, and default fields and rejects missing or bad values" {
  let h = @help.Help::new("demo", text="Demo tool.", commands=[
    RequestCommand::Job,
  ])
  @help.check(h)

  // Omitted optional -> null, empty string on defaulted option -> parsed default, empty list -> []
  guard h.parse(["job", "run", "--name", "build", "--retries", ""])
    is Run(cmd1, m1) else {
    fail("expected Run")
  }
  assert_eq(
    h.request(cmd1, m1),
    Ok(
      @help.tagged(
        "job",
        [
          ("name", Json::string("build")),
          ("limit", Json::null()),
          ("id", Json::array([])),
          ("retries", Json::number(3.0)),
        ],
        verb="run",
      ),
    ),
  )

  // Present optional and repeatable whole list values
  guard h.parse([
      "job", "run", "--name", "build", "--limit", "5", "--id", "1", "--id", "2",
    ])
    is Run(cmd2, m2) else {
    fail("expected Run")
  }
  assert_eq(
    h.request(cmd2, m2),
    Ok(
      @help.tagged(
        "job",
        [
          ("name", Json::string("build")),
          ("limit", Json::number(5.0)),
          ("id", Json::array([Json::number(1.0), Json::number(2.0)])),
          ("retries", Json::number(3.0)),
        ],
        verb="run",
      ),
    ),
  )

  // Invalid list element returns Err
  guard h.parse(["job", "run", "--name", "build", "--id", "1", "--id", "bad"])
    is Run(cmd3, m3) else {
    fail("expected Run")
  }
  assert_eq(h.request(cmd3, m3), Err("`--id` is a whole number, not `bad`"))

  // Invalid optional element returns Err
  guard h.parse(["job", "run", "--name", "build", "--limit", "bad"])
    is Run(cmd4, m4) else {
    fail("expected Run")
  }
  assert_eq(h.request(cmd4, m4), Err("`--limit` is a whole number, not `bad`"))

  // Missing required field with no default names command, verb, and option
  guard h.parse(["job", "run"]) is Run(cmd5, m5) else { fail("expected Run") }
  assert_eq(h.request(cmd5, m5), Err("`demo job run` takes `--name <NAME>`"))
}

///|
#derive(Eq, Debug)
struct DecodedFields {
  count : Int32
  note : String?
}

///|
impl @json.FromJson for DecodedFields with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  match fields.command() {
    "item" => {
      let count : Int32 = fields.or("count", 7)
      let note : String? = fields.optional("note")
      fields.end()
      { count, note, }
    }
    cmd =>
      raise fields.unknown(cmd, if cmd == "job" { Some("bogus") } else { None })
  }
}

///|
test "Fields::or, optional, and unknown decode defaults, nullables, and command errors" {
  // Missing keys fall back to default and None
  let defaulted : DecodedFields = @json.from_json(@help.tagged("item", []))
  assert_eq(defaulted, { count: 7, note: None, })

  // Explicit null for optional becomes None and is marked read (accepted by end)
  let nulled : DecodedFields = @json.from_json(
    @help.tagged("item", [("note", Json::null())]),
  )
  assert_eq(nulled, { count: 7, note: None, })

  // Explicit values override default and populate Some
  let present : DecodedFields = @json.from_json(
    @help.tagged("item", [
      ("count", Json::number(12.0)),
      ("note", Json::string("hello")),
    ]),
  )
  assert_eq(present, { count: 12, note: Some("hello"), })

  // Unknown command without verb
  let err_no_verb = try {
    let _ : DecodedFields = @json.from_json(@help.tagged("ghost", []))
    None
  } catch {
    e => Some(e.to_string())
  }
  match err_no_verb {
    Some(msg) => assert_true(msg.contains("no command `ghost`"), msg~)
    None => fail("expected unknown command error")
  }

  // Unknown command with verb
  let err_with_verb = try {
    let _ : DecodedFields = @json.from_json(@help.tagged("job", []))
    None
  } catch {
    e => Some(e.to_string())
  }
  match err_with_verb {
    Some(msg) => assert_true(msg.contains("no command `job bogus`"), msg~)
    None => fail("expected unknown command+verb error")
  }
}

///|
test "parse answers index or command help for --help/-h, stops at --, and refuses broken help" {
  let h = sample_help()
  assert_eq(h.command_named(["--", "worktree"]), None)
  match h.parse(["--help"]) {
    Answer(text) => assert_eq(text, h.index())
    _ => fail("expected Answer for --help")
  }
  match h.parse(["worktree", "-h"]) {
    Answer(text) => assert_eq(text, h.command_help("worktree"))
    _ => fail("expected Answer for command -h")
  }
  // `--help` after `--` is treated as a positional value, not the help flag
  match h.parse(["worktree", "--", "--help"]) {
    Refused(why) =>
      assert_eq(
        why, "`<verb>` takes `create`, `list`, not `--help`; run `demo worktree --help`",
      )
    _ => fail("expected Refused when --help follows --")
  }
  // Faults while rendering help are returned as Refused
  let broken = @help.Help::new("demo", text="See [missing](help:nope).", commands=[
    Doctor,
  ]).topic(@help.Topic::new("output", "Output contract."))
  match broken.parse(["--help"]) {
    Refused(why) =>
      assert_eq(
        why, "`demo`: the link `help:nope` names no topic; topics are `output`",
      )
    _ => fail("expected Refused for broken help")
  }
}

///|
#derive(Eq, Debug)
struct VerbDecoded {
  command : String
  verb : String?
}

///|
impl @json.FromJson for VerbDecoded with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  let command = fields.command()
  let verb = fields.verb()
  fields.end()
  { command, verb, }
}

///|
test "Fields::verb reads optional string verb, marks it read, and rejects non-string verbs" {
  let without_verb : VerbDecoded = @json.from_json(@help.tagged("status", []))
  assert_eq(without_verb, { command: "status", verb: None, })

  let with_verb : VerbDecoded = @json.from_json(
    @help.tagged("worktree", [], verb="list"),
  )
  assert_eq(with_verb, { command: "worktree", verb: Some("list"), })

  let bad_verb = try {
    let _ : VerbDecoded = @json.from_json(
      @help.tagged("worktree", [("verb", Json::number(1.0))]),
    )
    None
  } catch {
    e => Some(e.to_string())
  }
  match bad_verb {
    Some(msg) =>
      assert_true(msg.contains("a request's `verb` is a string"), msg~)
    None => fail("expected error for non-string verb")
  }
}

///|
test "nullable encodes Some as its JSON value and None as null" {
  assert_eq(@help.nullable(Some(4)), Json::number(4.0))
  assert_eq(@help.nullable(Some("ok")), Json::string("ok"))
  let none : Int32? = None
  assert_eq(@help.nullable(none), Json::null())
}

///|
enum RichRequestCommand {
  Deploy
}

///|
impl @help.Command for RichRequestCommand with fn help(self) {
  match self {
    Deploy =>
      @help.CommandHelp::new(
        "deploy",
        group="Run by the agent",
        text="Deploys a release.",
        args=[
          @help.Arg::positional("verb", help="Action.", values=[
            ("push", "Pushes a build."),
          ]),
          @help.Arg::option(
            "count",
            help="Replica count.",
            default="5",
            field=Whole,
            verbs=["push"],
          ),
          @help.Arg::option(
            "tag",
            help="Release tag.",
            default="v1",
            field=Text,
            verbs=["push"],
          ),
          @help.Arg::option("mode", help="Rollout mode.", field=Code("Mode"), verbs=[
            "push",
          ]),
          @help.Arg::option(
            "note",
            help="Optional note.",
            field=Optional(Text),
            verbs=["push"],
          ),
          @help.Arg::option(
            "items",
            help="Artifact list.",
            repeatable=true,
            field=List(Text),
            verbs=["push"],
          ),
        ],
      )
  }
}

///|
test "request_source emits Code, Optional, List, Whole, and defaulted field declarations and codecs" {
  let h = @help.Help::new("demo", text="Demo tool.", commands=[
    RichRequestCommand::Deploy,
  ])
  @help.check(h)
  let src = h.request_source(rewrite="demo gen")
  assert_true(src.contains("  Deploy(DeployVerb)\n"), msg=src)
  assert_true(
    src.contains(
      "  Push(count~ : Int32, tag~ : String, mode~ : Mode, note~ : String?, items~ : Array[String])\n",
    ),
    msg=src,
  )
  assert_true(src.contains("@help.nullable(note)"), msg=src)
  assert_true(src.contains("count=fields.or(\"count\", 5)"), msg=src)
  assert_true(src.contains("tag=fields.or(\"tag\", \"v1\")"), msg=src)
  assert_true(src.contains("note=fields.optional(\"note\")"), msg=src)
}

///|
enum BadFieldsCommand {
  NoReq
  Broken
}

///|
impl @help.Command for BadFieldsCommand with fn help(self) {
  match self {
    NoReq =>
      @help.CommandHelp::new(
        "noreq",
        group="Run by the agent",
        text="Not a request.",
        request=false,
        args=[@help.Arg::option("x", help="Stray field.", field=Text)],
      )
    Broken =>
      @help.CommandHelp::new(
        "broken",
        group="Run by the agent",
        text="Misconfigured fields.",
        args=[
          @help.Arg::positional("verb", help="Action.", values=[
            ("run", "Runs it."),
          ]),
          @help.Arg::flag("bad-flag", help="Flag with Text.", field=Text),
          @help.Arg::option("bad-opt", help="Option with Switch.", field=Switch),
          @help.Arg::option(
            "bad-list",
            help="Non-repeatable List.",
            field=List(Text),
          ),
          @help.Arg::option(
            "cmd-key",
            help="Reserved command key.",
            field=Text,
            key="command",
          ),
          @help.Arg::option(
            "ghost-verb",
            help="Unknown verb target.",
            field=Text,
            verbs=["nope"],
          ),
          @help.Arg::option(
            "first",
            help="First verb-scoped key.",
            field=Text,
            key="dup",
            verbs=["run"],
          ),
          @help.Arg::option(
            "second",
            help="Second verb-scoped key.",
            field=Text,
            key="dup",
            verbs=["run"],
          ),
        ],
      )
  }
}

///|
test "check reports invalid request field declarations" {
  let h = @help.Help::new("demo", text="Demo tool.", commands=[
    BadFieldsCommand::NoReq,
    BadFieldsCommand::Broken,
  ])
  let faults = try {
    @help.check(h)
    None
  } catch {
    @help.Faults(faults) => Some(faults)
  }
  assert_eq(
    faults,
    Some([
      "`--x <x>` of `demo noreq` declares a field, and the command is no request",
      "`--bad-flag` of `demo broken`: a flag's field, and only a flag's, is `Switch`",
      "`--bad-opt <bad-opt>` of `demo broken`: a flag's field, and only a flag's, is `Switch`",
      "`--bad-list <bad-list>` of `demo broken`: a `List` field is a repeatable option's",
      "`--cmd-key <cmd-key>` of `demo broken`: its key `command` is the request's tag",
      "`--ghost-verb <ghost-verb>` of `demo broken`: no verb `nope`; its verbs are `run`",
      "`--second <second>` of `demo broken`: a second field `dup`",
    ]),
  )
}

///|
#derive(Eq, Debug)
struct NeedDecoded {
  name : String
}

///|
impl @json.FromJson for NeedDecoded with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  ignore(fields.command())
  let name : String = fields.need("name")
  fields.end()
  { name, }
}

///|
test "Fields rejects non-object requests, missing command, and missing required keys" {
  let bad_shape = try {
    let _ : NeedDecoded = @json.from_json(Json::array([]))
    None
  } catch {
    e => Some(e.to_string())
  }
  match bad_shape {
    Some(msg) =>
      assert_true(
        msg.contains("a request is an object naming its `command`"),
        msg~,
      )
    None => fail("expected error for non-object JSON")
  }

  let no_command = try {
    let _ : NeedDecoded = @json.from_json(Json::object({}))
    None
  } catch {
    e => Some(e.to_string())
  }
  match no_command {
    Some(msg) =>
      assert_true(
        msg.contains("a request is an object naming its `command`"),
        msg~,
      )
    None => fail("expected error for missing command")
  }

  let no_name = try {
    let _ : NeedDecoded = @json.from_json(@help.tagged("status", []))
    None
  } catch {
    e => Some(e.to_string())
  }
  match no_name {
    Some(msg) => assert_true(msg.contains("the request names no `name`"), msg~)
    None => fail("expected error for missing required key")
  }
}

///|
enum JsonModeCommand {
  Plain
  Streamed
  AlwaysJson
}

///|
impl @help.Command for JsonModeCommand with fn help(self) {
  match self {
    Plain =>
      @help.CommandHelp::new(
        "plain",
        group="Run by the agent",
        text="Plain command.",
      )
    Streamed =>
      @help.CommandHelp::new(
        "streamed",
        group="Run by the agent",
        text="Streaming command.",
        stream=true,
      )
    AlwaysJson =>
      @help.CommandHelp::new(
        "always",
        group="Run by the agent",
        text="Always JSON command.",
        json=true,
      )
  }
}

///|
test "shared --json flag is appended, names stream/json commands, rejects hand-declared --json, and drives Help::json" {
  let plain_only = @help.Help::new("demo", text="Demo tool.", commands=[
    JsonModeCommand::Plain,
  ])
  let plain_page = plain_only.command_help("plain")
  assert_true(
    plain_page.contains(
      "- `--json`: Answer the command's one JSON object, for a program to parse, in place of words.\n",
    ),
    msg=plain_page,
  )

  let mixed = @help.Help::new("demo", text="Demo tool.", commands=[
    JsonModeCommand::Plain,
    JsonModeCommand::Streamed,
    JsonModeCommand::AlwaysJson,
  ])
  @help.check(mixed)
  let mixed_page = mixed.command_help("plain")
  assert_true(
    mixed_page.contains(
      "These answer JSON with or without it: `streamed`, `always`.",
    ),
    msg=mixed_page,
  )

  assert_eq(mixed.json(["plain"]), false)
  assert_eq(mixed.json(["plain", "--json"]), true)
  assert_eq(mixed.json(["streamed"]), true)
  assert_eq(mixed.json(["always"]), true)
  assert_eq(mixed.json(["plain", "--bad"]), false)
  assert_eq(mixed.json(["plain", "--bad", "--json"]), true)
  assert_eq(mixed.json(["always", "--bad"]), true)
  assert_eq(mixed.json(["plain", "--", "--json"]), false)

  let hand = @help.Help::new(
    "demo",
    text="Demo tool.",
    args=[@help.Arg::flag("json", help="Manual json.")],
    commands=[JsonModeCommand::Plain],
  )
  let faults = try {
    @help.check(hand)
    None
  } catch {
    @help.Faults(faults) => Some(faults)
  }
  assert_eq(
    faults,
    Some([
      "`--json` of `demo` is declared by hand: it is the help library's shared flag, so remove the declaration and read it with `Help::json`",
    ]),
  )
}

///|
test "words leaves empty lines empty inside indented multiline strings and formats edge values" {
  assert_eq(
    @help.words(
      Json::object({
        "note": Json::string("first\n\nsecond\n"),
        "empty": Json::string(""),
        "items": Json::array([]),
        "none": Json::null(),
      }),
    ),
    "note:\n  first\n\n  second\nempty: \"\"\nitems: none\nnone: none",
  )
  assert_eq(
    @help.words(Json::object({ "error": Json::string("bad") })),
    "error: bad",
  )
  assert_eq(
    @help.words(
      Json::object({
        "error": Json::string("bad"),
        "faults": Json::array([Json::number(1.0)]),
      }),
    ),
    "error: bad\nfaults:\n  - 1",
  )
  assert_eq(@help.words(Json::string("plain")), "plain")
}
