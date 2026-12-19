# frozen_string_literal: true

require "set"
require_relative "state"
require_relative "generated_geometry"
require_relative "../placement/host"
require_relative "../placement/host_frame"
require_relative "../placement/outline_index"

module PhComposer
  module Windows
    module Units
      # One Window inventory per action or read, with no private Zone dictionaries. The Zones reads are
      # made on first use and once: the glued hosts' `host_context` rows and the Zone states when a
      # Unit's own host is asked for, and the Face target's read-phase index when a host is located.
      # Placing on one explicit host makes none of them. Include unglued occurrences when measuring
      # same-plane conflicts. The outline index, definition index, definition geometry checks, parsed
      # transforms, host frames, and each Type's primary definition are also cached for the read so
      # repeated Units do not recompute them.
      class ReadContext
        attr_reader :occurrences

        def initialize(request)
          @request = request
          @occurrences = Occurrences.all(request.respond_to?(:scope) ? request.scope : request.model)
          @types = request.engine.ids(TYPE_KIND).to_h { |id| [id, request.engine.find(TYPE_KIND, id)] }
          @hosts = {}
          @host_frames = {}
          @explicit_hosts = {}
          @primary_definitions = {}
          @plans = {}
          @definition_index = nil
          @definition_matches = {}
          @polygon_plans = {}
          @transforms = {}
          @authored_outlines = {}
        end

        def type(item)
          @types[item.record.fetch("window_type_id")]
        end

        def plan(type)
          @plans[type.fetch("id")] ||= DefinitionPlan.build(type)
        end

        def definition_index
          @definition_index ||= DefinitionIndex.read(@request.model)
        end

        def definition_matches?(definition, type)
          type_id = type.fetch("id")
          raw_stamp = definition.get_attribute(DEFINITION_STORE.dictionary, DEFINITION_STORE.key)
          key = [definition.object_id, type_id, raw_stamp]
          return @definition_matches[key] if @definition_matches.key?(key)

          @definition_matches[key] = DefinitionGeometry.matches?(definition, :type_id => type_id, :plan => plan(type))
        end

        def transform(item)
          @transforms[item.path] ||= WorldGeometry.parse_transform(item.transform.to_a)
        end

        def authored_outline(item)
          @authored_outlines[item.path]
        end

        def host_frame(host)
          return nil unless host

          @host_frames[host.geometry.object_id] ||= Placement::HostFrame.new(host.geometry)
        end

        def polygon(item)
          plan, authored_used = polygon_plan(item.entity.definition, item.record.fetch("window_type_id"), type(item))
          outline = WorldGeometry.polygon_parsed(plan.outer_polygon_m, transform(item))
          @authored_outlines[item.path] = outline if authored_used
          outline
        end

        # Uncertain native geometry remains readable, but cannot supply a mutation footprint.
        # Malformed persisted records continue to refuse rather than disappearing from reads.
        def read_polygon(item)
          polygon(item)
        rescue CodedError => error
          raise unless error.code == "window.type_geometry_unknown"

          nil
        end

        # Every Unit's world outline that `read_polygon` answers, indexed by occurrence path, for same-plane
        # conflict tests. A Unit whose native geometry is unknown has no outline here.
        def outline_index
          @outline_index ||= begin
            outlines = occurrences.each_with_object({}) do |item, found|
              polygon = read_polygon(item)
              found[item.path] = polygon if polygon
            end
            Placement::OutlineIndex.new(outlines)
          end
        end

        # The primary definition of the Type `type_id`, or nil when the definition index names one that no
        # longer matches the Type.
        def primary_definition(type_id)
          return @primary_definitions[type_id] if @primary_definitions.key?(type_id)

          @primary_definitions[type_id] = begin
            DefinitionIndex.resolve(@request.model, type_id)
          rescue CodedError => error
            raise unless error.code == "window.definition_missing"

            nil
          end
        end

        def other_polygons(except: [])
          outsider_outlines(:except => except).values
        end

        # Every Unit's world outline but those at `except`, keyed by occurrence path. Refuses when one of them
        # has unknown native geometry, as `polygon` does.
        def outsider_outlines(except: [])
          excluded = except.to_set
          occurrences.each_with_object({}) do |item, found|
            found[item.path] = polygon(item) unless excluded.include?(item.path)
          end
        end

        # The Zone Face a Unit is glued to, or nil. Writable hosts are located through Zones' resolver.
        def host(item, writable: true)
          path = glued_path(item)
          row = path && rows[path]
          return nil unless row

          @hosts[[path, writable]] ||= if writable
                                         Placement::Hosts.writable(@request, row.fetch("reference"),
                                                                   :row => row,
                                                                   :index => locate_index)
                                       else
                                         Placement::Hosts.read(item.entity.glued_to, item.path[0...-1],
                                                               item.parent_transform, row,
                                                               Placement::Hosts.zone_state(zone_states,
                                                                                           row))
                                       end
        end

        # The writable host an explicit Face reference names, located once. A caller about to ask for several
        # passes `batch`, and they share one walk of the Zones instead of making one each.
        def host_reference(reference, batch: false)
          @explicit_hosts[reference] ||= Placement::Hosts.writable(@request, reference,
                                                                   :index => batch ? locate_index : nil)
        end

        # The Zone Faces beside a Unit in its own parent storage that could host it: writable, in a found
        # Zone, and raising no Window condition. An unclassified Face is open to Place and to this.
        # Read-only hosts, as a pick's are.
        def sibling_hosts(item)
          parent = item.path[0...-1]
          faces = item.entity.parent.entities.to_a.grep(Sketchup::Face)
          found = Placement::Hosts.context(@request, faces.map { |face| parent + [face.persistent_id] })
          faces.filter_map do |face|
            row = found[parent + [face.persistent_id]]
            next unless row && !row["write_refusal"]

            values = row.fetch("values")
            next unless values.empty? || Placement::Hosts.conditions(values, :zoned => true).empty?

            state = Placement::Hosts.zone_state(zone_states, row)
            state == "found" ? Placement::Hosts.read(face, parent, item.parent_transform, row, state) : nil
          end
        end

        # The occurrence reference of the Zone Face a Unit is glued to, or nil.
        def glued_reference(item)
          path = glued_path(item)
          path && rows[path]&.fetch("reference")
        end

        private

        def polygon_plan(definition, type_id, authored)
          raw_stamp = definition.get_attribute(DEFINITION_STORE.dictionary, DEFINITION_STORE.key)
          key = [definition.object_id, type_id, raw_stamp]
          if @polygon_plans.key?(key)
            cached_plan, authored_used, error = @polygon_plans[key]
            raise error if error

            return [cached_plan, authored_used]
          end

          resolved_plan, authored_used = resolve_polygon_plan(definition, type_id, authored)
          @polygon_plans[key] = [resolved_plan, authored_used, nil]
          [resolved_plan, authored_used]
        rescue CodedError => error
          @polygon_plans[key] = [nil, false, error] if key
          raise
        end

        def resolve_polygon_plan(definition, type_id, authored)
          authored_plan = authored && plan(authored)
          primary_id = definition_index[type_id]
          if authored_plan && primary_id == definition.persistent_id &&
             definition_matches?(definition, authored)
            # An all-Empty definition has no pane bounds. Its generation datum still carries
            # a stale native footprint even when the current empty Type has different dimensions.
            stamp = DEFINITION_STORE.read(definition)
            if stamp.key?("generated_size_m")
              generated = GeneratedGeometry.plan(definition, :type_id => type_id)
              unless [authored_plan.width_m, authored_plan.height_m] == [generated.width_m, generated.height_m]
                return [generated, false]
              end
            end
            return [authored_plan, true]
          end

          [GeneratedGeometry.plan(definition, :type_id => type_id), false]
        end

        def rows
          @rows ||= Placement::Hosts.context(@request, @occurrences.filter_map { |item| glued_path(item) })
        end

        def zone_states
          @zone_states ||= Placement::Hosts.zone_states(@request.query(Placement::Hosts::ZONES).fetch("zones"))
        end

        # Shared by every host this read locates, so a batch over many hosts walks the Zones once.
        def locate_index
          @locate_index ||= @request.locate_index(Placement::Hosts::FACE_KIND)
        end

        def glued_path(item)
          face = item.entity.glued_to
          face && item.path[0...-1] + [face.persistent_id]
        end
      end
    end
  end
end
