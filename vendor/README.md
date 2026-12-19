# Local Bundler cache (`vendor/`)

This folder holds only `vendor/bundle/` (gitignored by [`.gitignore`](../.gitignore)): local
development-only Ruby gems (`rubocop`, `rbs`, `rbs-inline`, `steep` from [`Gemfile`](../Gemfile)),
installed here by `bundle install` via [`.bundle/config`](../.bundle/config)
(`BUNDLE_PATH: "vendor/bundle"`) so dev linters stay isolated from the system or rbenv gemset.

Nothing in root `vendor/` ships in `dist/ph_composer.rbz`. The shipped Pyodide runtime and pinned
Python wheels live under `src/ph_composer/vendor/`.
