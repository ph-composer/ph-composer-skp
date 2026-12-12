# frozen_string_literal: true

require "digest"

module PhComposer
  module Zones
    # The Model owns the choices; labels in portable evidence are recovery snapshots only.
    module Options
      PREFIX = "#{FEATURE_ID}.options"
      SEGMENT_KIND = "#{FEATURE_ID}.building_segment"
      LEVEL_KIND = "#{FEATURE_ID}.level"
      SETTINGS_KIND = "#{FEATURE_ID}.option_settings"
      SETTINGS_ID = "zop_AAAAAAAAAAAA"
      STAMP_KIND = "#{FEATURE_ID}.membership_stamp"
      COLOUR = SchemaShapes::HEX_COLOUR
      NAME = { "type" => "string", "minLength" => 1 }.freeze
      FIELDS = [Records::Field.new(:key => "name", :schema => NAME, :required => true),
                Records::Field.new(:key => "colour", :schema => COLOUR, :required => true)].freeze
      # A Level's evidence copies its maps, so a metadata write on a Level rewrites each Zone's copy. A Building
      # Segment's evidence carries its values only (`evidence`), so a write of its maps or settings touches the
      # Segment alone and needs no follow-up.
      EVIDENCE_FOLLOW_UP = ->(request, proposal) { Options.rewrite_evidence(request, proposal) }
      SEGMENTS = Records::RecordKind.new(
        :id => SEGMENT_KIND, :label => "Building Segment", :schema_version => 1, :id_prefix => "bsg",
        :home => :version,
        :fields => FIELDS + [Records::Field.new(:key => "export_identifier", :required => true,
                                                :schema => { "type" => "string", "pattern" => "^bseg_[a-zA-Z0-9_]+$",
                                                             "maxLength" => 100 })]
      )
      # What a Zone's evidence keeps of its Building Segment: identity and values, never its maps or other
      # features' settings, so adopting a copied Zone brings a Segment with no settings.
      SEGMENT_EVIDENCE = %w[id schema_version name colour export_identifier].freeze
      LEVELS = Records::RecordKind.new(:id => LEVEL_KIND, :label => "Level", :schema_version => 1,
                                       :id_prefix => "lvl", :fields => FIELDS, :home => :version,
                                       :metadata_follow_up => EVIDENCE_FOLLOW_UP)
      SETTINGS = Records::RecordKind.new(
        :id => SETTINGS_KIND, :label => "Zone option settings", :schema_version => 1, :id_prefix => "zop",
        :owner_writes_metadata => true, :home => :version,
        :fields => [Records::Reference.new(:key => "default_segment_id", :target_kind => SEGMENT_KIND,
                                           :cardinality => "one", :required => true),
                    Records::Field.new(:key => "source_model_id", :required => true,
                                       :schema => { "type" => "string", "minLength" => 1 })]
      )
      CHOICE_REFERENCES = [
        Records::Reference.new(:key => "building_segment_id", :target_kind => SEGMENT_KIND, :cardinality => "one"),
        Records::Reference.new(:key => "level_id", :target_kind => LEVEL_KIND, :cardinality => "one")
      ].freeze
      KINDS = { "building_segment" => SEGMENTS, "level" => LEVELS }.freeze

      module_function

      def name_key(name)
        name.strip.downcase.gsub(/[[:space:]_-]+/, " ")
      end

      def records(engine, kind, proposal = nil)
        ids = engine.ids(kind)
        ids += proposal.writes.select { |write| write.kind == kind && write.after }.map(&:id) if proposal
        ids.uniq.sort.filter_map do |id|
          change = proposal&.find(kind, id)
          next if change && change.after.nil?

          engine.find(kind, id, :change_set => proposal&.record_changes)
        end
      end

      def settings(engine, proposal = nil)
        return nil unless engine.ids(SETTINGS_KIND).include?(SETTINGS_ID) || proposal&.find(SETTINGS_KIND, SETTINGS_ID)

        engine.find(SETTINGS_KIND, SETTINGS_ID, :change_set => proposal&.record_changes)
      end

      def export_identifier(name)
        "bseg_#{Digest::SHA256.hexdigest(name.encode('UTF-8'))[0, 16]}"
      end

      def validate_collection!(rows, collection)
        seen = {}
        exports = {}
        rows.each do |row|
          kind = KINDS.fetch(collection)
          problems = kind.problems(row)
          refuse("validation.failed", problems.first) unless problems.empty?
          key = name_key(row.fetch("name"))
          refuse("validation.failed", "Enter a nonempty option name") if key.empty?
          refuse("zone.option_duplicate", "An equivalent option already exists: #{seen[key]}") if seen[key]
          seen[key] = row.fetch("name")
          next unless collection == "building_segment"

          identifier = row.fetch("export_identifier")
          if exports[identifier] && exports[identifier] != row.fetch("id")
            refuse("zone.option_export_conflict", "Two Building Segments share an export identity; map to one survivor")
          end
          exports[identifier] = row.fetch("id")
        end
      end

      def refuse(code, message)
        raise CodedError.new(code, "#{message}. Nothing was written.")
      end

      # A Zone's Building Segment and Level records, each nil where the Zone names none. A named option that is
      # gone refuses.
      def resolve(engine, record, proposal = nil)
        segment = record["building_segment_id"] && engine.find(SEGMENT_KIND, record.fetch("building_segment_id"),
                                                               :change_set => proposal&.record_changes)
        level = record["level_id"] && engine.find(LEVEL_KIND, record.fetch("level_id"),
                                                  :change_set => proposal&.record_changes)
        [segment, level]
      end

      # The choice evidence `record` carries after a write: its Building Segment's identity and values, its Level
      # as a record, and the Model they come from.
      # A Model with no option settings yet keeps the source the evidence already names: a copied Zone in no
      # Segment and no Level needs no adoption, so it can be edited before this Model has options of its own.
      def evidence(engine, record, proposal = nil)
        segment, level = resolve(engine, record, proposal)
        source = settings(engine, proposal)&.fetch("source_model_id")
        source ||= record.dig("choice_evidence", "source_model_id")
        { "source_model_id" => source, "building_segment" => segment&.slice(*SEGMENT_EVIDENCE), "level" => level }
      end

      def display(engine, record)
        evidence = record.fetch("choice_evidence", {})
        local = settings(engine)&.fetch("source_model_id") == evidence["source_model_id"]
        choices = [[SEGMENT_KIND, "building_segment"], [LEVEL_KIND, "level"]].to_h do |kind, field|
          id = record["#{field}_id"]
          option = if id && local
                     begin
                       engine.find(kind, id)
                     rescue CodedError
                       evidence[field]
                     end
                   else
                     id && evidence[field]
                   end
          [field, option]
        end
        segment_source = if record["building_segment_id"] && Adoption.needs_adoption?(engine, record)
                           Adoption.source(record, "building_segment")&.fetch("key")
                         end
        { "building_segment" => choices["building_segment"]&.fetch("name", nil),
          "level" => choices["level"]&.fetch("name", nil),
          "building_segment_colour" => choices["building_segment"]&.fetch("colour", nil),
          "level_colour" => choices["level"]&.fetch("colour", nil),
          "building_segment_source" => segment_source }
      end
    end
  end
end
