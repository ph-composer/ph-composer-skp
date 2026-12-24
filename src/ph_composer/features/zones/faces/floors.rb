# frozen_string_literal: true

module PhComposer
  module Zones
    module Faces
      # The world outline of every Face classified as a Floor, for a feature that measures up from the floor. Only
      # those Faces are measured, and `list` measures at most its `limit` of them. Writes nothing.
      # A Floor with hundreds of corners can outgrow a reply: `list` with `geometry` "summary" counts its corners
      # instead, and `detail` reads its loops in fragments.
      module Floors
        LIST = "#{PREFIX}.floors.list"
        ALL = "#{PREFIX}.floors.all"
        DETAIL = "#{PREFIX}.floors.detail"
        DETAIL_PARTS = %w[loops_m].freeze
        Floor = Data.define(:face, :record) do
          def key
            face.zone.path + face.path
          end

          def reference
            face.reference(record.fetch("id"))
          end
        end

        module_function

        # A bad limit or cursor refuses before the Model is walked.
        def list(request)
          Pages.limit(request.params)
          Pages.position(request, LIST)
          floors = read(request)
          shape = request.params["geometry"] == "summary" ? method(:summary_row) : method(:row)
          measure = ->(rows) { rows.map(&shape) }
          page, next_cursor = Pages.bounded(request, LIST, floors, :key => :key.to_proc, :prepare => measure)
          { "floors" => page, "next_cursor" => next_cursor, "total" => floors.length }
        end

        def all(request)
          { "floors" => read(request).map { |floor| row(floor) } }
        end

        # One Floor's loops, exactly, in fragments. The reference resolves by path and then by Face id, as the list
        # gives it.
        def detail(request)
          path = request.params.fetch("path")
          Fragments.check_start!(path, DETAIL_PARTS)
          # Before the Face is resolved, so a Floor reclassified between fragments says the cursor expired.
          Pages.position(request, DETAIL)
          Fragments.detail(request, DETAIL, row(located(request)), path, :parts => DETAIL_PARTS)
        end

        def located(request)
          reference = request.params.fetch("face")
          paths = reference.values_at("zone_path", "entity_path")
          floor = read(request).find { |item| [item.face.zone.path, item.face.path] == paths }
          raise CodedError.new("target.not_found", "No Face classified as Floor is at that path.") unless floor
          return floor if floor.reference == reference

          raise CodedError.new("target.changed", "The Face at that path is not the one last read.")
        end

        def read(request)
          index = Zones::Index.for(request)
          floors = index.zones.flat_map do |zone|
            Zones::Occurrences.faces(zone, :index => index).filter_map do |face|
              record = FACE_STORE.read(face.entity)
              next unless record

              Schema.validate!(record)
              Floor.new(:face => face, :record => record) if record["face_type"] == "Floor"
            end
          end
          floors.sort_by(&:key)
        end

        def row(floor)
          { "reference" => floor.reference, "loops_m" => Geometry.measure(floor.face).loops_m }
        end

        def summary_row(floor)
          whole = row(floor)
          loops = whole.delete("loops_m")
          whole.merge("loop_count" => loops.length, "point_count" => loops.sum(&:length))
        end
        private_constant :Floor
        private_class_method :located, :read, :row, :summary_row
      end
    end
  end
end
