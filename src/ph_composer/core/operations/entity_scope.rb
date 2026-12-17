# frozen_string_literal: true

module PhComposer
  module Operations
    # One explicit Entities collection and a canonical snapshot used only to verify a host abort.
    # Paths contain Group persistent ids from the Model root. Component definitions are refused for
    # mutations because their storage is shared by every instance.
    #
    # `members` are the persistent ids directly in the collection whose contents the step can change, for a step
    # that otherwise writes only on records. Outside them, at any depth, a Group or component holding no record
    # (Records::RecordFree) is fingerprinted as itself and the count of what is directly in it, not entity by
    # entity, so the cost does not follow a drawing beside the building. Without `members` everything is read.
    class EntityScope
      attr_reader :path, :members

      def initialize(path, members: nil)
        @path = Array(path).map { |id| Integer(id) }.freeze
        @members = members && members.map { |id| Integer(id) }.freeze
      end

      def capture(model)
        free = Records::RecordFree.for(model)
        @counted = {}
        digest(model) do |container|
          free.skip?(container).tap { |skipped| @counted[container.persistent_id] = true if skipped }
        end
      end

      # A container counted at capture is counted again only while it still holds no record. Nothing the session
      # keeps is trusted for that: this reads each one whole.
      def unchanged?(model, before)
        free = Records::RecordFree.new { true }
        digest(model) { |container| @counted.key?(container.persistent_id) && free.skip?(container) } == before
      rescue StandardError
        false
      end

      # One scope covering both steps' changes to this path: contents are read whole if either reads them whole.
      def merge(other)
        return self if members.nil?
        return other if other.members.nil?

        self.class.new(path, :members => members | other.members)
      end

      def resolve(model)
        path.reduce(model.entities) do |entities, persistent_id|
          entity = find(entities, persistent_id)
          unless entity.is_a?(Sketchup::Group)
            raise CodedError.new("target.shared_definition", "That edit path is not a unique Group occurrence.")
          end

          entity.entities
        end
      end

      def find(entities, persistent_id)
        matches = entities.to_a.select { |entity| entity.persistent_id == persistent_id }
        unless matches.length == 1
          raise CodedError.new("target.not_found", "Entity #{persistent_id} no longer resolves uniquely.")
        end

        matches.first
      end

      private

      # The block answers whether a container outside `members` is only counted.
      def digest(model, &counted)
        CanonicalJson.digest(fingerprint(resolve(model), members && counted, (members || []).to_h { |id| [id, true] }))
      end

      # `counted` is nil where everything is read whole, as it is inside `whole`, the members by id.
      def fingerprint(entities, counted, whole = {})
        entities.to_a.map { |entity| fingerprint_entity(entity, whole.key?(entity.persistent_id) ? nil : counted) }
                .sort_by { |row| row.fetch("persistent_id") }
      end

      def fingerprint_entity(entity, counted)
        value = {
          "kind" => entity.class.name,
          "persistent_id" => entity.persistent_id,
          "dictionaries" => dictionaries(entity)
        }
        value["name"] = entity.name.to_s if entity.respond_to?(:name)
        value["transformation"] = entity.transformation.to_a if entity.respond_to?(:transformation)
        if counted && Records::RecordFree.container?(entity) && counted.call(entity)
          value["definition"] = entity.definition.persistent_id
          value["entity_count"] = entity.definition.entities.length
        elsif entity.is_a?(Sketchup::Face)
          value["loops"] = entity.loops.map do |loop|
            loop.vertices.map { |vertex| point(vertex.position) }
          end
        elsif entity.is_a?(Sketchup::Edge)
          value["vertices"] = [point(entity.start.position), point(entity.end.position)]
        elsif entity.respond_to?(:entities)
          value["entities"] = fingerprint(entity.entities, counted)
        elsif entity.respond_to?(:definition)
          value["definition_guid"] = entity.definition.guid.to_s
          value["entities"] = fingerprint(entity.definition.entities, counted)
        end
        value
      end

      def dictionaries(entity)
        collection = entity.attribute_dictionaries
        return {} unless collection

        collection.to_a.select { |dictionary| dictionary.name.start_with?("ph_composer.") }
                  .sort_by(&:name).to_h do |dictionary|
          values = {}
          dictionary.each { |key, value| values[key.to_s] = value }
          [dictionary.name, values]
        end
      end

      def point(value)
        [value.x.to_f.round(COORDINATE_DECIMALS), value.y.to_f.round(COORDINATE_DECIMALS),
         value.z.to_f.round(COORDINATE_DECIMALS)]
      end
    end
  end
end
