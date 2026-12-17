# frozen_string_literal: true

require_relative "../../../core/errors"
require_relative "../../../core/face_geometry"

module PhComposer
  module Windows
    module Placement
      # The Unit outlines a read tests each Unit against, narrowed to those that could overlap it. `Fit` finds
      # an overlap only between outlines within FaceGeometry::QUANTUM_M of one host plane whose projections
      # share a point. Lifted back off the plane, that point lies in each outline's convex hull, and the two
      # lifts differ by at most twice that tolerance along the normal. So the boxes round two overlapping
      # outlines always meet once each is padded by PAD_M, and an outline `near` leaves out cannot overlap.
      # Built once per read or batch step, so each Unit's test no longer reads every other Unit's.
      #
      #   index = OutlineIndex.new({ [12, 40] => outline_m, [12, 41] => other_m })
      #   index.near(outline_m, :except => [12, 40]) # => [other_m] when their boxes meet
      class OutlineIndex
        # Padding on every box, far wider than the 2 * QUANTUM_M that two overlapping outlines can stand apart.
        PAD_M = 0.001
        # Grid cell edge, near one Window's width, so a Unit's box covers a few cells.
        CELL_M = 2.0
        # A box covering more cells than this (a scaled Unit, a very large outline) is kept in one list that
        # every query reads, so the cells it would cover are never enumerated.
        MAX_CELLS = 512

        Box = Struct.new(:min_m, :max_m, :keyword_init => true) do
          def meets?(other)
            3.times.all? { |axis| min_m[axis] <= other.max_m[axis] && other.min_m[axis] <= max_m[axis] }
          end
        end
        Entry = Struct.new(:position, :box, :outline_m, :keyword_init => true)

        # `outlines_m` maps each key (an occurrence path) to its world outline, points in metres.
        def initialize(outlines_m = {})
          @entries = {}
          @cells = {}
          @oversize = []
          outlines_m.each { |key, outline_m| add(key, outline_m) }
        end

        # Indexes one more outline under a key not yet indexed, so a batch can index each outline it plans as
        # it goes.
        def add(key, outline_m)
          raise ArgumentError, "#{key.inspect} is already indexed" if @entries.key?(key)

          box = box(outline_m)
          @entries[key] = Entry.new(:position => @entries.length, :box => box, :outline_m => outline_m)
          cells = cells(box)
          if cells
            cells.each { |cell| (@cells[cell] ||= []) << key }
          else
            @oversize << key
          end
          self
        end

        # The indexed outlines, other than `except`'s, whose padded box meets the padded box round `outline_m`,
        # in the order they were indexed.
        def near(outline_m, except: nil)
          keys_near(outline_m, :except => except).map { |key| @entries.fetch(key).outline_m }
        end

        # The keys of the same outlines.
        def keys_near(outline_m, except: nil)
          query = box(outline_m)
          cells = cells(query)
          keys = cells ? cells.flat_map { |cell| @cells.fetch(cell, []) }.concat(@oversize).uniq : @entries.keys
          found = keys.select { |key| key != except && @entries.fetch(key).box.meets?(query) }
          found.sort_by { |key| @entries.fetch(key).position }
        end

        private

        def box(outline_m)
          unless outline_m.is_a?(Array) && !outline_m.empty? && outline_m.all? { |point| point?(point) }
            raise CodedError.new("geometry.invalid", "A Unit outline needs finite three-coordinate points.")
          end

          Box.new(:min_m => 3.times.map { |axis| outline_m.map { |point| point[axis] }.min - PAD_M },
                  :max_m => 3.times.map { |axis| outline_m.map { |point| point[axis] }.max + PAD_M })
        end

        # The grid cells a box covers, or nil when they number more than MAX_CELLS.
        def cells(box)
          ranges = 3.times.map { |axis| (box.min_m[axis] / CELL_M).floor..(box.max_m[axis] / CELL_M).floor }
          return nil if ranges.map(&:size).inject(:*) > MAX_CELLS

          ranges[0].to_a.product(ranges[1].to_a, ranges[2].to_a)
        end

        def point?(point)
          point.is_a?(Array) && point.length == 3 && point.all? do |coordinate|
            (coordinate.is_a?(Integer) || coordinate.is_a?(Float)) && coordinate.to_f.finite?
          end
        end
      end
    end
  end
end
