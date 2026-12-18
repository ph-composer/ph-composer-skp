# frozen_string_literal: true
# rbs_inline: enabled

require "set"

module PhComposer
  module Records
    class Engine
      # Finds exactly one typed target in the proposed final state. Reads are detached and never
      # repair. A plan replaces exact occurrences so copied UUIDs cannot hide live ambiguity.
      #
      # @rbs (String kind_id, String id, ?reference_plan: ReferencePlan?, ?change_set: ChangeSet?) -> ReferenceEntry
      def resolve_reference(kind_id, id, reference_plan: nil, change_set: nil)
        entries = reference_entries(kind_id, :change_set => change_set)
        if reference_plan
          validate_reference_plan!(reference_plan)
          other_kinds = reference_plan.removals.map(&:kind).uniq - [kind_id]
          entries += other_kinds.flat_map { |kind| reference_entries(kind, :change_set => change_set) }
          entries = reference_plan.project(entries).select { |entry| entry.kind == kind_id }
        end
        matches = entries.select { |entry| reference_identity(entry) == id }
        detail = { "target_kind" => kind_id, "id" => id }
        if matches.empty?
          raise CodedError.new("reference.invalid", "#{kind_id} #{id} does not exist.", detail)
        end
        if matches.length > 1
          raise CodedError.new("target.ambiguous", "#{kind_id} #{id} occurs more than once.", detail)
        end

        entry = matches.first || raise(CodedError.new("reference.invalid", "#{kind_id} #{id} does not exist.", detail))
        problems = reference_problems(entry)
        unless problems.empty?
          raise CodedError.new("record.unreadable", "#{kind_id} #{id} cannot be used: #{problems.first}.")
        end

        ReferenceEntry.new(:kind => DeepCopy.call(entry.kind), :key => DeepCopy.call(entry.key),
                           :record => DeepCopy.call(entry.record))
      end

      # Every declared incoming reference: core references each kind's descriptor declares, catalog
      # and entity-owned alike, and readable envelopes from unavailable extensions.
      # When identity disappears an opaque/invalid envelope cannot prove that its payload is safe.
      #
      # @rbs (String kind_id, String id, ?change_set: ChangeSet?, ?removing: bool,
      #       ?reference_plan: ReferencePlan?) -> Array[ReferenceEntry]
      def incoming_references(kind_id, id, change_set: nil, removing: false, reference_plan: nil)
        entries = if target_home(kind_id) == :model && @scope.versioned?
                    file_reference_entries(:change_set => change_set, :reference_plan => reference_plan)
                  else
                    scoped = all_reference_entries(:change_set => change_set)
                    if reference_plan
                      validate_reference_plan!(reference_plan)
                      scoped = reference_plan.project(scoped)
                    end
                    scoped
                  end
        match_incoming_references(entries, kind_id, id, :removing => removing)
      end

      # How many records name each of `targets` (`[kind_id, id]` pairs), by the kind of the record naming it, in
      # one pass over the entries incoming_references reads for each target's home: `{ [kind_id, id] => { kind =>
      # count } }`, a target no record names left out. A record naming a target twice counts once. Envelopes that
      # cannot be read are skipped, as a read skips them.
      #
      # @rbs (Array[[String, String]] targets) -> Hash[[String, String], Hash[String, Integer]]
      def reference_counts(targets)
        counts = Hash.new { |hash, key| hash[key] = Hash.new(0) }
        targets.group_by { |kind_id, _id| target_home(kind_id) == :model && @scope.versioned? }
               .each do |file_wide, group|
          wanted = group.to_set
          entries = file_wide ? file_reference_entries : all_reference_entries
          entries.each do |entry|
            next if entry.opaque

            descriptor = @catalog.descriptor(entry.kind)
            next unless descriptor

            named = descriptor.referenced_targets(entry.record) +
                    validated_extension_targets(entry, entry.record, :removing => false)
            named.uniq.each { |target| counts[target][entry.kind] += 1 if wanted.include?(target) }
          end
        end
        counts.transform_values(&:to_h)
      end

      # @rbs (String kind_id, String id, ?change_set: ChangeSet?, ?removing: bool,
      #       ?reference_plan: ReferencePlan?, ?exclude: Array[[String, untyped]]) -> Array[ReferenceEntry]
      def version_incoming_references(kind_id, id, change_set: nil, removing: false, reference_plan: nil, exclude: [])
        entries = all_version_scope_entries(:change_set => change_set)
        if reference_plan
          validate_reference_plan!(reference_plan)
          entries = reference_plan.project(entries)
        end
        entries = entries.reject { |entry| exclude.include?([entry.kind, entry.key]) } unless exclude.empty?
        match_incoming_references(entries, kind_id, id, :removing => removing)
      end

      # @rbs (String kind_id, String id, ?change_set: ChangeSet?, ?reference_plan: ReferencePlan?) -> void
      def check_identity_removal!(kind_id, id, change_set: nil, reference_plan: nil)
        incoming = incoming_references(kind_id, id, :change_set => change_set, :removing => true,
                                                    :reference_plan => reference_plan)
        return if incoming.empty?

        source = incoming.first
        return unless source

        # A referrer with no id is named by its occurrence key, so a malformed one still refuses as reference.in_use.
        version_suffix = source.version_name ? " in version \"#{source.version_name}\"" : ""
        message = "#{source.kind} #{source.record['id'] || source.key.inspect}#{version_suffix} still refers " \
                  "to #{kind_id} #{id}."
        detail = { "target_kind" => kind_id, "id" => id } #: Hash[String, untyped]
        detail["version_id"] = source.version_id if source.version_id
        raise CodedError.new("reference.in_use", message, detail)
      end

      private

      # @rbs (ReferenceEntry entry) -> String
      def reference_identity(entry)
        id = entry.record["id"]
        return id if id.is_a?(String) && !id.empty?

        raise CodedError.new("record.unreadable", "#{entry.kind} at #{entry.key.inspect} has no valid record id.",
                             "target_kind" => entry.kind, "key" => DeepCopy.call(entry.key))
      end

      # Checks all version holders (including unreadable version marks whose entity dictionaries may still hold
      # references) for `:version` RecordKinds, and scans `:version` ReferenceTargets once across the Model so
      # root/outside-version survivors after an explode are still checked and `reference_plan` projects once.
      # When Model version metadata is unreadable, also scans Model root holders for leftover `:version` records.
      #
      # @rbs (?change_set: ChangeSet?, ?reference_plan: ReferencePlan?) -> Array[ReferenceEntry]
      def file_reference_entries(change_set: nil, reference_plan: nil)
        version_entries = BuildingVersions.index(@model)
        entries = model_home_entries(:change_set => change_set)
        entries.concat(all_version_kind_entries(version_entries, :change_set => change_set))
        entries.concat(version_target_entries)
        if reference_plan
          validate_reference_plan!(reference_plan)
          entries = reference_plan.project(entries)
        end
        attribute_target_versions(entries, version_entries)
      end

      # @rbs (?change_set: ChangeSet?) -> Array[ReferenceEntry]
      def model_home_entries(change_set: nil)
        kind_ids = @catalog.kinds.select { |kind| kind.home == :model }.map(&:id)
        target_ids = @catalog.reference_targets.select { |target| target.home == :model }.map(&:id)
        (kind_ids + target_ids).flat_map { |id| reference_entries(id, :change_set => change_set) }
      end

      # @rbs (Array[untyped] version_entries, ?change_set: ChangeSet?) -> Array[ReferenceEntry]
      def all_version_kind_entries(version_entries, change_set: nil)
        version_kinds = @catalog.kinds.select { |kind| kind.home == :version }
        return [] if version_kinds.empty?

        scoped_entity = !@scope.file? && @scope.entry ? @scope.entry.entity : nil
        found = version_entries.flat_map do |version_entry|
          holder = version_entry.entity if %w[group component unreadable].include?(version_entry.state)
          empty_entries = [] #: Array[ReferenceEntry]
          next empty_entries unless holder

          scoped_change_set = holder.equal?(scoped_entity) ? change_set : nil
          version_kind_entries(version_kinds, holder, :version_key => version_entry.id || version_entry.path,
                                                      :version_id => version_entry.id,
                                                      :version_label => version_entry.name || entity_name(holder),
                                                      :change_set => scoped_change_set)
        end
        if version_state_unreadable? || version_entries.empty?
          found.concat(version_kind_entries(version_kinds, @model, :version_key => :root, :change_set => nil))
        end
        found
      end

      # @rbs (Array[RecordKind] kinds, Sketchup::Entity | Sketchup::Model holder, version_key: untyped,
      #       ?version_id: String?, ?version_label: String?, ?change_set: ChangeSet?) -> Array[ReferenceEntry]
      def version_kind_entries(kinds, holder, version_key:, version_id: nil, version_label: nil, change_set: nil)
        kinds.flat_map do |kind|
          list = kind.store.ids(holder)
          list += change_set.writes.select { |write| write.kind == kind.id }.map(&:id) if change_set
          list.uniq.filter_map do |id|
            staged = change_set&.find(kind.id, id)
            record = staged ? staged.after : read_holder(kind, holder, id)
            next unless record

            ReferenceEntry.new(:kind => kind.id, :key => [version_key, id], :record => record,
                               :version_id => version_id, :version_name => version_label)
          end
        end
      end

      # @rbs () -> Array[ReferenceEntry]
      def version_target_entries
        file_scope = Scope.file(@model)
        @catalog.reference_targets.select { |target| target.home == :version }.flat_map do |target|
          target.entries(file_scope)
        end
      end

      # @rbs (Array[ReferenceEntry] entries, Array[untyped] version_entries) -> Array[ReferenceEntry]
      def attribute_target_versions(entries, version_entries)
        entries.map do |entry|
          key = entry.key
          next entry if entry.version_id || !key.is_a?(Array)
          next entry unless @catalog.reference_target(entry.kind)&.home == :version

          owner = version_entries.find do |version_entry|
            path = version_entry.path
            key.length >= path.length && key.first(path.length) == path
          end
          next entry unless owner

          ReferenceEntry.new(:kind => entry.kind, :key => entry.key, :record => entry.record,
                             :version_id => owner.id, :version_name => owner.name || entity_name(owner.entity),
                             :opaque => entry.opaque)
        end
      end

      # @rbs (untyped holder) -> String?
      def entity_name(holder)
        holder.respond_to?(:name) && !holder.name.empty? ? holder.name : nil
      end

      # @rbs () -> bool
      def version_state_unreadable?
        BuildingVersions.state(@model)
        false
      rescue CodedError
        true
      end

      # @rbs (RecordKind kind, (Sketchup::Entity | Sketchup::Model)? holder, String id) -> Hash[String, untyped]?
      def read_holder(kind, holder, id)
        holder ? kind.store.read(holder, id) : nil
      rescue JSON::ParserError
        raise CodedError.new("record.unreadable", "#{kind.label} #{id} is not valid JSON.")
      end

      # @rbs (Array[ReferenceEntry] entries, String kind_id, String id, removing: bool) -> Array[ReferenceEntry]
      def match_incoming_references(entries, kind_id, id, removing:)
        opaque_error = nil #: CodedError?
        matched = entries.filter_map do |entry|
          if entry.opaque
            opaque_error ||= unreadable_opaque_entry_error(entry) if removing
            next
          end

          record = entry.record
          descriptor = @catalog.descriptor(entry.kind)
          next unless descriptor

          targets = descriptor.referenced_targets(record)
          ext_targets = validated_extension_targets(entry, record, :removing => removing)
          entry if (targets + ext_targets).include?([kind_id, id])
        end
        raise opaque_error if matched.empty? && opaque_error

        matched
      end

      # @rbs (ReferenceEntry entry) -> CodedError
      def unreadable_opaque_entry_error(entry)
        CodedError.new(
          "copy.rule_missing",
          "#{entry.kind} at #{entry.key.inspect} is unreadable, so its incoming references cannot be established."
        )
      end

      # @rbs (ReferenceEntry entry, Hash[String, untyped] record, removing: bool) -> Array[[String, String]]
      def validated_extension_targets(entry, record, removing:)
        empty = {} #: Hash[String, untyped]
        ext_data = record.fetch("extension_data", empty)
        unless ext_data.is_a?(Hash)
          raise unreadable_extension_data_error(entry, record) if removing

          return []
        end

        validate_removing_extension_envelopes!(entry, record, ext_data) if removing
        Extension.envelope_targets(record)
      end

      # @rbs (ReferenceEntry entry, Hash[String, untyped] record, Hash[String, untyped] ext_data) -> void
      def validate_removing_extension_envelopes!(entry, record, ext_data)
        ext_data.each do |namespace, envelope|
          readable = Extension.readable?(envelope)
          status = Extension.status(envelope, @catalog.extension(namespace))
          next if readable && status != "invalid"

          raise CodedError.new(
            "copy.rule_missing",
            "#{entry.kind} #{record['id'] || entry.key.inspect} carries #{namespace} data " \
            "whose incoming references cannot be established.",
            "namespace" => namespace
          )
        end
      end

      # @rbs (ReferenceEntry entry, Hash[String, untyped] record) -> CodedError
      def unreadable_extension_data_error(entry, record)
        CodedError.new(
          "copy.rule_missing",
          "#{entry.kind} #{record['id'] || entry.key.inspect} carries unreadable " \
          "extension_data whose incoming references cannot be established."
        )
      end

      # @rbs (?change_set: ChangeSet?) -> Array[ReferenceEntry]
      def all_reference_entries(change_set: nil)
        ids = @catalog.kinds.map(&:id) + @catalog.reference_targets.map(&:id)
        ids.flat_map { |id| reference_entries(id, :change_set => change_set) }
      end

      # @rbs (?change_set: ChangeSet?) -> Array[ReferenceEntry]
      def all_version_scope_entries(change_set: nil)
        kind_ids = @catalog.kinds.select { |kind| kind.home == :version }.map(&:id)
        target_ids = @catalog.reference_targets.select { |target| target.home == :version }.map(&:id)
        (kind_ids + target_ids).flat_map { |id| reference_entries(id, :change_set => change_set) }
      end

      # @rbs (String kind_id, ?change_set: ChangeSet?) -> Array[ReferenceEntry]
      def reference_entries(kind_id, change_set: nil)
        if @catalog.kind?(kind_id)
          kind = @catalog.kind(kind_id)
          list = ids(kind_id)
          list += change_set.writes.select { |write| write.kind == kind_id }.map(&:id) if change_set
          return list.uniq.filter_map do |id|
            staged = change_set&.find(kind_id, id)
            record = staged ? staged.after : read(kind, id)
            ReferenceEntry.new(:kind => kind_id, :key => id, :record => record) if record
          end
        end
        target = @catalog.reference_target(kind_id)
        unless target
          raise CodedError.new("reference.invalid", "Reference target #{kind_id} is not registered.",
                               "target_kind" => kind_id)
        end

        target.entries(@scope)
      end

      # @rbs (ReferenceEntry entry) -> Array[String]
      def reference_problems(entry)
        return @catalog.kind(entry.kind).stored_problems(entry.record) if @catalog.kind?(entry.kind)

        target = @catalog.reference_target(entry.kind)
        raise InternalError, "Reference target #{entry.kind} is not registered." unless target

        target.validator.call(entry.record)
      end

      # @rbs (ReferencePlan plan) -> void
      def validate_reference_plan!(plan)
        removed = plan.removals.map do |removal|
          ReferenceEntry.new(:kind => removal.kind, :key => removal.key, :record => removal.before)
        end
        (plan.entries + removed).each do |entry|
          unless @catalog.reference_target(entry.kind)
            raise CodedError.new("reference.invalid", "Planned entity target #{entry.kind} is not registered.")
          end

          problems = reference_problems(entry)
          next if problems.empty?

          raise CodedError.new("validation.failed", "Planned #{entry.kind} is invalid: #{problems.first}.")
        end
      end
    end
  end
end
