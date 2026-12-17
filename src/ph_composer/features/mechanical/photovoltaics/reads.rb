# frozen_string_literal: true

module PhComposer
  module Mechanical
    module Photovoltaics
      # Detached rows for the reads and the panel snapshot: each Array as stored, with its metadata, its extension
      # payloads' status, the name it exports under and its credited production. `extra` adds what a caller composes
      # beside a row, built from the record: which Building Segment has it, its findings and its export readiness.
      module Reads
        LIST = "#{FEATURE_ID}.photovoltaics.list"

        module_function

        def all(request, extra: nil)
          DefinitionLists.all(request.engine, KIND_ID) { |record| row(request.engine, record, extra) }
        end

        def list(request, extra: nil)
          DefinitionLists.list(request, LIST, KIND_ID) { |record| row(request.engine, record, extra) }
        end

        def row(engine, record, extra)
          engine.view(KIND_ID, record)
                .merge("export_name" => Photovoltaics.export_name(record),
                       "credited_kwh" => Photovoltaics.credited_kwh(record))
                .merge(extra ? extra.call(record) : {})
        end
      end
    end
  end
end
