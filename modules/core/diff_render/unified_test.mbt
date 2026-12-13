///|
test "unified diff is empty for identical input" {
  assert_eq(@diff_render.render_unified_diff("a.mbt", "fn f {}", "fn f {}"), "")
}

///|
test "unified diff emits a/b headers and one hunk" {
  let old = "fn f() {\n  old()\n}\n"
  let new = "fn f() {\n  new()\n}\n"
  let diff = @diff_render.render_unified_diff("src/a.mbt", old, new)
  assert_true(diff.has_prefix("--- a/src/a.mbt\n+++ b/src/a.mbt\n"))
  assert_true(diff.contains("@@ -1,3 +1,3 @@"))
  assert_true(diff.contains("\n-  old()\n"))
  assert_true(diff.contains("\n+  new()\n"))
  assert_true(diff.contains("\n   fn f() {\n") || diff.contains(" fn f() {\n"))
}

///|
test "unified diff keeps three lines of context" {
  let old = "l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\n"
  let new = "l1\nl2\nl3\nl4\nX5\nl6\nl7\nl8\n"
  let diff = @diff_render.render_unified_diff("f.txt", old, new)
  assert_true(diff.contains(" l2\n"))
  assert_true(diff.contains(" l3\n"))
  assert_true(diff.contains(" l4\n"))
  assert_true(diff.contains(" l6\n"))
  assert_true(diff.contains(" l7\n"))
  assert_true(diff.contains(" l8\n"))
  assert_false(diff.contains(" l1\n"))
}

///|
test "unified diff with custom context zero" {
  let diff = @diff_render.render_unified_diff(
    "f.txt",
    "a\nb\nc\n",
    "a\nB\nc\n",
    context=0,
  )
  assert_true(diff.contains("@@ -2 +2 @@"))
  assert_false(diff.contains(" a\n"))
}

///|
test "unified diff handles CRLF without mixing line endings" {
  let old = "a\r\nb\r\nc\r\n"
  let new = "a\r\nB\r\nc\r\n"
  let diff = @diff_render.render_unified_diff("win.txt", old, new)
  assert_true(diff.contains("-b\r\n"))
  assert_true(diff.contains("+B\r\n"))
}

///|
test "unified diff handles missing trailing newline" {
  let diff = @diff_render.render_unified_diff("f.txt", "a\nb", "a\nc")
  assert_true(diff.contains("-b\n"))
  assert_true(diff.contains("+c\n"))
}

///|
test "reverse unified diff swaps sides" {
  let diff = @diff_render.render_reverse_unified_diff("f.txt", "a\n", "b\n")
  assert_true(diff.contains("-b\n"))
  assert_true(diff.contains("+a\n"))
}

///|
test "ansi rendering colors additions and deletions" {
  let plain = "--- a/f\n+++ b/f\n@@ -1 +1 @@\n-old\n+new\n"
  let ansi = @diff_render.render_ansi_diff(plain)
  assert_true(ansi.contains("\u{1b}[1m--- a/f\u{1b}[0m"))
  assert_true(ansi.contains("\u{1b}[1m+++ b/f\u{1b}[0m"))
  assert_true(ansi.contains("\u{1b}[36m@@ -1 +1 @@\u{1b}[0m"))
  assert_true(ansi.contains("\u{1b}[31m-old\u{1b}[0m"))
  assert_true(ansi.contains("\u{1b}[32m+new\u{1b}[0m"))
}

///|
test "ansi rendering preserves line count" {
  let plain = @diff_render.render_unified_diff("f.txt", "a\nb\n", "a\nc\n")
  let ansi = @diff_render.render_ansi_diff(plain)
  let plain_lines = plain.split("\n").count()
  let ansi_lines = ansi.split("\n").count()
  assert_eq(plain_lines, ansi_lines)
}
