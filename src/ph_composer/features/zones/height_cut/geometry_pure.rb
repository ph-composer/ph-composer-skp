# frozen_string_literal: true

module PhComposer
  module Zones
    module HeightCut
      # Pure multi-height wall cutting and band-aware rejoin matching, in metres.
      #
      # Reuses Grade::WallLine, Grade::Pieces and Grade::Rejoin for the wall basis, trapezoid splitting, sliver
      # absorption, hole detection and polygon overlap. Unlike a grade cut, a height cut can split a wall at one
      # or more heights (for example, a floor band) and keeps every piece's boundary condition.
      module GeometryPure
        # One resulting piece in the wall's [u, w] plane. `band` is its zero-based band from bottom to top, or
        # nil when the wall stays whole.
        Shape = Struct.new(:band, :loops_uw, :area_m2, :keyword_init => true)
        # Outcome of cutting one wall outline at `heights_m`:
        # `status` is :cut, :whole, :hole_crossed or :wall_level.
        # `cut_lines_w` holds the w coordinate in the wall's plane of each height that actually split a piece.
        Result = Struct.new(:status, :basis, :shapes, :line_m, :cut_lines_w, :keyword_init => true)
        # One old piece of an earlier height cut, as `sources` reads it.
        Member = Struct.new(:band, :loops_uw, :keyword_init => true)
        # Whose record one new shape takes: `shape_index` indexes the new shapes, `member` the old pieces.
        Source = Struct.new(:shape_index, :member, :keeps_id, :keyword_init => true)

        module_function

        # Cuts the wall whose world loops (outer first) and unit normal are given at each height in `heights_m`
        # (world blue-axis metres).
        def cut(loops_m:, normal:, heights_m:)
          basis = Grade::WallLine.basis(normal, loops_m.fetch(0).fetch(0))
          unless basis
            return Result.new(:status => :wall_level, :basis => nil, :shapes => [], :line_m => 0.0,
                              :cut_lines_w => [])
          end

          wall_uw = loops_m.map { |loop| loop.map { |point| basis.project(point) } }
          whole = [Shape.new(:band => nil, :loops_uw => wall_uw, :area_m2 => PolygonOverlay.area(wall_uw))]
          sorted = heights_m.map(&:to_f).sort
          return Result.new(:status => :whole, :basis => basis, :shapes => whole, :line_m => 0.0,
                            :cut_lines_w => []) if sorted.empty?

          u_min, u_max = wall_uw.fetch(0).map(&:first).minmax
          bands, line_m, cut_lines_w = slice_bands(wall_uw, basis, u_min, u_max, sorted)
          if bands == :hole_crossed
            return Result.new(:status => :hole_crossed, :basis => basis, :shapes => [], :line_m => 0.0,
                              :cut_lines_w => [])
          end

          shapes = numbered_shapes(bands)
          if shapes.length <= 1
            return Result.new(:status => :whole, :basis => basis, :shapes => whole, :line_m => 0.0,
                              :cut_lines_w => [])
          end

          Result.new(:status => :cut, :basis => basis, :shapes => shapes, :line_m => line_m,
                     :cut_lines_w => cut_lines_w)
        end

        # Splits `remaining` from bottom to top at each sorted height within the wall's vertical extent,
        # collecting shapes below each cut as one band and carrying the shapes above to the next height.
        def slice_bands(wall_uw, basis, u_min, u_max, sorted_heights)
          w_min, w_max = wall_uw.fetch(0).map(&:last).minmax
          remaining = [wall_uw]
          bands = []
          total_line_m = 0.0
          cut_lines_w = []
          sorted_heights.each do |height_m|
            break if remaining.empty?

            w_m = (height_m - basis.origin[2]) / basis.w[2]
            next if w_m <= w_min + Grade::ROUNDOFF_M || w_m >= w_max - Grade::ROUNDOFF_M

            line = [[u_min, w_m], [u_max, w_m]]
            below = []
            above = []
            split_here = false
            remaining.each do |shape_uw|
              pieces = Grade::Pieces.call(shape_uw, line)
              return [:hole_crossed, 0.0, []] if pieces.kind == :hole_crossed

              below.concat(pieces.below)
              above.concat(pieces.above)
              if pieces.kind == :cut
                split_here = true
                total_line_m += pieces.line_m
              end
            end
            bands << below unless below.empty?
            cut_lines_w << w_m if split_here
            remaining = above
          end
          bands << remaining unless remaining.empty?
          [bands, total_line_m, cut_lines_w]
        end

        def numbered_shapes(bands)
          bands.each_with_index.flat_map do |band_shapes, band|
            band_shapes.map do |loops_uw|
              Shape.new(:band => band, :loops_uw => loops_uw, :area_m2 => PolygonOverlay.area(loops_uw))
            end
          end
        end

        # For each new shape, chooses the old member whose record it takes and whether it keeps that member's
        # Face id. When the band count is unchanged, shapes in each band pair one-to-one with old members in
        # the same band by area overlap, then horizontal span overlap and center proximity (so moving a floor
        # band keeps every leg's Face id and Assembly even when old and new bands do not overlap vertically).
        # When the band count changes or a cut is removed (`shape.band` nil), overlap across all old members
        # chooses the record, tie-breaking by the highest band and then area.
        def sources(shapes, members)
          new_bands = shapes.map(&:band).compact.uniq.length
          old_bands = members.map(&:band).compact.uniq.length
          same_band_count = new_bands.positive? && new_bands == old_bands
          overlaps_by_shape = shapes.map do |shape|
            members.map { |member| Grade::Rejoin.shared_area(shape.loops_uw, member.loops_uw) }
          end
          assigned = same_band_count ? match_same_bands(shapes, members, overlaps_by_shape) : {}
          claims = shapes.each_with_index.map do |shape, shape_index|
            overlaps = overlaps_by_shape[shape_index]
            member = assigned.fetch(shape_index) { source_member_any(members, overlaps) }
            [Source.new(:shape_index => shape_index, :member => member, :keeps_id => false),
             overlaps[member], shape.area_m2, shape.band || -1]
          end
          claims.group_by { |source, *_rest| source.member }.each_value do |group|
            group.max_by { |_source, overlap, area_m2, band| [overlap_key(overlap), area_m2, band] }
                 .first.keeps_id = true
          end
          claims.map(&:first)
        end

        def match_same_bands(shapes, members, overlaps_by_shape)
          assigned = {}
          shapes.each_with_index.group_by { |shape, _index| shape.band }.each do |band, band_shapes|
            band_members = members.each_index.select { |index| members[index].band == band }
            next if band_members.empty?

            used_members = {}
            remaining_shapes = []
            # Phase 1: every shape with positive area overlap in its band claims its highest-overlap member
            # directly, never overridden by a zero-overlap member.
            band_shapes.each do |shape, shape_index|
              overlaps = overlaps_by_shape[shape_index]
              overlapping = band_members.select { |member_index| overlaps[member_index].positive? }
              if overlapping.empty?
                remaining_shapes << [shape, shape_index]
              else
                chosen = overlapping.max_by do |member_index|
                  same_band_score(shape, members[member_index], overlaps[member_index])
                end
                assigned[shape_index] = chosen
                used_members[chosen] = true
              end
            end
            next if remaining_shapes.empty?

            # Phase 2: disjoint moves (zero area overlap). When the remaining counts match, pair left-to-right
            # by horizontal center so parallel diagonal legs preserve their correspondence; otherwise score by
            # horizontal span overlap and center proximity.
            unused_members = band_members.reject { |member_index| used_members.key?(member_index) }
            if remaining_shapes.length == unused_members.length
              ordered_shapes = remaining_shapes.sort_by { |shape, _index| u_center(shape.loops_uw) }
              ordered_members = unused_members.sort_by { |member_index| u_center(members[member_index].loops_uw) }
              ordered_shapes.zip(ordered_members).each do |(_shape, shape_index), member_index|
                assigned[shape_index] = member_index
              end
            else
              pool = unused_members.empty? ? band_members : unused_members
              remaining_shapes.each do |shape, shape_index|
                assigned[shape_index] = pool.max_by do |member_index|
                  same_band_score(shape, members[member_index], 0.0)
                end
              end
            end
          end
          assigned
        end

        def same_band_score(shape, member, area_overlap)
          s_min, s_max = u_span(shape.loops_uw)
          m_min, m_max = u_span(member.loops_uw)
          u_overlap = [[s_max, m_max].min - [s_min, m_min].max, 0.0].max
          u_dist = (((s_min + s_max) / 2.0) - ((m_min + m_max) / 2.0)).abs
          [overlap_key(area_overlap), overlap_key(u_overlap), -overlap_key(u_dist),
           Grade::Rejoin.area(member.loops_uw)]
        end

        def u_center(loops_uw)
          s_min, s_max = u_span(loops_uw)
          (s_min + s_max) / 2.0
        end

        def u_span(loops_uw)
          loops_uw.fetch(0).map(&:first).minmax
        end

        def overlap_key(value)
          (value / 1.0e-9).round
        end

        def source_member_any(members, overlaps)
          matched = members.each_index.select { |index| overlaps[index].positive? }
          pool = matched.empty? ? members.each_index.to_a : matched
          pool.max_by do |index|
            [overlap_key(overlaps[index]), members[index].band || -1, Grade::Rejoin.area(members[index].loops_uw)]
          end
        end

        # Whether a glued component's box in [u, w] strictly straddles any cut line by more than the height
        # tolerance. A sill or head sitting on the cut line within tolerance does not cross it.
        def crosses_heights?(corners_uw, cut_lines_w)
          w_min, w_max = corners_uw.map(&:last).minmax
          cut_lines_w.any? do |w_m|
            w_min < w_m - Grade::HEIGHT_TOLERANCE_M && w_max > w_m + Grade::HEIGHT_TOLERANCE_M
          end
        end
      end
    end
  end
end
