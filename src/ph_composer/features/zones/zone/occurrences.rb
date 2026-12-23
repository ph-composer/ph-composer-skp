# frozen_string_literal: true

module PhComposer
  module Zones
    # `locked_parent` is a locked container above the Zone on its path; a write refuses through it.
    ZoneOccurrence = Struct.new(:entity, :path, :transform, :record, :shared_definition, :nested, :locked_parent,
                                keyword_init: true) do
      def reference
        { "zone_id" => record.fetch("id"), "zone_path" => path.dup }
      end
    end

    # `entities` is the collection holding the Face, `transform` its parent-to-world transform.
    FaceOccurrence = Struct.new(:entity, :zone, :path, :transform, :entities, keyword_init: true) do
      def reference(entity_id = nil)
        {
          "zone_id" => zone.record.fetch("id"), "zone_path" => zone.path.dup,
          "entity_path" => path.dup, "entity_id" => entity_id
        }
      end
    end

    # Any drawing element inside a Zone occurrence, resolved by `Occurrences.resolve_element`: the shape
    # of a FaceOccurrence for an element of a kind Zones does not name.
    ElementOccurrence = Struct.new(:entity, :zone, :path, :transform, :entities, keyword_init: true) do
      def reference(entity_id = nil)
        { "zone_id" => zone.record.fetch("id"), "zone_path" => zone.path.dup, "entity_path" => path.dup,
          "entity_id" => entity_id }
      end
    end

    # One walk of a Scope: every Zone occurrence, and `strays`, each Zone record on a ComponentInstance as
    # [entity, path] (Occurrences.component_findings).
    ZoneScan = Struct.new(:zones, :strays, keyword_init: true)

    # What `Occurrences.containment` answers for one path: the holding Zone occurrence, the path from
    # inside it to the entity and the refusal a write through that path meets, or only the reason no Zone
    # holds it.
    Containment = Struct.new(:zone, :entity_path, :write_refusal, :reason, keyword_init: true)

    # Bounded occurrence reads for Zone and Face public operations. Resolution follows every supplied
    # parent-child path and durable id. It never searches by name or geometry to repair a stale target.
    module Occurrences
      # The Building Segment a Model's first Zone takes: neutral, since a file's name says where the Model is
      # saved and not what the Building is.
      DEFAULT_SEGMENT = "Building"

      module_function

      # An `index` is one walk of this Scope/Model, reused across a whole read phase (see index.rb). It is
      # always optional: without one every read walks the Scope itself, exactly as before.
      def zones(scope_or_model, index: nil)
        index ? index.check!(scope_or_model).zones : scan_zones(scope_or_model).zones
      end

      def scan_zones(scope_or_model)
        scope = Scope.coerce(scope_or_model)
        scan = ZoneScan.new(:zones => [], :strays => [])
        scope.building_roots.each do |root|
          walk_zones(root.entities, root.path, root.transform, scan.zones,
                     :shared => root.shared, :inside_zone => false, :locked => root.locked, :strays => scan.strays,
                     :free => Records::RecordFree.for(scope.model), :descend_versions => scope.file?)
        end
        scan
      end

      def outside_zones(model)
        found = []
        walk_zones(OccurrencePath.root_entities(model), [], Geom::Transformation.new, found,
                   :shared => false, :inside_zone => false, :locked => false,
                   :free => Records::RecordFree.for(model), :descend_versions => false)
        found
      end

      # A Zone record on a ComponentInstance, as native Make Component on a Zone Group leaves it, is no Zone
      # occurrence: every read passes it by, and this names each one, with the way back, for the reads and
      # export preflight to report. The other Zones stay readable.
      def component_findings(scope_or_model, index: nil)
        strays = index ? index.check!(scope_or_model).strays : scan_zones(scope_or_model).strays
        # One finding per Zone: the placements of a copied component share the one record.
        strays.map { |entity, path| [Names.read(entity), path] }.uniq { |record, _path| record.fetch("id") }
              .map do |record, path|
          { "code" => "zone.component", "reference" => { "zone_id" => record.fetch("id"), "entity_path" => path },
            "message" => "Zone \"#{record.fetch('name')}\" is now a component, so it is not read as a Zone. Undo " \
                         "Make Component to get it back as it was. Without Undo, explode the component: Restore is " \
                         "then offered if its Faces can be regrouped, recovering its id, Building-Segment and Level." }
        end
      end

      # A Zone record on a Group another feature claims, or inside one, as a Model made before Make Zone refused
      # that can still hold. The Zone stays readable and this names it, read only: it repairs nothing, and an
      # erase of the claimant's Group refuses while the Zone is there (Records::EntityStore.check_subtree_removal!)
      # rather than taking the Zone along.
      def ownership_findings(scope_or_model, index: nil)
        scope = Scope.coerce(scope_or_model)
        children = OccurrencePath::Lookup.new(scope.model)
        zones(scope, :index => index).filter_map do |zone|
          along = entities_along(scope.model, zone.path, :children => children)
          next unless along && Records::EntityStore.claimed?(along)

          { "code" => "zone.ownership_conflict",
            "reference" => { "zone_id" => zone.record.fetch("id"), "entity_path" => zone.path },
            "message" => "Zone \"#{zone.record.fetch('name')}\" is on, or inside, a Group another PH-Composer " \
                         "feature owns, which Make Zone no longer allows. Deleting or removing that Group through " \
                         "its feature is refused while the Zone is there, so neither is lost silently." }
        end
      end

      def resolve_zone(scope_or_model, reference, mutable: false, index: nil)
        zone_id = reference.fetch("zone_id")
        path = integer_path(reference.fetch("zone_path"))
        matching_ids = zones(scope_or_model, :index => index).select { |zone| zone.record["id"] == zone_id }
        raise_target("target.not_found", "Zone #{zone_id} does not exist.") if matching_ids.empty?
        raise_target("target.ambiguous", "Zone #{zone_id} occurs more than once.") if matching_ids.length > 1

        zone = matching_ids.first
        raise_target("target.changed", "The Zone occurrence path has changed.") unless zone.path == path
        writable_zone!(zone) if mutable
        zone
      end

      # The Zone occurrence a write to its own record resolves: every refusal a mutable path shows and the Zone
      # Group's own lock, which a Face write inside it also refuses. Single, batch and metadata edits and
      # their apply resolve through here, so they refuse alike.
      def resolve_editable_zone(model, reference, index: nil)
        zone = resolve_zone(model, reference, :mutable => true, :index => index)
        unlocked_zone!(zone)
        zone
      end

      # What a write through a Zone occurrence refuses that its own path shows.
      def writable_zone!(zone)
        exportable_zone!(zone)
        raise_target("target.locked", "A Group containing the Zone is locked.") if zone.locked_parent
      end

      # Structural checks for read-only export: shared component storage or nested Zones block export,
      # while locks do not (a Locked version can still be exported).
      def exportable_zone!(zone)
        if zone.shared_definition
          raise_target("target.shared_definition", "That Zone is inside shared component storage.")
        end
        raise_target("target.wrong_hierarchy", "A Zone cannot be nested inside another Zone.") if zone.nested
      end

      def faces(zone, index: nil)
        index ? index.faces(zone) : scan_faces(zone)
      end

      def scan_faces(zone)
        found = []
        walk_faces(zone.entity.entities, [], [], zone.transform, zone, found)
        found
      end

      # Every Face the Zone Group holds, its envelope or not: the members whose stamps and records identity
      # maintenance keeps in step with the Zone (the stamp writer, Zone copy repair). No envelope read uses it.
      def member_faces(zone)
        found = []
        walk_faces(zone.entity.entities, [], [], zone.transform, zone, found, :envelope => false)
        found
      end

      # Whether an entity carries a Face record, readable or not: the classified state envelope exclusion reads,
      # public so a feature placing marks above Zone Faces can tell which it would reach.
      def classified_face?(entity)
        entity.is_a?(Sketchup::Face) && Faces::FACE_STORE.marks?(entity)
      end

      # Whether an entity carries a Zone record, readable or not.
      def zone_record?(entity)
        ZONE_STORE.marks?(entity)
      end

      # Whether a Face reference names a Face that has left its Zone's envelope, read without write checks, so a
      # lock on the way does not hide it. A reference that does not resolve otherwise is not excluded.
      def outside_envelope?(model, reference, index: nil)
        resolve_face(model, reference, :allow_unassigned => true, :index => index)
        false
      rescue CodedError => error
        error.code == "face.outside_envelope"
      end

      # Whether the Face at the end of `inside` has left its Zone's envelope, so no Zone read, write or export
      # takes it as one of the Zone's Faces. `inside` runs from the first entity inside the Zone Group down to
      # the leaf, as `holding` returns it. Only a Face leaves the envelope: an Edge or a container is never
      # excluded. The rule is the foundation's (Records::EntityStore.envelope_excluded?), so it names no feature
      # (context/CONTRACTS.md, "Zones geometry rules"). A classified Face (one carrying a Face record) leaves
      # only by a record on itself: a record on a container above it does not drop a wall from the envelope.
      def envelope_excluded?(inside)
        face = inside.last
        return false unless face.is_a?(Sketchup::Face) && Records::EntityStore.envelope_excluded?(inside)

        !Faces::FACE_STORE.marks?(face) || Records::EntityStore.envelope_excluded?([face])
      end

      # A null `entity_id` asserts that the Face has no record: once it has one the reference is stale and
      # refuses `target.changed`, so a caller that refreshed only the revision cannot write a Face it did not
      # reread. `allow_unassigned` waives that for the camera and selection views alone; no write passes it
      # (context/CONTRACTS.md, "Geometry records and occurrence references").
      def resolve_face(model, reference, mutable: false, allow_unassigned: false, index: nil)
        zone = resolve_zone(model, reference, :mutable => mutable, :index => index)
        occurrence = face_at(zone, reference.fetch("entity_path"), :mutable => mutable)
        resolve_face_record(occurrence, reference, :mutable => mutable, :allow_unassigned => allow_unassigned) do |id|
          faces_with_id(model, id, :index => index).length > 1
        end
      end

      # A picked Face's live path and the panel's current detached identity facts give the same checks
      # as the strict resolver. A pick missing from those facts goes through the strict resolver instead.
      def resolve_selected_face(model, picked, reference, path:, index:, identities:)
        unless identities&.covers?(reference) && path.all? { |entity| !entity.respond_to?(:valid?) || entity.valid? }
          return resolve_face(model, reference, :mutable => true, :index => index)
        end

        zone = picked.zone
        zone_id = reference.fetch("zone_id")
        raise_target("target.ambiguous",
                     "Zone #{zone_id} occurs more than once.") if identities.duplicate_zone?(zone_id)

        writable_zone!(zone)
        # The live selection already supplies each path member. Apply the same writable checks
        # as explicit resolution without looking these entities up among all their siblings.
        path[zone.path.length...-1].each { |entity| face_container(entity, true, "Face") }
        unlocked_element!(picked.entity, "Face")
        resolve_face_record(picked, reference, :mutable => true, :allow_unassigned => false) do |id|
          identities.duplicate_face?(id)
        end
      end

      def resolve_face_record(occurrence, reference, mutable:, allow_unassigned:)
        zone = occurrence.zone
        entity = occurrence.entity
        record = face_record(entity)
        expected_id = reference["entity_id"]
        if expected_id
          raise_target("target.not_found", "Face #{expected_id} has no assignment record.") unless record
          raise_target("target.changed", "The Face identity has changed.") unless record["id"] == expected_id
          raise_target("target.ambiguous", "Face #{expected_id} occurs more than once.") if yield expected_id
        elsif record && !allow_unassigned
          raise_target("target.changed", "The Face now has an assignment record.")
        end

        stamped_for!(zone, entity)
        unlocked_zone!(zone) if mutable
        occurrence
      end
      private_class_method :resolve_face_record

      def stamped_for!(zone, entity)
        stamp = STAMP_STORE.read(entity)
        return unless stamp && stamp["zone_id"] != zone.record["id"]

        raise_target("target.wrong_zone", "The Face stamp names another Zone.")
      end

      def unlocked_zone!(zone)
        raise_target("target.locked", "The Zone is locked.") if zone.entity.respond_to?(:locked?) && zone.entity.locked?
      end

      # The refusal a write to this Face occurrence meets from its path alone, as `{ code, message }`, or
      # nil. It runs the strict resolver's writable checks over the path without walking the Model, so
      # it cannot see a duplicated Zone or Face id: a pointer move may ask it, and the write itself
      # still resolves strictly.
      def write_refusal(occurrence, children: nil)
        element_write_refusal(occurrence.zone, occurrence.path, :children => children)
      end

      # The same refusal for any drawing element inside a Zone occurrence, by its path inside the Zone.
      # `noun` is the caller's word for the element, used in the messages. A read over many paths passes
      # one `children` lookup (ChildLookup) to every call.
      def element_write_refusal(zone, entity_path, noun: "Face", children: nil)
        writable_zone!(zone)
        entity, = resolve_face_path(zone, integer_path(entity_path), true, :noun => noun, :children => children)
        stamped_for!(zone, entity)
        unlocked_zone!(zone)
        nil
      rescue CodedError => error
        { "code" => error.code, "message" => error.message }
      end

      # A Face-shaped reference (`zone_id`, `zone_path`, `entity_path`) resolved strictly to the drawing
      # element it names, of any kind: the Zone by id and path, every step inside it, and, when `mutable`,
      # what a write through that path refuses. It reads no record on the element and checks no kind; an
      # owner storing records on other elements checks both itself. Returns an ElementOccurrence. Its
      # `index:` is a Zones::Index, as for the Zone and Face targets.
      def resolve_element(model, reference, noun:, mutable: false, index: nil)
        zone = resolve_zone(model, reference, :mutable => mutable, :index => index)
        path = integer_path(reference.fetch("entity_path"))
        raise_target("target.not_found", "The #{noun} path is empty.") if path.empty?

        entity, transform, entities = resolve_face_path(zone, path, mutable, :noun => noun)
        stamped_for!(zone, entity)
        unlocked_zone!(zone) if mutable
        ElementOccurrence.new(:entity => entity, :zone => zone, :path => path, :transform => transform,
                              :entities => entities)
      end

      # The Zone reference target's `locate:` (Records::ReferenceTarget): the strict resolver, so a
      # feature requiring Zones reaches the live Zone Group publicly, with the same refusals. As for
      # every located entity, `transform` is the Zone's parent-to-world transform; the Zone's contents
      # map to world through `transform * entity.transformation`. Its read-phase `index:` is a Zones::Index.
      def locate_zone(model, reference, mutable:, index: nil)
        zone = resolve_zone(model, reference, :mutable => mutable, :index => index)
        unlocked_zone!(zone) if mutable
        parent_path = zone.path[0...-1]
        Records::LocatedEntity.new(:kind => REFERENCE_KIND, :reference => DeepCopy.call(reference),
                                   :entity => zone.entity, :entities => collection_at(model, parent_path),
                                   :transform => zone.transform * zone.entity.transformation.inverse,
                                   :parent_path => parent_path)
      end

      # The Face reference target's `locate:` (Records::ReferenceTarget): the owner's strict resolution,
      # so a reference read before the Face gained a record refuses rather than naming a different one.
      # Its read-phase `index:` is a Zones::Index.
      def locate_face(model, reference, mutable:, index: nil)
        occurrence = resolve_face(model, reference, :mutable => mutable, :index => index)
        Records::LocatedEntity.new(:kind => Faces::REFERENCE_KIND, :reference => DeepCopy.call(reference),
                                   :entity => occurrence.entity, :entities => occurrence.entities,
                                   :transform => occurrence.transform,
                                   :parent_path => occurrence.zone.path + occurrence.path[0...-1])
      end

      # The Face occurrence a root-to-Face persistent-id path names, or nil when the path no longer
      # resolves uniquely or names no Zone Face. A read, under the same rule as `occurrence_for_path`.
      def occurrence_at(scope_or_model, path, children: nil)
        scope = Scope.coerce(scope_or_model)
        found = entities_along(scope.model, path, :children => children)
        return nil unless found && scope.contains_entities?(found)

        occurrence_for_path(found, :allow_lock_for => scope.allow_version_lock? ? scope : nil)
      end

      # Which Zone occurrence holds the entity a root-to-entity persistent-id path names, read along that
      # path alone, as a Containment. The Zone is the innermost one above the entity, by the rule
      # `occurrence_for_path` applies to Faces; any drawing element may be the leaf. Without a Zone it
      # carries the reason: `not_found` (a step missing or repeated), `not_a_drawing_element`,
      # `cutting_instance` (a cutting component above it), `outside_zone` or `outside_envelope` (a Face inside a
      # Zone that has left its envelope, `envelope_excluded?`). Like `occurrence_for_path` it
      # proves no identity; a write still resolves strictly.
      def containment(scope_or_model, path, children: nil)
        scope = Scope.coerce(scope_or_model)
        entities = entities_along(scope.model, path, :children => children)
        return Containment.new(:reason => "not_found") unless entities && scope.contains_entities?(entities)

        allow_lock_for = scope.allow_version_lock? ? scope : nil
        zone, inside, reason = holding(entities, :allow_lock_for => allow_lock_for)
        return Containment.new(:reason => reason) unless zone

        entity_path = inside.map(&:persistent_id)
        Containment.new(:zone => zone, :entity_path => entity_path,
                        :write_refusal => element_write_refusal(zone, entity_path, :noun => entities.last.typename,
                                                                                   :children => children))
      end

      # The entities a root-to-entity path names, each the unique child of the one before, or nil when
      # a step is missing or repeated.
      def entities_along(model, path, children: nil)
        OccurrencePath.along(model, path, :lookup => children)
      end

      # Why one picked root-to-entity list names no Zone Face occurrence, with `containment`'s reasons
      # (`outside_zone`, `outside_envelope` and the rest), or nil when it names one. Read along the pick alone,
      # as `occurrence_for_path` is, so a tool can say why a pointer move found nothing.
      def pick_reason(path)
        holding(Array(path))[2]
      end

      # The occurrence one picked instance path names, or nil when the path reaches no Face or the
      # Face lies inside no Zone. Nothing here walks the Model: the pick already knows the whole
      # root-to-leaf path, and a viewport tool picks once per pointer move.
      #
      # This is the read half only. It answers what the pointer is over; it proves nothing about
      # identity, ambiguity or whether the Zone can be written to. A gesture built from these
      # references still resolves each one through `resolve_face` before anything is written, which
      # is where a duplicated id or a changed path is caught.
      def occurrence_for_path(path, allow_lock_for: nil)
        entities = Array(path)
        face = entities.last
        return nil unless face.is_a?(Sketchup::Face)

        zone, inside, = holding(entities, :allow_lock_for => allow_lock_for)
        return nil unless zone

        transform = inside[0...-1].reduce(zone.transform) { |carried, entity| carried * entity.transformation }
        FaceOccurrence.new(:entity => face, :zone => zone, :path => inside.map(&:persistent_id),
                           :transform => transform, :entities => contents(entities[-2]))
      end

      # The Zone occurrence holding the last of a root-to-entity list and the entities from inside it to
      # the leaf, as `[zone, inside, nil]`, or `[nil, nil, reason]` (see `containment`).
      def holding(entities, allow_lock_for: nil)
        return [nil, nil, "not_a_drawing_element"] unless entities.last.is_a?(Sketchup::Drawingelement)
        return [nil, nil, "cutting_instance"] if entities[0...-1].any? { |entity| cutting_component?(entity) }

        # The innermost Zone above the leaf, because that is the one whose Faces this Face is among:
        # `walk_faces` stops descending at a nested Zone, so an outer Zone does not own it. Taking
        # the outer one instead would build a reference the resolver accepts, since it descends a
        # Group without checking for a Zone record, and the gesture would stamp the Face with the
        # wrong Zone.
        zone_index = entities[0...-1].rindex { |entity| entity.is_a?(Sketchup::Group) && ZONE_STORE.read(entity) }
        return [nil, nil, "outside_zone"] unless zone_index

        inside = entities[(zone_index + 1)..-1]
        return [nil, nil, "outside_envelope"] if envelope_excluded?(inside)

        zone = zone_for_path(entities[0..zone_index],
                             entities[0...zone_index].any? { |entity| ZONE_STORE.read(entity) },
                             :allow_lock_for => allow_lock_for)
        [zone, inside, nil]
      end

      # The Zone occurrence for a root-to-Zone entity path, composed exactly as `walk_zones` does.
      def zone_for_path(entities, nested, allow_lock_for: nil)
        transform = entities.reduce(identity) { |carried, entity| carried * entity.transformation }
        locked = entities[0...-1].any? do |entity|
          (entity.locked? && !allow_lock_for&.exempt_version_entity?(entity)) ||
            BuildingVersions.locked_entity?(entity)
        end
        ZoneOccurrence.new(:entity => entities.last, :path => entities.map(&:persistent_id),
                           :transform => transform, :record => Schema.validate!(Names.read(entities.last)),
                           :shared_definition => entities.any? { |entity| shared_storage?(entity) },
                           :nested => nested, :locked_parent => locked)
      end

      # One Face inside an already-resolved Zone occurrence, by path alone. Identity repair needs
      # this: the Zone id it is about to replace is duplicated, so the id-keyed resolver would
      # refuse the very ambiguity the repair exists to remove.
      # `envelope: false` is identity maintenance's: it reaches a member Face that has left the envelope.
      def face_at(zone, entity_path, mutable: false, envelope: true)
        path = integer_path(entity_path)
        entity, transform, entities = resolve_face_path(zone, path, mutable, :envelope => envelope)
        unless entity.is_a?(Sketchup::Face)
          raise_target("target.wrong_kind", "The occurrence does not resolve to a Face.")
        end

        FaceOccurrence.new(:entity => entity, :zone => zone, :path => path, :transform => transform,
                           :entities => entities)
      end

      # Every container on the path is checked the way `walk_faces` bounds a Zone's Faces: a child
      # carrying a Zone record owns what is inside it, so a path
      # through one names a Face this Zone does not own, for reads and writes alike. A Group whose
      # definition another Group shares is storage both placements write through, so a mutable path
      # refuses it and asks for it to be opened, which gives that placement its own definition. The
      # rule holds for any element at the end of the path; `noun` names it in the messages. A Face that has
      # left the Zone's envelope refuses `face.outside_envelope`, for reads and writes alike.
      def resolve_face_path(zone, path, mutable, noun: "Face", children: nil, envelope: true)
        current = zone.entity.entities
        transform = zone.transform
        entity = nil
        inside = []
        path.each_with_index do |persistent_id, index|
          entity = unique_entity(current, persistent_id, :children => children)
          inside << entity
          break if index == path.length - 1

          current = face_container(entity, mutable, noun)
          transform *= entity.transformation
        end
        if envelope && envelope_excluded?(inside)
          raise_target("face.outside_envelope", "That Face is not part of the Zone's envelope.")
        end
        # A locked container at the end of the path refuses a write to itself, as one above it does.
        unlocked_element!(entity, noun) if mutable
        [entity, transform, current]
      end

      def face_container(entity, mutable, noun)
        if BuildingVersions.version_entity?(entity)
          raise_target("target.not_found", "The #{noun} path crosses another Building Version.")
        elsif ZONE_STORE.read(entity)
          raise_target("target.wrong_hierarchy", "The #{noun} path crosses another Zone.")
        elsif entity.is_a?(Sketchup::ComponentInstance)
          if cutting_component?(entity)
            raise_target("target.wrong_kind", "Cutting component geometry is not part of the Zone.")
          end
          raise_target("target.shared_definition", "That #{noun} is inside shared component storage.") if mutable
          entity.definition.entities
        elsif entity.is_a?(Sketchup::Group)
          raise_target("target.locked", "The #{noun} is inside a locked Group.") if mutable && entity.locked?
          if mutable && shared_storage?(entity)
            raise_target("target.shared_definition",
                         "That #{noun} is inside a Group shared with a copy. Open that Group with Edit Group, or " \
                         "double-click it, then close it, and try again.")
          end
          entity.entities
        else
          raise_target("target.wrong_kind", "The occurrence path passes through a non-container entity.")
        end
      end

      def unlocked_element!(entity, noun)
        if entity.respond_to?(:locked?) && entity.locked?
          raise_target("target.locked", "The #{noun} is locked.")
        end
      end
      private_class_method :face_container, :unlocked_element!

      # The identity of one Face occurrence inside a gesture: the full root-to-Face persistent-id
      # path. Two references naming the same Face deduplicate to one affected target.
      def key(reference)
        [integer_path(reference.fetch("zone_path")), integer_path(reference.fetch("entity_path"))]
      end

      def active_path(model)
        Array(model.active_path).map(&:persistent_id)
      end

      def entities_at(model, path)
        Operations::EntityScope.new(path).resolve(model)
      end

      def face_record(face)
        Faces::FACE_STORE.read(face)
      end

      def faces_with_id(model, id, index: nil)
        return index.check!(model).faces_with_id(id) if index

        zones(model).flat_map { |zone| faces(zone) }.select do |face|
          face_record(face.entity)&.fetch("id", nil) == id
        end
      end

      def identity
        Geom::Transformation.new
      end

      def integer_path(value)
        Array(value).map { |id| Integer(id) }
      rescue ArgumentError, TypeError
        raise_target("params.invalid", "Occurrence paths contain only persistent-id integers.")
      end

      # The children of `entities` with one persistent id, from the read's ChildLookup when it passes one.
      def with_id(entities, persistent_id, children)
        return children.matching(entities, persistent_id) if children

        entities.to_a.select { |entity| entity.persistent_id == persistent_id }
      end

      def unique_entity(entities, persistent_id, children: nil)
        matches = with_id(entities, persistent_id, children)
        raise_target("target.not_found", "Entity #{persistent_id} no longer exists.") if matches.empty?
        raise_target("target.ambiguous", "Entity #{persistent_id} resolves more than once.") if matches.length > 1

        matches.first
      end

      # `shared`, `inside_zone` and `locked` are what the containers above `entities` pass down: shared
      # storage, an enclosing Zone, and a lock. `strays`, when given, collects [entity, path] for each Zone
      # record on a ComponentInstance (component_findings). `free` (Records::RecordFree) passes a container by.
      def walk_zones(entities, path, transform, found, shared:, inside_zone:, locked:, free:, strays: nil,
                     descend_versions: false)
        entities.each do |entity|
          next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          next if cutting_component?(entity)

          version_container = BuildingVersions.version_entity?(entity)
          next if version_container && !descend_versions
          next if free.skip?(entity)

          child_path = path + [entity.persistent_id]
          child_transform = transform * entity.transformation
          record = Names.read(entity)
          child_shared = shared || shared_storage?(entity)
          if record && !entity.is_a?(Sketchup::Group)
            Schema.validate!(record)
            strays&.push([entity, child_path])
          elsif record
            Schema.validate!(record)
            found << ZoneOccurrence.new(:entity => entity, :path => child_path, :transform => child_transform,
                                        :record => record, :shared_definition => child_shared,
                                        :nested => inside_zone, :locked_parent => locked)
          end
          child_entities = entity.is_a?(Sketchup::Group) ? entity.entities : entity.definition.entities
          # A stray record is no Zone, so a Zone Group inside it is not nested.
          zone = !record.nil? && entity.is_a?(Sketchup::Group)
          child_locked = locked || entity.locked?
          walk_zones(child_entities, child_path, child_transform, found,
                     :shared => child_shared, :inside_zone => inside_zone || zone,
                     :locked => child_locked, :free => free, :strays => strays,
                     :descend_versions => descend_versions)
        end
      end

      # Whether this container's contents are storage more than one occurrence writes through.
      #
      # Copying a Group in SketchUp does not copy what is inside it: both Groups become instances of
      # one definition and share every Face in it, while each instance keeps its own Zone record.
      # So a copied Zone has a duplicated id and shared members at the same time, and editing either
      # occurrence's Faces edits the other's. Measured on 26.1.188, 2026-09-20; before this, a
      # copied Zone read as ambiguous but not shared, and repairing it rewrote the original's Faces.
      def shared_storage?(entity)
        return true if entity.is_a?(Sketchup::ComponentInstance)
        return false unless entity.respond_to?(:definition)

        definition = entity.definition
        definition.respond_to?(:instances) && definition.instances.length > 1
      end

      # `containers` are the Groups and components from inside the Zone down to `entities`, so each Face's
      # `inside` list is `containers + [face]`.
      def walk_faces(entities, path, containers, transform, zone, found, envelope: true)
        entities.each do |entity|
          child_path = path + [entity.persistent_id]
          if entity.is_a?(Sketchup::Face)
            next if envelope && envelope_excluded?(containers + [entity])

            found << FaceOccurrence.new(:entity => entity, :zone => zone, :path => child_path,
                                        :transform => transform, :entities => entities)
          elsif entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
            next if BuildingVersions.version_entity?(entity) || Records::EntityStore.skips_walk?(entity) ||
                    ZONE_STORE.read(entity) || cutting_component?(entity)

            child_entities = entity.is_a?(Sketchup::Group) ? entity.entities : entity.definition.entities
            walk_faces(child_entities, child_path, containers + [entity], transform * entity.transformation, zone,
                       found, :envelope => envelope)
          end
        end
      end

      # The collection a root-to-container path names, through Groups and ComponentInstances alike.
      def collection_at(model, path)
        path.reduce(OccurrencePath.root_entities(model)) do |entities, persistent_id|
          contents(unique_entity(entities, persistent_id))
        end
      end

      def contents(container)
        container.is_a?(Sketchup::Group) ? container.entities : container.definition.entities
      end

      def cutting_component?(entity)
        entity.is_a?(Sketchup::ComponentInstance) && entity.definition.behavior.cuts_opening?
      end

      def raise_target(code, message)
        raise CodedError.new(code, message)
      end
      private_class_method :resolve_face_path, :walk_zones, :holding, :entities_along, :walk_faces, :raise_target,
                           :with_id, :zone_for_path, :cutting_component?, :contents, :collection_at,
                           :writable_zone!, :unlocked_zone!, :stamped_for!
    end
  end
end
