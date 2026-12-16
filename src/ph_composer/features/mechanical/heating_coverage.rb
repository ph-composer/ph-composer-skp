# frozen_string_literal: true

module PhComposer
  module Mechanical
    # Who covers a Building Segment's space heating, worked out over plain values so the export, the preflight and the
    # Blended result give the same shares and the same findings (context/CONTRACTS.md, "Heating coverage"). METr sums
    # the space heating coverage of a Segment's devices and calculates only when it is 1.
    #
    # Each Electric Heater counts once in each Segment it serves, however many of its Zones it serves, as PHX keys one
    # device. The blended heat pump takes what they leave, or the share entered in the Segment's settings.
    module HeatingCoverage
      # `electric_heaters` is their summed coverage, `automatic` what they leave, `entered` the share set on the
      # Segment or nil, `heat_pump` the share its blend exports (nil when none exports), and `total` the sum METr reads.
      Row = Struct.new(:segment, :segment_id, :electric_heaters, :automatic, :entered, :heat_pump, :total,
                       keyword_init: true)
      # Shares are summed as the decimals they were entered as and kept to this many places, so 0.1 and 0.2 leave 0.7
      # and not the nearest binary remainder. It is as fine as a double holds near 1, since each share exports
      # unrounded: a coarser sum would read 1 where METr's does not.
      DECIMALS = 15

      module_function

      # Each exported Segment's summed Electric Heater coverage by name. `zones` are the exported ExportZones and
      # `pairs` ElectricHeaterPlan's.
      def electric_heaters(zones, pairs)
        segment_of = zones.to_h { |zone| [zone.id, zone.segment] }
        pairs.group_by { |pair| segment_of.fetch(pair.fetch("zone_id")) }.transform_values do |rows|
          sum(rows.uniq { |row| row.fetch("item_id") }.map { |row| row.fetch("percent_coverage") })
        end
      end

      def sum(shares)
        shares.sum(0r) { |share| share.to_s.to_r }.round(DECIMALS).to_f
      end

      # What heaters covering `electric_heaters` leave, 0 when they cover it all or more.
      def automatic(electric_heaters)
        [sum([1.0, -electric_heaters]), 0.0].max
      end

      # The share a Segment's blended heat pump covers: the one entered, else the automatic one.
      def heat_pump(electric_heaters, entered)
        entered || automatic(electric_heaters)
      end

      # One Segment's row. `heat_pump` says whether its blend exports.
      def row(segment:, segment_id:, electric_heaters:, entered:, heat_pump:)
        share = heat_pump ? heat_pump(electric_heaters, entered) : nil
        Row.new(:segment => segment, :segment_id => segment_id, :electric_heaters => electric_heaters,
                :automatic => automatic(electric_heaters), :entered => entered, :heat_pump => share,
                :total => sum([electric_heaters, share || 0.0]))
      end

      # A warning for each Segment whose coverage is not 100%, and for one whose heaters leave its heat pump nothing
      # when no share was entered. Neither blocks. A Segment with no heating device has no row and no finding.
      def findings(rows)
        rows.filter_map do |row|
          message = if row.total != 1.0 then mismatch(row)
                    elsif row.heat_pump&.zero? && row.entered.nil? then nothing_left(row)
                    end
          next unless message

          ExportZones::Finding.new(:code => Codes::SEGMENT_HEATING_COVERAGE, :record_id => row.segment_id,
                                   :blocks => false, :message => message)
        end
      end

      def mismatch(row)
        parts = []
        if row.heat_pump
          parts << "its heat pump #{percent(row.heat_pump)}#{' as entered' if row.entered}"
        end
        parts << "its electric heaters #{percent(row.electric_heaters)}" if row.electric_heaters.positive?
        "Building Segment #{row.segment} has #{percent(row.total)} of its space heating covered" \
          "#{": #{parts.join(' and ')}" unless parts.empty?}. METr calculates only at 100%. #{remedy(row)}"
      end

      def remedy(row)
        unless row.heat_pump
          return "Change its Electric Heaters' Coverage so they add up to 100%, or serve its Zones with a heat pump."
        end
        return "Lower its Electric Heaters' Coverage." if row.electric_heaters > 1.0

        "Enter #{percent(row.automatic)} as its heat pump's heating coverage, or leave that blank."
      end

      def nothing_left(row)
        "Building Segment #{row.segment}'s electric heaters cover 100% of its space heating, so its heat pump " \
          "exports with none. Lower its Electric Heaters' Coverage if the heat pump heats it."
      end

      # A share as a percentage with every decimal it has, so one typed back gives the same share: 25%, 33.3%.
      def percent(share)
        "#{format("%.#{DECIMALS - 2}f", share.to_s.to_r * 100).sub(/\.?0+\z/, '')}%"
      end

      # A row as the Blended result carries it.
      def read(row)
        { "electric_heaters" => row.electric_heaters, "automatic" => row.automatic, "entered" => row.entered,
          "heat_pump" => row.heat_pump, "total" => row.total }
      end
    end
  end
end
