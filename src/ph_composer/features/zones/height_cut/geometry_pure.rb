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
        # Face id. When the band count is unchanged, each new shape stays on its matching band (using overlap to
        # choose among pieces within that band) so moving a floor band keeps its Face id and Assembly even when
        # old and new bands do not overlap. When the band count changes or a cut is removed (`shape.band` nil),
        # overlap across all old members chooses the record, tie-breaking by area and the highest band.
        def sources(shapes, members)
          new_bands = shapes.map(&:band).compact.uniq.length
          old_bands = members.map(&:band).compact.uniq.length
          same_band_count = new_bands.positive? && new_bands == old_bands
          claims = shapes.each_with_index.map do |shape, shape_index|
            overlaps = members.map { |member| Grade::Rejoin.shared_area(shape.loops_uw, member.loops_uw) }
            member = source_member(members, overlaps, shape.band, :same_band_count => same_band_count)
            [Source.new(:shape_index => shape_index, :member => member, :keeps_id => false),
             overlaps[member], shape.area_m2, shape.band || -1]
          end
          claims.group_by { |source, *_rest| source.member }.each_value do |group|
            group.max_by { |_source, overlap, area_m2, band| [overlap, area_m2, band] }.first.keeps_id = true
          end
          claims.map(&:first)
        end

        def source_member(members, overlaps, band, same_band_count:)
          pool = if same_band_count && !band.nil?
                   on_band = members.each_index.select { |index| members[index].band == band }
                   matched = on_band.select { |index| overlaps[index].positive? }
                   matched.empty? ? on_band : matched
                 else
                   matched = members.each_index.select { |index| overlaps[index].positive? }
                   matched.empty? ? members.each_index.to_a : matched
                 end
          pool = members.each_index.to_a if pool.empty?
          pool.max_by do |index|
            [overlaps[index], Grade::Rejoin.area(members[index].loops_uw), members[index].band || -1]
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
