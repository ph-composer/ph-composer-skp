# frozen_string_literal: true

module PhComposer
  module Zones
    module Faces
      # The world outline of every Face classified as a Floor, for a feature that measures up from the floor. Only
      # those Faces are measured, and `list` measures only its page. Writes nothing.
      module Floors
        LIST = "#{PREFIX}.floors.list"
        ALL = "#{PREFIX}.floors.all"
        Floor = Data.define(:face, :record) do
          def key
            face.zone.path + face.path
          end
        end

        module_function

        # A bad limit or cursor refuses before the Model is walked.
        def list(request)
          Pages.limit(request.params)
          Pages.position(request, LIST)
          floors = read(request)
          measure = ->(rows) { rows.map { |floor| row(floor) } }
          page, next_cursor = Pages.bounded(request, LIST, floors, :key => :key.to_proc, :prepare => measure)
          { "floors" => page, "next_cursor" => next_cursor, "total" => floors.length }
        end

        def all(request)
          { "floors" => read(request).map { |floor| row(floor) } }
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
          { "reference" => floor.face.reference(floor.record.fetch("id")),
            "loops_m" => Geometry.measure(floor.face).loops_m }
        end
        private_constant :Floor
        private_class_method :read, :row
      end
    end
  end
end
