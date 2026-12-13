///|
fn wrapper(
  name : String,
  prefix : String,
  suffix : String,
  target_kind : String,
  selector_path : Array[@cst.SelectorStep],
) -> @cst.ContextWrapper {
  @cst.ContextWrapper::new(
    name,
    prefix,
    suffix,
    Some(target_kind),
    selector_path,
  )
}

///|
/// The nine MoonBit context wrappers from `doc/04` §2.2.
pub fn moonbit_context_wrappers() -> Array[@cst.ContextWrapper] {
  [
    wrapper("mbt_expr", "", "", "expression", [
      @cst.SelectorStep::ByKind("expression"),
    ]),
    wrapper("mbt_top", "", "", "source_file", []),
    wrapper(
      "mbt_block_stmt",
      "fn __sg_ctx__() {\n  ",
      "\n}",
      "fn_decl",
      [
        @cst.SelectorStep::ByField("body"),
        @cst.SelectorStep::ByNamedIndex(0),
      ],
    ),
    wrapper(
      "mbt_attribute",
      "",
      "\nstruct __sg_s__ { x : Int }",
      "struct_decl",
      [@cst.SelectorStep::ByKind("attribute")],
    ),
    wrapper(
      "mbt_match_arm",
      "fn __sg_ctx__() { match __sg_x__ { ",
      " } }",
      "match_expr",
      [
        @cst.SelectorStep::ByField("arms"),
        @cst.SelectorStep::ByNamedIndex(0),
      ],
    ),
    wrapper(
      "mbt_pattern",
      "fn __sg_ctx__() { match __sg_x__ { ",
      " => () } }",
      "match_arm",
      [
        @cst.SelectorStep::ByField("arms"),
        @cst.SelectorStep::ByNamedIndex(0),
        @cst.SelectorStep::ByField("pattern"),
      ],
    ),
    wrapper("mbt_type", "type __sg_ctx__ = ", "", "type_alias", [
      @cst.SelectorStep::ByKind("type_name"),
    ]),
    wrapper(
      "mbt_args",
      "fn __sg_ctx__() { __sg_f__(",
      ") }",
      "call_expr",
      [@cst.SelectorStep::ByField("arguments")],
    ),
    wrapper(
      "mbt_params",
      "fn __sg_ctx__(",
      ") -> Unit {}",
      "fn_decl",
      [@cst.SelectorStep::ByField("params")],
    ),
  ]
}
