# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Operations
    # One explicit Entities collection and a canonical snapshot used only to verify a host abort.
    # Paths contain Group persistent ids from the Model root. Component definitions are refused for
    # mutations because their storage is shared by every instance.
    #
    # `members` are the persistent ids directly in the collection whose contents the step can change, for a step
    # that otherwise writes only on records. Outside them, at any depth, a Group or component holding no record
    # (Records::RecordFree) is fingerprinted as itself and the count of what is directly in it, not entity by
    # entity, so the cost does not follow a drawing beside the building. Without `members` everything is read, except
    # a container every walk passes by (Records::EntityStore.skips_walk?), which is always fingerprinted that way
    # unless it is itself a member.
    class EntityScope
      # @rbs @counted: Hash[Integer, bool]

      attr_reader :path #: Array[Integer]
      attr_reader :members #: Array[Integer]?

      # Preserve named mutation targets even when another step covers the whole collection.
      attr_reader :targets #: Array[Integer]

      # @rbs (Array[Integer | String]? path, ?members: Array[Integer | String]?, ?targets: Array[Integer]) -> void
      def initialize(path, members: nil, targets: [])
        @path = Array(path).map { |id| Integer(id) }.freeze
        @members = members && members.map { |id| Integer(id) }.freeze
        @targets = (@members || targets).freeze
        @counted = {}
      end

      # A step that can change one existing member, including anything inside it.
      #
      # @rbs (Array[Integer] path) -> EntityScope
      def self.for_member(path)
        new(path[0...-1], :members => [path.fetch(-1)])
      end

      # Batch by parent before adding scopes so a large selection does not repeatedly merge growing id lists.
      #
      # @rbs (Array[Array[Integer]] paths) -> Array[EntityScope]
      def self.for_members(paths)
        paths.group_by { |path| path[0...-1] }.map do |parent, group|
          new(parent, :members => group.map { |path| path.fetch(-1) }.uniq)
        end
      end

      # @rbs (Sketchup::Model model) -> String
      def capture(model)
        free = Records::RecordFree.for(model)
        @counted = {}
        digest(model) do |container|
          free.skip?(container).tap { |skipped| @counted[container.persistent_id] = true if skipped }
        end
      end

      # A container counted at capture is counted again only while it still holds no record. Nothing the session
      # keeps is trusted for that: this reads each one whole.
      #
      # @rbs (Sketchup::Model model, String before) -> bool
      def unchanged?(model, before)
        free = Records::RecordFree.new(:model => model) { true }
        digest(model) { |container| @counted.key?(container.persistent_id) && free.skip?(container) } == before
      rescue StandardError
        false
      end

      # One scope covering both steps' changes to this path: contents are read whole if either reads them whole.
      #
      # @rbs (EntityScope other) -> EntityScope
      def merge(other)
        self_members = @members
        other_members = other.members
        if self_members.nil? || other_members.nil?
          return self.class.new(path, :targets => targets | other.targets)
        end

        self.class.new(path, :members => self_members | other_members)
      end

      # @rbs (Sketchup::Model model) -> Sketchup::Entities
      def resolve(model)
        path.reduce(model.entities) do |entities, persistent_id|
          entity = find(entities, persistent_id)
          unless entity.is_a?(Sketchup::Group)
            raise CodedError.new("target.shared_definition", "That edit path is not a unique Group occurrence.")
          end

          entity.entities
        end
      end

      # @rbs (Sketchup::Entities entities, Integer persistent_id) -> Sketchup::Drawingelement
      def find(entities, persistent_id)
        matches = entities.to_a.select { |entity| entity.persistent_id == persistent_id }
        unless matches.length == 1
          raise CodedError.new("target.not_found", "Entity #{persistent_id} no longer resolves uniquely.")
        end

        matches.first || raise(
          CodedError.new("target.not_found", "Entity #{persistent_id} no longer resolves uniquely.")
        )
      end

      private

      # The block answers whether a container outside `members` is only counted.
      #
      # @rbs (Sketchup::Model model) ?{ (Sketchup::Group | Sketchup::ComponentInstance) -> bool } -> String
      def digest(model, &counted)
        whole = {} #: Hash[Integer, bool]
        targets.each { |id| whole[id] = true }
        entities, inside_record = resolve_with_ancestry(model)
        CanonicalJson.digest(fingerprint(entities, @members && counted, whole,
                                         :model => model, :inside_record => inside_record))
      end

      # @rbs (Sketchup::Model model) -> [Sketchup::Entities, bool]
      def resolve_with_ancestry(model)
        inside_record = false
        entities = path.reduce(model.entities) do |collection, persistent_id|
          entity = find(collection, persistent_id)
          unless entity.is_a?(Sketchup::Group)
            raise CodedError.new("target.shared_definition", "That edit path is not a unique Group occurrence.")
          end

          inside_record ||= ExcludedTags.protected_container?(entity)
          entity.entities
        end
        [entities, inside_record]
      end

      # `counted` is nil where everything is read whole, as it is inside `whole`, the members by id.
      #
      # @rbs (Sketchup::Entities entities, Proc? counted, ?Hash[Integer, bool] whole,
      #       ?model: Sketchup::Model?, ?inside_record: bool) -> Array[Hash[String, untyped]]
      def fingerprint(entities, counted, whole = {}, model: nil, inside_record: false)
        entities.to_a.map do |entity|
          member = whole.key?(entity.persistent_id)
          fingerprint_entity(entity, member ? nil : counted,
                             :member => member, :model => model, :inside_record => inside_record)
        end.sort_by { |row| row.fetch("persistent_id") }
      end

      # @rbs (Sketchup::Drawingelement entity, Proc? counted, ?member: bool,
      #       ?model: Sketchup::Model?, ?inside_record: bool) -> Hash[String, untyped]
      def fingerprint_entity(entity, counted, member: false, model: nil, inside_record: false)
        value = {
          "kind" => entity.class.name,
          "persistent_id" => entity.persistent_id,
          "dictionaries" => dictionaries(entity)
        } #: Hash[String, untyped]
        value["name"] = entity.name.to_s if entity.respond_to?(:name) # steep:ignore NoMethod
        value["transformation"] = entity.transformation.to_a if entity.respond_to?(:transformation)
        passed_by = !member && ExcludedTags.passed_by?(model, entity, :inside_record => inside_record)
        if Records::RecordFree.container?(entity) && (passed_by || counted&.call(entity))
          container = entity #: Sketchup::Group | Sketchup::ComponentInstance
          value["definition"] = container.definition.persistent_id
          value["entity_count"] = container.definition.entities.length
        elsif entity.is_a?(Sketchup::Face)
          value["loops"] = entity.loops.map do |loop|
            loop.vertices.map { |vertex| point(vertex.position) }
          end
        elsif entity.is_a?(Sketchup::Edge)
          value["vertices"] = [point(entity.start.position), point(entity.end.position)]
        elsif entity.respond_to?(:entities)
          child_inside = inside_record || ExcludedTags.protected_container?(entity)
          child_entities = entity.entities # steep:ignore NoMethod
          value["entities"] = fingerprint(child_entities, counted, {},
                                          :model => model, :inside_record => child_inside)
        elsif entity.respond_to?(:definition)
          definition = entity.definition # steep:ignore NoMethod
          value["definition_guid"] = definition.guid.to_s
          child_inside = inside_record || ExcludedTags.protected_container?(entity)
          value["entities"] = fingerprint(definition.entities, counted, {},
                                          :model => model, :inside_record => child_inside)
        end
        value
      end

      # @rbs (Sketchup::Entity entity) -> Hash[String, Hash[String, untyped]]
      def dictionaries(entity)
        collection = entity.attribute_dictionaries
        return {} unless collection

        result = {} #: Hash[String, Hash[String, untyped]]
        collection.to_a.select { |dictionary| dictionary.name.start_with?("ph_composer.") }
                  .sort_by(&:name).each do |dictionary|
          values = {} #: Hash[String, untyped]
          dictionary.each { |key, value| values[key.to_s] = value }
          result[dictionary.name] = values
        end
        result
      end

      # @rbs (Geom::Point3d value) -> Array[Float | Integer]
      def point(value)
        [value.x.to_f.round(COORDINATE_DECIMALS), value.y.to_f.round(COORDINATE_DECIMALS),
         value.z.to_f.round(COORDINATE_DECIMALS)]
      end
    end
  end
end
