# frozen_string_literal: true

module PhComposer
  # An authoritative refresh has run every section. Transfer only different outcomes, using one
  # contiguous splice for an opted-in list whose other outcome fields still agree with the base.
  module PanelSectionChanges
    module_function

    def between(declarations, previous, current, revision)
      changed = {}
      splices = {}
      declarations.each do |section|
        before = previous.fetch(section.name)
        after = current.fetch(section.name)
        splice = nil
        if after["revision"] == revision
          next if same_other_fields?(before, after, "revision")

          splice = row_splice(section.row_field, before, after)
        end
        if splice
          splices[section.name] = splice
        else
          changed[section.name] = after
        end
      end
      [changed, splices]
    end

    def row_splice(field, before, after)
      return unless field && before["status"] == "completed" && after["status"] == "completed"

      old_rows, new_rows = comparable_rows(field, before, after)
      return unless old_rows

      shorter = [old_rows.length, new_rows.length].min
      start = equal_prefix(old_rows, new_rows, shorter)
      tail = equal_suffix(old_rows, new_rows, shorter - start)
      return if start.zero? && tail.zero?

      { "field" => field, "start" => start, "remove" => old_rows.length - start - tail,
        "rows" => new_rows.slice(start, new_rows.length - start - tail) }
    end

    def comparable_rows(field, before, after)
      return unless same_other_fields?(before, after, "value", "revision")

      old_value = before["value"]
      new_value = after["value"]
      return unless old_value.is_a?(Hash) && new_value.is_a?(Hash)

      old_rows = old_value[field]
      new_rows = new_value[field]
      return unless old_rows.is_a?(Array) && new_rows.is_a?(Array)
      return unless same_other_fields?(old_value, new_value, field)

      [old_rows, new_rows]
    end

    def same_other_fields?(before, after, *omitted)
      before.size == after.size && before.all? do |key, value|
        omitted.include?(key) || (after.key?(key) && value.eql?(after[key]))
      end
    end

    def equal_prefix(before, after, limit)
      index = 0
      index += 1 while index < limit && before[index].eql?(after[index])
      index
    end

    def equal_suffix(before, after, limit)
      count = 0
      count += 1 while count < limit && before[-count - 1].eql?(after[-count - 1])
      count
    end
  end
end
