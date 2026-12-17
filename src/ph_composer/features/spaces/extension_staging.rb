# frozen_string_literal: true

module PhComposer
  module Spaces
    # The one route by which a feature that requires Spaces writes its own structured extension on Space records
    # inside its own action: the proposal participant `ph_composer.spaces.stage_extension`, after Zones'
    # `ph_composer.zones.stage_extension` (context/CONTRACTS.md, "Multifamily loads"). Spaces checks each whole payload
    # with the namespace's installed validator, as `update_metadata` plans it, and stages it in the caller's proposal,
    # so the caller's write and Spaces' land in one Undo step and no other feature writes a Space record. Spaces never
    # reads the payload.
    #
    # Each Space is refused as any Space write is: a copy sharing its identity, shared storage or a lock. A Space an
    # earlier step of the same proposal writes is staged from that step's result. A payload equal to what is stored
    # stages nothing.
    module ExtensionStaging
      NAME = "#{FEATURE_ID}.stage_extension"
      TARGET = Shapes.object({ "reference" => SPACE_REFERENCE, "payload" => { "type" => "object" } })
      PARAMS = Shapes.object({
        "namespace" => { "type" => "string", "minLength" => 1,
                         "description" => "The calling feature's own extension namespace." },
        "spaces" => Shapes.list(TARGET, :description => "Each Space occurrence and its whole new payload.")
      }).freeze
      RESULT = Shapes.object({
        "space_ids" => Shapes.list(Shapes::TEXT, :description => "The Spaces whose payload changed.")
      }).freeze
      REFUSES = %w[extension.invalid extension.migration_required extension.schema_unsupported extension.unavailable
                   reference.invalid record.unreadable target.ambiguous target.changed target.locked
                   target.not_found target.shared_definition validation.failed].freeze
      EXAMPLE = { "namespace" => "example.space.note",
                  "spaces" => [{ "reference" => { "space_id" => "spc_Ab12Cd34Ef56", "entity_path" => [1201, 1300] },
                                 "payload" => { "text" => "Note" } }] }.freeze

      module_function

      def install(feature)
        feature.proposal_participant(NAME,
                                     :description => "Stage the calling feature's extension payload on named Space " \
                                                     "records in its own proposal, checked by the namespace's " \
                                                     "installed validator.",
                                     :params => PARAMS, :result => RESULT, :refuses => REFUSES,
                                     :examples => [EXAMPLE]) do |request, proposal|
          stage(request, proposal, request.params.fetch("namespace"), request.params.fetch("spaces"))
        end
      end

      def stage(request, proposal, namespace, spaces)
        ids = spaces.map { |target| target.dig("reference", "space_id") }
        raise CodedError.new("params.invalid", "A Space may appear only once.") if ids.uniq.length != ids.length

        scan = Occurrences.scan(request.scope)
        catalog = request.registry.catalog
        changed = spaces.filter_map do |target|
          occurrence = Resolve.occurrence(scan, target.fetch("reference"), :mutable => true)
          before = staged_record(proposal, occurrence)
          update = { "expected_metadata" => { "user_data" => before.fetch("user_data", {}),
                                              "extension_data" => before.fetch("extension_data", {}) },
                     "extension_payloads" => { namespace => target.fetch("payload") } }
          after = Spaces.validate!(SPACE, Records::Metadata.planned(request.engine, catalog, before, update,
                                                                    SPACE.label))
          next if after == before

          Authoring.record_step(proposal, SPACE_KIND, occurrence.path, before, after)
          after.fetch("id")
        end
        { "space_ids" => changed }
      end

      # The Space record as the proposal leaves it: the result of the last step it holds that writes that Space's
      # record, else the record as stored.
      def staged_record(proposal, occurrence)
        proposal.steps.reverse_each do |step|
          descriptor = step.descriptor
          next unless descriptor["name"] == "space_record" && descriptor["kind"] == SPACE_KIND &&
                      descriptor["path"] == occurrence.path && descriptor["after"]

          return DeepCopy.call(descriptor.fetch("after"))
        end
        occurrence.record
      end
    end
  end
end
