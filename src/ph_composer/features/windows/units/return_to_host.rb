# frozen_string_literal: true

require_relative "../../../core/vector3"
require_relative "../placement/snap"
require_relative "move_step"
require_relative "read_context"

module PhComposer
  module Windows
    module Units
      # Puts a Window that has left its Face back on the nearest Face of its Zone. The Face must be beside
      # it in its own parent storage, as a re-host's must. It writes only the instance's transform and glue,
      # and never a record, so it can join the native gesture that moved the Window (HostWatch).
      module ReturnToHost
        # A Window in one of these conditions is no longer sitting on a Face. An overlap is still on one.
        LEFT = %w[window.unhosted window.off_host window.overhang].freeze

        module_function

        # Answers whether the Window was out of place. One that still sits on its Face writes nothing.
        def call(request, proposal, unit:)
          item = Occurrences.resolve(request.scope, unit)
          reads = ReadContext.new(request)
          type = reads.type(item)
          id = item.record.fetch("id")
          return { "unit_id" => id, "returned" => false } unless left?(item, type, reads.host(item, :writable => false))

          host, matrix = landing(request, item, MoveStep.movable_plan!(item, type), reads)
          move = MoveStep::Move.new(:item => item, :record => item.record, :host => host, :matrix => matrix)
          proposal.add_step(MoveStep.new(:moves => [move], :change => "rehosted"), :scopes => [])
          { "unit_id" => id, "returned" => true }
        end

        def left?(item, type, host)
          findings = State.findings(item, :type => type, :canonical_definition => nil,
                                          :host_geometry => host&.geometry, :host_values => host&.values || {})
          (findings.map { |finding| finding.fetch("code") } & LEFT).any?
        end

        # The nearest Face that can take the Window, written as a located host, and its matrix there.
        def landing(request, item, plan, reads)
          matrix = item.transform.to_a
          centre = Placement::Snap.centre_m(plan, matrix)
          others = reads.other_polygons(:except => [item.path])
          hosts = reads.sibling_hosts(item).filter_map do |host|
            placed = Placement::Snap.on_face(host.geometry, plan, matrix, others)
            placed && [host, placed, Vector3.length(Vector3.subtract(Placement::Snap.centre_m(plan, placed), centre))]
          end
          host, placed, = hosts.min_by(&:last)
          unless host
            raise CodedError.new("window.no_host_face", "No Face of a Zone beside this Window has room for it.")
          end

          [Placement::Hosts.writable(request, host.reference), placed]
        end
        private_class_method :left?, :landing
      end
    end
  end
end
