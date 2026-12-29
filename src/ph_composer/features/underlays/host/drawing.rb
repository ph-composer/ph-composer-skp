# frozen_string_literal: true

module PhComposer
  module Underlays
    # The host side of one underlay: finding its Group at the Model root by record id, reading its record, its
    # tag and its Edges, and the tags it is given. Only this feature reads inside a marked Group.
    module Drawing
      TAG_FOLDER = "CAD Underlays"
      INCHES_PER_M = 1.0 / 0.0254
      # One found underlay: the Group, its root path and its record, nil when the mark cannot be read.
      Found = Data.define(:group, :path, :record)
      # A box on a drawing, in metres in its own coordinates. `edges.list` and Split take an Edge by one rule: an end
      # inside it, its sides included.
      Box = Data.define(:left, :bottom, :right, :top) do
        # From two opposite corners, in either order.
        def self.between(corners)
          (left, right), (bottom, top) = corners.transpose.map(&:minmax)
          new(:left => left, :bottom => bottom, :right => right, :top => top)
        end

        # Whether an Edge with these two ends, [x, y] each, is taken.
        def takes?(start, finish)
          holds?(start) || holds?(finish)
        end

        def holds?(point)
          x, y = point
          x >= left && x <= right && y >= bottom && y <= top
        end
      end

      module_function

      # Every marked Group at the Model root, in persistent-id order. Reads no Group's contents.
      def all(model)
        groups = OccurrencePath.root_entities(model).to_a.select do |entity|
          entity.is_a?(Sketchup::Group) && Schema::STORE.marks?(entity)
        end
        groups.sort_by(&:persistent_id).map do |group|
          Found.new(:group => group, :path => [group.persistent_id], :record => readable(group))
        end
      end

      # The underlay with record `id`, refusing target.not_found when no readable mark at the root carries it.
      def find!(model, id)
        matches = all(model).select { |found| found.record && found.record.fetch("id") == id }
        raise CodedError.new("target.not_found", "No underlay #{id} is in this Model.") if matches.empty?
        if matches.length > 1
          raise CodedError.new("target.ambiguous", "More than one Group carries underlay #{id}.")
        end

        matches.first
      end

      # The record, or nil when it is not valid JSON or not a valid record.
      def readable(group)
        record = Schema::STORE.read(group)
        record.is_a?(Hash) && Schema.record_problems(record).empty? ? record : nil
      rescue CodedError
        nil
      end

      # Refuses underlay.group_open while any Group or component is open for editing.
      def check_closed!(model)
        return if Array(model.active_path).empty?

        raise CodedError.new("underlay.group_open", "A Group is open for editing. Close the open Group first.")
      end

      # The underlay's own tag: the one its record names, and only while the Group is still on it. A stale id, or a
      # Group the user moved to another tag, owns none, so no command renames, hides or removes a user's tag.
      def own_tag(model, found)
        id = found.record && found.record["tag_persistent_id"]
        layer = found.group.layer
        return nil unless id && same_tag?(layer, id) && !same_tag?(model.layers[0], id)

        layer
      end

      # Whether `tag` is the tag with persistent id `id`. Tags are compared by id, never by identity.
      def same_tag?(tag, id)
        !tag.nil? && tag.respond_to?(:persistent_id) && tag.persistent_id == id
      end

      # A new tag named `name`, or `name (2)` and on when a tag already holds it, so a user's own tag is never
      # taken over, inside the CAD Underlays tag folder. A tag joins a folder through `Layer#folder=`.
      def add_tag(model, name)
        tag = model.layers.add(unique_tag_name(model, name))
        tag.folder = model.layers.folders.find { |candidate| candidate.name == TAG_FOLDER } ||
                     model.layers.add_folder(TAG_FOLDER)
        tag
      end

      def unique_tag_name(model, name, except: nil)
        taken = model.layers.to_a.reject { |tag| tag.equal?(except) }.map(&:name)
        candidate = name
        suffix = 1
        candidate = "#{name} (#{suffix += 1})" while taken.include?(candidate)
        candidate
      end

      # One Edge as drawn: `key`, the persistent ids of the Groups and components from the drawing's Group down to
      # it, then its own, which names one occurrence and orders the reads; `transform`, the drawing's own
      # coordinates.
      EdgeAt = Data.define(:key, :edge, :transform)

      # Every Edge in the drawing, at any depth, each once per occurrence. Nothing is converted until asked.
      def edge_occurrences(group)
        found = []
        collect_edges(group.entities, Geom::Transformation.new, [], found)
        found
      end

      def collect_edges(entities, transform, path, found)
        entities.to_a.each do |entity|
          if entity.is_a?(Sketchup::Edge)
            found << EdgeAt.new(:key => path + [entity.persistent_id], :edge => entity, :transform => transform)
          elsif (contents = contents(entity))
            collect_edges(contents, transform * entity.transformation, path + [entity.persistent_id], found)
          end
        end
      end

      # The two ends of every Edge in the drawing, at any depth, once per occurrence: native points in the
      # drawing's own coordinates, yielded as they are read.
      def each_edge(group, &block)
        walk_edges(group.entities, nil, &block)
      end

      # Every Edge in the drawing, at any depth, once per occurrence, as `edge_m` gives it, yielded as it is read:
      # nothing is collected, keyed or ordered, so the grid check reads a large drawing in one pass. Without a
      # block, an Enumerator that walks the drawing when it is run.
      def each_edge_m(group)
        return enum_for(:each_edge_m, group) unless block_given?

        each_edge(group) { |start, finish| yield [metres(start), metres(finish)] }
        nil
      end

      # Yields the two ends of every Edge under `entities`, native points in the coordinates `transform` leads to.
      def walk_edges(entities, transform, &block)
        entities.each do |entity|
          if entity.is_a?(Sketchup::Edge)
            start = entity.start.position
            finish = entity.end.position
            start, finish = start.transform(transform), finish.transform(transform) if transform
            yield start, finish
          elsif (contents = contents(entity))
            walk_edges(contents, transform ? transform * entity.transformation : entity.transformation, &block)
          end
        end
      end

      # The Edge in the drawing's own coordinates, metres, as [[x1, y1], [x2, y2]].
      def edge_m(occurrence)
        edge = occurrence.edge
        [edge.start.position, edge.end.position].map { |point| metres(point.transform(occurrence.transform)) }
      end

      def metres(point)
        [point.x.to_f / INCHES_PER_M, point.y.to_f / INCHES_PER_M]
      end

      def contents(entity)
        if entity.is_a?(Sketchup::Group)
          entity.entities
        elsif entity.is_a?(Sketchup::ComponentInstance)
          entity.definition.entities
        end
      end

      # SketchUp 26.1 on Mac can hand Ruby an object of the wrong class for a new Edge
      # (context/SKETCHUP_HOST_BEHAVIOR.md, "CAD import"), so what was drawn cannot be read back or tagged.
      def inconsistent!
        raise CodedError.new("underlay.import_failed", "SketchUp reported inconsistent drawing geometry. " \
                                                       "Reopen the Model and try again.")
      end

      # A fit's matrix, translation in metres, as the Group's transformation in inches.
      def transformation(matrix)
        values = matrix.map(&:to_f)
        (12..14).each { |index| values[index] *= INCHES_PER_M }
        Geom::Transformation.new(values)
      end
    end
  end
end
