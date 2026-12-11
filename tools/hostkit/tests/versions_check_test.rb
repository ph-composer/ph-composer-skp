# frozen_string_literal: true

require "test_helper"
require_relative "../versions_check"

class VersionsCheckTest < PhComposerTestCase
  Definition = Struct.new(:name, :group, :instances) do
    def group?
      group
    end
  end

  def test_names_only_group_definitions_placed_more_than_once
    definitions = [Definition.new("Storey", true, %i[a b]), Definition.new("Zone", true, %i[a]),
                   Definition.new("Window Type", false, %i[a b c])]

    assert_equal [{ "name" => "Storey", "instances" => 2 }],
                 PhComposerVersionsCheck.shared_group_definitions(definitions)
  end

  def test_summary_reports_the_median_and_spread
    assert_equal({ "median_ms" => 2.0, "min_ms" => 1.0, "max_ms" => 9.0, "runs" => 3 },
                 PhComposerVersionsCheck.summary([9.0, 1.0, 2.0]))
  end
end
