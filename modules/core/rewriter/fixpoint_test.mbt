///|
fn run_fixpoint(
  source : String,
  rules : Array[@matcher.CompiledRule],
  config : @rewriter.FixpointConfig,
) -> @rewriter.RewriteOutcome {
  @rewriter.rewrite_fixpoint(
    RwMock::new(),
    @utf8.encode(source),
    rules,
    config,
  ) catch {
    e => abort("fixpoint failed: " + Show::to_string(e))
  }
}

///|
test "nested matches compose in a single fixpoint round" {
  let rules = [
    rw_compile(
      "sum",
      @rule.RuleNode::pattern("(add $X $Y)"),
      Some("(sum $X $Y)"),
    ),
  ]
  let outcome = run_fixpoint(
    "(add (add (add a b) c) d)",
    rules,
    @rewriter.FixpointConfig::default(),
  )
  assert_eq(outcome.iterations, 1)
  assert_eq(outcome.stop_reason, @rewriter.FixpointStopReason::Converged)
  assert_eq(@utf8.decode_lossy(outcome.output_bytes), "(sum (sum (sum a b) c) d)")
}

///|
test "cycle between two rules is detected" {
  let rules = [
    rw_compile("a-to-b", @rule.RuleNode::pattern("(a $X)"), Some("(b $X)")),
    rw_compile("b-to-a", @rule.RuleNode::pattern("(b $X)"), Some("(a $X)")),
  ]
  let outcome = run_fixpoint(
    "(a x)",
    rules,
    @rewriter.FixpointConfig::default(),
  )
  match outcome.stop_reason {
    @rewriter.CycleDetected(..) => ()
    other => abort("expected cycle, got " + Show::to_string(other))
  }
  assert_eq(@utf8.decode_lossy(outcome.output_bytes), "(b x)")
}

///|
test "growth bomb trips the size limit" {
  let rules = [
    rw_compile(
      "wrap",
      @rule.RuleNode::pattern("(expr $X)"),
      Some("(expr (expr $X))"),
    ),
  ]
  let config = {
    ..@rewriter.FixpointConfig::default(),
    max_growth_ratio: 1.01,
    min_growth_slack: 0,
    max_iterations: 16,
  }
  let outcome = run_fixpoint("(expr a)", rules, config)
  match outcome.stop_reason {
    @rewriter.GrowthLimitExceeded(..) => ()
    other => abort("expected growth limit, got " + Show::to_string(other))
  }
  assert_eq(@utf8.decode_lossy(outcome.output_bytes), "(expr a)")
}

///|
test "endless growth stops at max iterations" {
  let rules = [
    rw_compile(
      "wrap",
      @rule.RuleNode::pattern("(expr $X)"),
      Some("(expr (expr $X))"),
    ),
  ]
  let config = {
    ..@rewriter.FixpointConfig::default(),
    max_growth_ratio: 1000.0,
    min_growth_slack: 100000,
    max_iterations: 3,
  }
  let outcome = run_fixpoint("(expr a)", rules, config)
  match outcome.stop_reason {
    @rewriter.MaxIterationsReached(count) => assert_eq(count, 3)
    other => abort("expected max iterations, got " + Show::to_string(other))
  }
  assert_eq(outcome.iterations, 3)
}

///|
test "rejected edits are blacklisted to stop livelock" {
  let rules = [
    rw_compile(
      "break",
      @rule.RuleNode::pattern("(a $X)"),
      Some("(!bad $X)"),
    ),
  ]
  let outcome = run_fixpoint(
    "(a x)",
    rules,
    @rewriter.FixpointConfig::default(),
  )
  assert_eq(outcome.stop_reason, @rewriter.FixpointStopReason::Converged)
  assert_eq(@utf8.decode_lossy(outcome.output_bytes), "(a x)")
  assert_eq(outcome.rejected_edits.length(), 1)
  assert_eq(
    outcome.rejected_edits[0].tier,
    @tx.RejectTier::Tier1Syntax,
  )
  assert_eq(outcome.iterations, 0)
}

///|
test "no-match fixpoint reports converged with zero iterations" {
  let rules = [
    rw_compile("sum", @rule.RuleNode::pattern("(add $X $Y)"), Some("(sum $X $Y)")),
  ]
  let outcome = run_fixpoint(
    "(mul a b)",
    rules,
    @rewriter.FixpointConfig::default(),
  )
  assert_eq(outcome.stop_reason, @rewriter.FixpointStopReason::Converged)
  assert_false(outcome.changed)
  assert_eq(outcome.iterations, 0)
  assert_eq(@utf8.decode_lossy(outcome.output_bytes), "(mul a b)")
}
