# frozen_string_literal: true

# Developer lint and static type-checking tools only. Nothing here ships in `dist/ph_composer.rbz`,
# and `make test` stays dependency-free so the offline suite runs on a checkout with no Bundler at all.
source "https://rubygems.org"

# Pinned, not floated: `Gemfile.lock` has to resolve and run on Ruby 3.2.2, what SketchUp 2026, the
# floor, embeds, and on 3.4.9, what SketchUp 2027 embeds. RuboCop 1.91.0 supports
# `TargetRubyVersion: 3.2`. The upgrade's checks are recorded in planning/archive/rubocop-layout.md.
gem "rubocop", "1.91.0"
gem "rbs", "4.1.3"
gem "rbs-inline", "0.14.0"
gem "steep", "2.0.0"
