# frozen_string_literal: true

# Rubocop only. It is the one Ruby dependency this repo has, it is a developer tool rather than
# something the extension ships, and `make test` stays dependency-free so the offline suite runs
# on a checkout with no bundler at all.
source "https://rubygems.org"

# Pinned, not floated: `Gemfile.lock` has to resolve and run on Ruby 3.2.2, what SketchUp 2026, the
# floor, embeds. RuboCop 1.91.0 supports `TargetRubyVersion: 3.2`. The upgrade's checks are recorded
# in planning/archive/rubocop-layout.md.
gem "rubocop", "1.91.0"
