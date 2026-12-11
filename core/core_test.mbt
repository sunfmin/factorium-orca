///|
test "exit codes are 0 for answers, 2 for usage, 1 for backend" {
  assert_eq(@core.Answer::Ok.exit_code().get(), 0)
  assert_eq(@core.Answer::Doctor(findings=[]).exit_code().get(), 0)
  assert_eq(@core.Answer::usage("bad").exit_code().get(), 2)
  assert_eq(@core.Answer::backend("boom").exit_code().get(), 1)
}

///|
test "answer json round-trip" {
  let samples : Array[@core.Answer] = [
    Doctor(findings=[{ finding: "missing", fix: "install", }]),
    Ok,
    WorktreeCreated(path="/tmp/wt"),
    Worktrees(worktrees=[
      { identity: "r1::/tmp/wt", path: "/tmp/wt", name: "w1", comment: "c1", },
    ]),
    TerminalOpened(handle="term-1"),
    Delivered(delivery="submitted"),
    ScreenRunning(lines=["a", "b"]),
    ScreenExited,
    Terminals(terminals=[{ handle: "term-1", title: "web#1", }]),
    @core.Answer::usage("bad"),
    @core.Answer::backend("failed"),
  ]
  for sample in samples {
    let parsed : @core.Answer = @json.from_json(ToJson::to_json(sample))
    assert_eq(parsed, sample)
  }
}

///|
test "parse_positive validates integers" {
  assert_eq(@core.parse_positive("", 60), Some(60))
  assert_eq(@core.parse_positive("15", 60), Some(15))
  assert_eq(@core.parse_positive("0", 60), None)
  assert_eq(@core.parse_positive("-1", 60), None)
  assert_eq(@core.parse_positive("abc", 60), None)
}
