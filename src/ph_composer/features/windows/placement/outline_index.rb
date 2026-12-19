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
            min_m[0] <= other.max_m[0] && other.min_m[0] <= max_m[0] &&
              min_m[1] <= other.max_m[1] && other.min_m[1] <= max_m[1] &&
              min_m[2] <= other.max_m[2] && other.min_m[2] <= max_m[2]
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
          bounds = cell_bounds(box)
          if bounds
            cx0, cx1, cy0, cy1, cz0, cz1 = bounds
            cx0.upto(cx1) do |cx|
              plane_y = (@cells[cx] ||= {})
              cy0.upto(cy1) do |cy|
                plane_z = (plane_y[cy] ||= {})
                cz0.upto(cz1) do |cz|
                  (plane_z[cz] ||= []) << key
                end
              end
            end
          else
            @oversize << key
          end
          self
        end

        # The indexed outlines, other than `except`'s, whose padded box meets the padded box round `outline_m`,
        # in the order they were indexed.
        def near(outline_m, except: nil)
          keys = keys_near(outline_m, :except => except)
          return [] if keys.empty?

          keys.map { |key| @entries.fetch(key).outline_m }
        end

        # The keys of the same outlines.
        def keys_near(outline_m, except: nil)
          query = box(outline_m)
          bounds = cell_bounds(query)
          return scan_all(query, except) unless bounds

          found = nil
          first_bucket = nil
          seen = nil
          cx0, cx1, cy0, cy1, cz0, cz1 = bounds
          cx0.upto(cx1) do |cx|
            plane_y = @cells[cx]
            next unless plane_y

            cy0.upto(cy1) do |cy|
              plane_z = plane_y[cy]
              next unless plane_z

              cz0.upto(cz1) do |cz|
                bucket = plane_z[cz]
                next unless bucket

                if first_bucket.nil?
                  first_bucket = bucket
                elsif seen.nil?
                  seen = seed_seen(first_bucket, except)
                end
                found = collect_hits(bucket, query, except, found, seen)
              end
            end
          end
          found = collect_hits(@oversize, query, except, found, nil) unless @oversize.empty?
          return [] unless found

          found.sort_by! { |key| @entries.fetch(key).position } if found.length > 1
          found
        end

        private

        def scan_all(query, except)
          found = nil
          @entries.each do |key, entry|
            next unless key != except && entry.box.meets?(query)

            (found ||= []) << key
          end
          found || []
        end

        def seed_seen(bucket, except)
          seen = {}
          i = 0
          while i < bucket.length
            key = bucket[i]
            i += 1
            seen[key] = true unless key == except
          end
          seen
        end

        def collect_hits(bucket, query, except, found, seen)
          i = 0
          while i < bucket.length
            key = bucket[i]
            i += 1
            next if key == except

            if seen
              next if seen.key?(key)

              seen[key] = true
            end
            next unless @entries.fetch(key).box.meets?(query)

            (found ||= []) << key
          end
          found
        end

        def box(outline_m)
          unless outline_m.is_a?(Array) && !outline_m.empty? && point?(outline_m[0])
            raise CodedError.new("geometry.invalid", "A Unit outline needs finite three-coordinate points.")
          end

          first = outline_m[0]
          min_x = max_x = first[0]
          min_y = max_y = first[1]
          min_z = max_z = first[2]
          i = 1
          while i < outline_m.length
            point = outline_m[i]
            unless point?(point)
              raise CodedError.new("geometry.invalid", "A Unit outline needs finite three-coordinate points.")
            end

            px = point[0]
            py = point[1]
            pz = point[2]
            min_x = px if px < min_x
            max_x = px if px > max_x
            min_y = py if py < min_y
            max_y = py if py > max_y
            min_z = pz if pz < min_z
            max_z = pz if pz > max_z
            i += 1
          end
          Box.new(:min_m => [min_x - PAD_M, min_y - PAD_M, min_z - PAD_M],
                  :max_m => [max_x + PAD_M, max_y + PAD_M, max_z + PAD_M])
        end

        # The grid cell bounds a box covers, or nil when they number more than MAX_CELLS.
        def cell_bounds(box)
          min_m = box.min_m
          max_m = box.max_m
          cx0 = (min_m[0] / CELL_M).floor
          cx1 = (max_m[0] / CELL_M).floor
          cy0 = (min_m[1] / CELL_M).floor
          cy1 = (max_m[1] / CELL_M).floor
          cz0 = (min_m[2] / CELL_M).floor
          cz1 = (max_m[2] / CELL_M).floor
          return nil if (cx1 - cx0 + 1) * (cy1 - cy0 + 1) * (cz1 - cz0 + 1) > MAX_CELLS

          [cx0, cx1, cy0, cy1, cz0, cz1]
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
