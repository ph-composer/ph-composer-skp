# Tests

The offline suites, grouped by language. `make test` runs all three.

| Path | Holds | Run the whole suite | Run named files |
| --- | --- | --- | --- |
| [`ruby/`](ruby/) | Minitest files, `*_test.rb` | `rbenv exec ruby -Itests tests/parallel_tests.rb` | `make test-ruby T="tests/ruby/<name>_test.rb"` |
| [`js/`](js/) | Node test files for the panel and its tools, `*_test.js` | Part of `make test` | `make test-js T="tests/js/<name>_test.js"` |
| [`python/`](python/) | pytest files, `test_*.py` | `uv run pytest` | `uv run pytest tests/python/test_<name>.py` |
| [`support/`](support/.index.md) | SketchUp and DOM test doubles and shared helpers | | |
| [`fixtures/`](fixtures/) | Synthetic inputs and generated goldens, rewritten by `make fixtures` | | |

Three Ruby files stay at this level because every Ruby test shares them:

- [`test_helper.rb`](test_helper.rb) loads the extension against the SketchUp double. A test requires it
  as `../test_helper`.
- [`parallel_tests.rb`](parallel_tests.rb) runs the Ruby suite in several processes. It refuses a Ruby or
  JavaScript test file outside its language's folder.
- [`all_tests.rb`](all_tests.rb) runs the Ruby suite in one process, for coverage and order-dependent failures.

Put a new Ruby test directly in `ruby/` and a new JavaScript test directly in `js/`. Run JavaScript tests
through `make`, which applies the memory and time limits. See the
[development guide](../docs/DEVELOPMENT.md) for optional inputs, fixtures and coverage.
