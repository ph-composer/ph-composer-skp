# frozen_string_literal: true

require_relative "../placement/fit"
require_relative "../placement/outline_index"

module PhComposer
  module Windows
    module Units
      # Plans a list of Windows to write together, all or none. A row that refuses does not stop the others
      # being checked, so one refusal names every row that cannot be written and why.
      #
      #   batch = Batch.new(rows)
      #   batch.plan { |row| ... }      # what the row becomes: anything with `geometry` (its host) and `outline_m`
      #   batch.check_fit(outsiders_m)  # each on its host, clear of the other Windows and of each other
      #   batch.planned!                # every row planned, in order, or the one refusal
      class Batch
        # The most rows one call takes. An agent's reply is refused whole over Pages::REPLY_BYTES (24 KiB), and
        # both a full list of placed references and a full list of refusals fit that at this length
        # (tests/ruby/window_unit_batch_test.rb).
        LIMIT = 100
        NOTHING_WRITTEN = " #{Outcome::NOTHING_WRITTEN}".freeze

        def initialize(rows)
          @rows = rows
          @planned = {}
          @outlined = {}
          @refused = {}
        end

        def plan
          @rows.each_with_index { |row, index| refusing(index) { @planned[index] = yield(row) } }
          @outlined = @planned.dup
        end

        # `outsiders_m` are the outlines of the Windows outside the list, keyed by occurrence path.
        def check_fit(outsiders_m)
          outsiders = Placement::OutlineIndex.new(outsiders_m)
          @planned.to_a.each do |index, item|
            refusing(index) do
              Placement::Fit.check!(item.geometry, item.outline_m,
                                    :existing_polygons_m => outsiders.near(item.outline_m))
            end
          end
          refuse_overlapping_rows
        end

        def planned!
          raise refusal unless @refused.empty?

          @planned.values
        end

        private

        def refusing(index)
          yield
        rescue CodedError => error
          @planned.delete(index)
          @refused[index] = error
        end

        # Both rows of an overlapping pair are refused, since either may be the one to change. A row already
        # refused for its fit still counts, so the row it overlaps is named too.
        def refuse_overlapping_rows
          outlines = Placement::OutlineIndex.new(@outlined.transform_values(&:outline_m))
          clashes = @planned.filter_map do |index, item|
            other = outlines.keys_near(item.outline_m, :except => index).find do |key|
              Placement::Fit.overlap?(item.geometry, item.outline_m, @outlined.fetch(key).outline_m)
            end
            [index, other] if other
          end
          clashes.each do |index, other|
            refusing(index) do
              raise CodedError.new("window.overlap", "The Window outline overlaps another one in this list.",
                                   "overlaps" => other)
            end
          end
        end

        # One row alone refuses as itself. The code of a longer list is its first refused row's.
        def refusal
          first = @refused.min_by(&:first).last
          message = first.message
          if @rows.length > 1
            message = "#{@refused.length} of #{@rows.length} Windows were refused, so none was written. " \
                      "The first: #{message}"
          end
          CodedError.new(first.code, message, "refused" => @refused.sort_by(&:first).map { |row| refused_row(*row) })
        end

        def refused_row(index, error)
          row = { "index" => index, "code" => error.code, "message" => error.message.delete_suffix(NOTHING_WRITTEN) }
          overlaps = error.detail.is_a?(Hash) ? error.detail["overlaps"] : nil
          overlaps ? row.merge("overlaps" => overlaps) : row
        end
      end
    end
  end
end
