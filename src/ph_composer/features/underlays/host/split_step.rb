# frozen_string_literal: true

module PhComposer
  module Underlays
    # Which of a sheet's Edges each view takes: every Edge with an end inside the view's box, whole, at any depth.
    # `edges.list` reads a `box_m` by the same rule, so a caller sees what a view will take.
    module Views
      # `taken`: for each view in order, the two native ends of each Edge it takes, in the sheet's coordinates.
      # `left`: how many of the sheet's Edges no view took.
      Cut = Data.define(:taken, :left)

      module_function

      # `corners`: two opposite corners in metres a view. An Edge too short for SketchUp to draw is left.
      def cut(group, corners)
        boxes = corners.map { |pair| Drawing::Box.between(pair) }
        taken = boxes.map { [] }
        left = 0
        Drawing.each_edge(group) do |start, finish|
          ends = [Drawing.metres(start), Drawing.metres(finish)]
          takers = start == finish ? [] : boxes.each_index.select { |index| boxes[index].takes?(*ends) }
          takers.each { |index| taken[index] << [start, finish] }
          left += 1 if takers.empty?
        end
        Cut.new(:taken => taken, :left => left)
      end

      # Refuses a sheet Split cannot replace: one holding another feature's record, or anything but lines.
      def check_sheet!(found)
        Records::EntityStore.check_subtree_removal!(found.group, found.path, :owned => [Schema::STORE])
        check_contents!(found.group)
      end

      # Anything but Edges, Groups and components would go with the sheet unseen.
      def check_contents!(group)
        return if Markable.count_edges(group.entities, {})

        raise CodedError.new("underlay.holds_other", "The drawing holds more than Edges, Groups and components, " \
                                                     "which a split would lose.")
      end
    end

    # Replaces one underlay, a sheet of several views, with an underlay for each view: a locked Group of its own at
    # the Model root, on a tag of its own, holding copies of the Edges the view takes. The views stand where the
    # sheet stands and keep its coordinates, so a point read on the sheet is the same point on its view. Each
    # carries the sheet's record, the file it came from with it, with an id of its own and no fit.
    #
    # Blocks are drawn as their Edges, so no component is changed or shared (context/SKETCHUP_HOST_BEHAVIOR.md,
    # "Drawing many Edges").
    class SplitStep
      attr_reader :affected

      # `views`: { "id", "name", "box_m" } each, in the order asked for.
      def initialize(id:, before:, views:)
        @id = id
        @before = DeepCopy.frozen(before)
        @views = DeepCopy.frozen(views)
        @affected = [change("removed", id), *views.map { |view| change("created", view.fetch("id")) }].freeze
      end

      def descriptor
        { "name" => "underlay_split", "id" => @id, "views" => @views }
      end

      def apply(model, _slots)
        Drawing.check_closed!(model)
        found = Steps.current!(model, @id, @before)
        # Removal looks for another feature's record before it erases.
        Views.check_contents!(found.group)
        transformation = found.group.transformation
        cut = Views.cut(found.group, @views.map { |view| view.fetch("box_m") })
        # The sheet goes first, so a view can take its name for its own tag.
        Removal.call(model, found)
        @views.zip(cut.taken) { |view, edges| draw(model, view, edges, transformation) }
      end

      private

      def change(kind, id)
        { "kind" => "underlay", "change" => kind, "reference" => { "id" => id } }
      end

      # The mark is written before the Group holds anything, so the container watch passes it by.
      def draw(model, view, edges, transformation)
        tag = Drawing.add_tag(model, view.fetch("name"))
        group = OccurrencePath.root_entities(model).add_group
        group.name = view.fetch("name")
        Schema::STORE.write(group, @before.merge("id" => view.fetch("id"), "fit" => nil,
                                                 "tag_persistent_id" => tag.persistent_id))
        group.transformation = transformation
        group.entities.build { |builder| edges.each { |start, finish| builder.add_edge(start, finish) } }
        Drawing.inconsistent! unless Markable.count_edges(group.entities, {})&.positive?
        untagged = model.layers[0]
        group.entities.to_a.each { |edge| edge.layer = untagged }
        group.layer = tag
        group.locked = true
      end
    end
  end
end
