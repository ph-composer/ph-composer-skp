# frozen_string_literal: true

# Pure checks the building-versions fixture and measurement share. No SketchUp call, so the offline
# suite loads it directly.
module PhComposerVersionsCheck
  module_function

  # Every Group definition placed more than once, as `{ "name", "instances" }`. A Ruby copy of a Group
  # leaves the Groups nested in it sharing their definitions with the original
  # (context/SKETCHUP_HOST_BEHAVIOR.md), and a file with shared definitions understates what a full
  # copy costs, so the fixture refuses to save and the measurement refuses to time while this is not
  # empty. Component definitions are left out on purpose: every Window Unit of one Type shares one
  # drawing, as it does in a user's file.
  def shared_group_definitions(definitions)
    definitions.select(&:group?).filter_map do |definition|
      count = definition.instances.length
      { "name" => definition.name, "instances" => count } if count > 1
    end
  end

  # Median, minimum and maximum of a list of milliseconds, rounded to 0.1 ms, with the run count.
  def summary(values)
    raise ArgumentError, "No runs to summarize." if values.empty?

    sorted = values.sort
    middle = sorted.length / 2
    median = sorted.length.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0
    { "median_ms" => median.round(1), "min_ms" => sorted.first.round(1), "max_ms" => sorted.last.round(1),
      "runs" => sorted.length }
  end
end
