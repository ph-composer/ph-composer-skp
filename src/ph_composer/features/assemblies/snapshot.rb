# frozen_string_literal: true

module PhComposer
  module Assemblies
    # Detached read projections. Stored values remain unchanged; display defaults belong to the
    # display block, so expected_values can always be copied from values without inventing storage.
    module Snapshot
      module_function

      def materials(request, paged: true)
        if cacheable?(request, paged)
          mats, entries = cached_collections(request)
          uses_by_material = build_uses_from_entries(entries)
          records = mats.fetch(:base_views).map do |view|
            found = uses_by_material[view.fetch("id")]
            view.merge("uses" => found, "use_count" => found.length)
          end
          return { "records" => records, "unreadable" => mats.fetch(:unreadable), "categories" => categories }
        end

        assemblies = DefinitionLists.read(request.engine, ASSEMBLY_KIND, request.engine.ids(ASSEMBLY_KIND)).first
        uses_by_material = build_uses_by_material(assemblies)
        rows(request, "#{FEATURE_ID}.materials.list", MATERIAL_KIND, paged) do |record|
          material(request.engine.view(MATERIAL_KIND, record), record, assemblies,
                   :uses => uses_by_material[record.fetch("id")])
        end.merge("categories" => categories)
      end

      def assemblies(request, paged: true)
        if cacheable?(request, paged)
          _mats, entries = cached_collections(request)
          readable, unreadable = entries.partition { |entry| entry.fetch(:ok) }
          return { "records" => readable.map { |entry| entry.fetch(:row) },
                   "unreadable" => unreadable.map { |entry| entry.fetch(:row) } }
        end

        materials = DefinitionLists.read(request.engine, MATERIAL_KIND, request.engine.ids(MATERIAL_KIND)).first
        materials_by_id = materials.to_h { |record| [record.fetch("id"), record] }
        material_findings = materials.to_h { |record| [record.fetch("id"), Validation.material(record)] }
        rows(request, "#{FEATURE_ID}.assemblies.list", ASSEMBLY_KIND, paged) do |record|
          assembly(request.engine.view(ASSEMBLY_KIND, record), record, materials_by_id,
                   :material_findings => material_findings)
        end
      end

      def cacheable?(request, paged)
        !paged && request.proposal.nil? && request.scope.kind == :active &&
          request.snapshot_reads && !request.snapshot_reads.model_generation.nil? &&
          request.snapshot_reads.model_generation == request.session.panel_generations.model_generation
      end

      def cached_collections(request)
        engine = request.engine
        material_ids = engine.ids(MATERIAL_KIND).sort
        assembly_ids = engine.ids(ASSEMBLY_KIND).sort
        gens = request.session.panel_generations
        key = [request.scope.cache_key, gens.model_generation]
        mat_key = [key, gens.record_kind_generations.fetch(MATERIAL_KIND, 0)]
        cache = request.session.feature_state(:assemblies_snapshot_cache) { {} }
        mats = cached_materials(cache, mat_key, engine, material_ids)
        entries = cached_assemblies(cache, key, engine, assembly_ids, mats)
        [mats, entries]
      end

      def cached_materials(cache, key, engine, material_ids)
        return cache[:materials] if cache[:mat_key] == key && cache[:materials]

        records, unreadable = DefinitionLists.read(engine, MATERIAL_KIND, material_ids)
        by_id = records.to_h { |record| [record.fetch("id"), record] }
        findings_by_id = records.to_h { |record| [record.fetch("id"), Validation.material(record)] }
        base_views = records.map do |record|
          engine.view(MATERIAL_KIND, record).merge("findings" => findings_by_id.fetch(record.fetch("id")))
        end
        mats = DeepCopy.frozen(:by_id => by_id, :findings_by_id => findings_by_id,
                               :base_views => base_views, :unreadable => unreadable)
        invalidate_material_users(cache, by_id) if cache[:materials]
        cache[:mat_key] = key
        cache[:materials] = mats
        mats
      end

      # Compare each Material once per catalog change, including newly resolved or missing
      # references. The Assembly entries retain only their ids, even for shared Materials.
      def invalidate_material_users(cache, by_id)
        previous = cache.fetch(:materials).fetch(:by_id)
        changed = (previous.keys | by_id.keys).select { |id| previous[id] != by_id[id] }.to_set
        cache[:asm_entries]&.delete_if do |_id, entry|
          entry.fetch(:ok) && entry.fetch(:material_ids).any? { |id| changed.include?(id) }
        end
      end

      def cached_assemblies(cache, key, engine, assembly_ids, mats)
        if cache[:asm_key] != key
          cache[:asm_key] = key
          cache[:asm_entries] = {}
        end
        entries_map = cache[:asm_entries]
        live = assembly_ids.to_h { |id| [id, true] }
        entries_map.delete_if { |id, _entry| !live.key?(id) }
        assembly_ids.map { |id| cached_assembly_entry(entries_map, engine, id, mats) }
      end

      def cached_assembly_entry(entries_map, engine, id, mats)
        raw = read_raw_assembly(engine, id)
        if raw && (hit = entries_map[id]) && hit[:raw] == raw
          return hit
        end

        ok, value = DefinitionLists.entry(engine, ASSEMBLY_KIND, id, nil, ->(record) { record })
        entry = if ok
                  row = assembly(engine.view(ASSEMBLY_KIND, value), value, mats.fetch(:by_id),
                                 :material_findings => mats.fetch(:findings_by_id))
                  { :ok => true, :raw => raw, :id => value.fetch("id"), :name => value.fetch("name"),
                    :material_ids => Assembly::Schema::MATERIAL_REFERENCE.ids(value).uniq,
                    :row => row }
                else
                  { :ok => false, :raw => raw, :row => value }
                end
        frozen = DeepCopy.frozen(entry)
        entries_map[id] = frozen if raw
        frozen
      end

      def read_raw_assembly(engine, id)
        engine.raw_read(ASSEMBLY_KIND, id)
      rescue JSON::ParserError
        nil
      end

      def build_uses_from_entries(entries)
        index = Hash.new { |hash, key| hash[key] = [] }
        entries.each do |entry|
          next unless entry.fetch(:ok)

          use = { "assembly_id" => entry.fetch(:id), "name" => entry.fetch(:name) }
          entry.fetch(:material_ids).each { |material_id| index[material_id] << use }
        end
        index
      end

      # The list query's page or the all query's whole inventory, each row as the block builds it.
      def rows(request, query, kind, paged, &row)
        paged ? DefinitionLists.list(request, query, kind, &row) : DefinitionLists.all(request.engine, kind, &row)
      end

      def categories
        Materials::Schema::CATEGORIES.map { |id, pair| { "id" => id, "label" => pair.first, "tone" => pair.last } }
      end

      def material(view, record, assemblies, uses: nil)
        found = uses || material_uses(record, assemblies)
        view.merge("findings" => Validation.material(record), "uses" => found, "use_count" => found.length)
      end

      def build_uses_by_material(assemblies)
        index = Hash.new { |hash, key| hash[key] = [] }
        assemblies.each do |assembly|
          entry = { "assembly_id" => assembly.fetch("id"), "name" => assembly.fetch("name") }
          Assembly::Schema::MATERIAL_REFERENCE.ids(assembly).uniq.each do |material_id|
            index[material_id] << entry
          end
        end
        index
      end

      # The Assemblies of `assemblies` whose Layer-Segments name `record`, a Material, in their order.
      def material_uses(record, assemblies)
        assemblies.select do |assembly|
          Assembly::Schema::MATERIAL_REFERENCE.ids(assembly).include?(record.fetch("id"))
        end.map { |assembly| { "assembly_id" => assembly.fetch("id"), "name" => assembly.fetch("name") } }
      end

      def assembly(view, record, materials, material_findings: nil)
        findings = Validation.assembly(record, materials, :material_findings => material_findings)
        thermal = Thermal.preview(record, materials, :material_findings => material_findings)
        thermal["message_parts"] = MessageParts.plain(thermal.fetch("warnings"))
        layers = record.fetch("layers")
        total = Materials::Schema.thickness_mm(layers, materials)
        blockers = Validation.export_blockers(record, materials, findings)
        view.merge("findings" => findings, "export_ready" => blockers.empty?, "export_blockers" => blockers,
                   "display" => {
                     "color" => record.fetch("color", Assembly::Schema.color(record.fetch("id"))),
                     "layer_count" => layers.length, "total_thickness_mm" => total,
                     "thermal" => thermal, "complete" => Validation.complete?(findings)
                   })
      end
    end
  end
end
