# Vendored `tree-sitter-javascript@0.25.0`

Upstream Mooncakes package `tree-sitter-javascript`, trimmed to the files the adapter uses:

  binding.mbt            the `language*()` entry points
  language*_tables.mbt   the embedded parser tables they decode
  LICENSE                the upstream licence, verbatim

and patched: upstream writes `e.to_string()` on a `CompactError` that carries
only a `Show` impl, and moonc 1.0-rc1 does not promote a trait method into a
method call. The line is now `Show::to_string(e)`.

This is vendored because the registry builds a published package from source
with its dependencies as published, and that build has no patch step.

Regenerate with:

    python3 scripts/vendor_grammars.py

Upstream licence: `LICENSE` in this directory.
