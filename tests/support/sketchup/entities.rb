# frozen_string_literal: true

# Sketchup entity classes: observers, attribute dictionaries, faces, edges, entities
# collections, component definitions and instances, groups and the selection.

module Sketchup
  module RegionalSettings
    class << self
      attr_writer :decimal_separator

      def decimal_separator
        @decimal_separator || "."
      end

      def reset
        @decimal_separator = nil
      end
    end
  end

  class AppObserver; end
  class ModelObserver; end
  class EntityObserver; end
  class EntitiesObserver; end
  class RenderingOptionsObserver; end

  # A section plane: `get_plane` answers [a, b, c, d]; SketchUp keeps the side where the sum is positive.
  class SectionPlane
    attr_reader :plane

    def initialize(plane)
      @plane = plane
    end

    def get_plane
      @plane
    end
  end

  class SelectionObserver; end
  class ViewObserver; end
  class PagesObserver; end
  class LayersObserver; end
  class ToolsObserver; end

  class Color
    attr_reader :red, :green, :blue, :alpha

    def initialize(red, green, blue, alpha = 255)
      @red, @green, @blue, @alpha = red, green, blue, alpha
    end

    def to_a
      [@red, @green, @blue, @alpha]
    end
  end

  class Overlay
    attr_reader :overlay_id, :name, :description

    def initialize(id, name, description: "")
      @overlay_id, @name, @description = id, name, description
      @valid = true
      # A new overlay is disabled, as the host's is: `OverlaysManager#add` accepts it, shows it
      # unticked in the Overlays panel and never calls `draw` until something enables it. Measured
      # on 26.1.188, 2026-09-20, when a Colour-by mode turned on drew nothing at all.
      @enabled = false
    end

    def valid?
      @valid
    end

    def invalidate
      @valid = false
    end

    def enabled?
      @enabled
    end

    attr_writer :enabled
  end

  class ObservableCollection
    attr_reader :observers

    def initialize
      @observers = []
    end

    def add_observer(observer)
      @observers << observer
      true
    end

    def remove_observer(observer)
      @observers.delete(observer)
      true
    end
  end

  class Page
    attr_accessor :name, :use_hidden_objects, :use_hidden_geometry
    attr_reader :model

    def initialize(name, model = nil)
      @name = name
      @model = model
      @use_hidden_objects = true
      @use_hidden_geometry = false
    end
  end

  class Pages < ObservableCollection
    attr_reader :model, :selected_page

    class << self
      def add_frame_change_observer(observer)
        @next_frame_observer_id = (@next_frame_observer_id || 0) + 1
        (@frame_change_observers ||= {})[@next_frame_observer_id] = observer
        @next_frame_observer_id
      end

      def remove_frame_change_observer(observer_id)
        (@frame_change_observers ||= {}).delete(observer_id)
      end

      def fire_frame_change(from_page, to_page, percent_done)
        (@frame_change_observers || {}).values.dup.each do |observer|
          observer.frameChange(from_page, to_page, percent_done) if observer.respond_to?(:frameChange)
        end
      end

      def reset_frame_change_observers
        @frame_change_observers = {}
      end
    end

    def initialize(model = nil)
      super()
      @model = model
      @values = []
      @selected_page = nil
    end

    def add(name = "Scene #{@values.length + 1}")
      Page.new(name, @model).tap { |page| @values << page }
    end

    def each(&block)
      @values.each(&block)
    end

    def selected_page=(page)
      previous = @selected_page
      @selected_page = page
      self.class.fire_frame_change(previous, page, 1.0)
      page
    end
  end

  # SketchUp's tag collection. It knows its Model, so an observer can reach the session.
  class Layers < ObservableCollection
    include Enumerable

    attr_reader :model

    # A Model always holds Untagged first; the host calls it Layer0 here.
    def initialize(model)
      super()
      @model = model
      @values = [Tag.new("Layer0", true)]
      @folders = []
    end

    # By index, or by name as the host also answers.
    def [](index)
      index.is_a?(String) ? @values.find { |tag| tag.name == index } : @values[index]
    end

    def each(&block)
      @values.each(&block)
    end

    def to_a
      @values.dup
    end

    def length
      @values.length
    end

    # Top-level tags (not inside any folder), matching SketchUp 2021+ `Layers#layers`.
    def layers
      @values.select { |tag| tag.folder.nil? }
    end

    # The host returns the tag already holding that name rather than adding a second one.
    def add(name)
      existing = self[name]
      return existing if existing

      Tag.new(name, true).tap do |tag|
        @values << tag
        notify_observers(:onLayerAdded, tag)
      end
    end

    # Untagged cannot be removed. The host moves what used the tag to Untagged.
    def remove(tag, _remove_geometry = false)
      return false if tag.equal?(@values.first)
      return false unless @values.delete(tag)

      tag.folder&.detach_layer(tag)
      tag.folder = nil
      tag.invalidate!
      notify_observers(:onLayerRemoved, tag)
      true
    end

    def folders
      @folders.dup
    end

    def add_folder(name)
      LayerFolder.new(name, true).tap do |folder|
        @folders << folder
        notify_observers(:onLayerFolderAdded, folder)
      end
    end

    # Removes a direct top-level folder, moving its child tags and subfolders to the top level.
    def remove_folder(folder)
      raise ArgumentError, "folder is not a child" unless @folders.delete(folder)

      folder.layers.each do |tag|
        tag.folder = nil
      end
      folder.folders.each do |sub|
        sub.folder = nil
        @folders << sub
      end
      folder.invalidate!
      notify_observers(:onLayerFolderRemoved, folder)
      true
    end

    def notify_observers(event, *args)
      (@observers || []).dup.each do |observer|
        observer.public_send(event, self, *args) if observer.respond_to?(event)
      end
    end

    # The tags and folders as one value, so a transaction snapshot keeps them in the same graph as the
    # entities using them.
    def state
      [@values, @folders]
    end

    def restore(state)
      @values, @folders = state
    end
  end

  class OverlaysManager
    include Enumerable

    def initialize
      @values = []
    end

    # Overlays do not persist in the SKP, so a saved and reopened Model has none.
    def marshal_dump
      []
    end

    def marshal_load(_values)
      @values = []
    end

    def add(overlay)
      return false if @values.any? { |value| value.overlay_id == overlay.overlay_id }

      @values << overlay
      overlay.start if overlay.respond_to?(:start)
      true
    end

    def remove(overlay)
      return false unless @values.delete(overlay)

      overlay.invalidate
      true
    end

    def each(&block)
      @values.each(&block)
    end

    def include?(overlay)
      @values.include?(overlay)
    end

    def empty?
      @values.empty?
    end
  end

  # The host picks whatever is under the pointer; the stub picks whatever a fixture put at those
  # coordinates. `picks` maps [x, y] to one root-to-leaf entity path, or to several when a test
  # means to check that the best Face wins over a nearer Edge.
  class PickHelper
    def initialize(view)
      @view = view
      @paths = []
    end

    # The stub reaches no further for a wider aperture; it records the one each pick asked for.
    def do_pick(x_value, y_value, aperture = 0)
      (@view.apertures ||= []) << aperture
      found = @view.picks[[x_value, y_value]]
      @paths = found.nil? ? [] : (found.first.is_a?(Array) ? found : [found])
      @paths.length
    end

    def count
      @paths.length
    end

    def path_at(index)
      @paths[index]
    end

    def leaf_at(index)
      @paths[index]&.last
    end
  end

  # The host's inference engine: `view.inferences[[x, y]]` is what it finds at that pixel, as
  # `{ :position => Point3d, :tooltip => "Endpoint" }`. Unset, the host found nothing to infer from.
  class InputPoint
    attr_reader :position, :tooltip

    def initialize
      clear
    end

    def pick(view, x_value, y_value)
      found = view.inferences[[x_value, y_value]]
      @position = found && found.fetch(:position)
      @tooltip = found ? found.fetch(:tooltip) : ""
      valid?
    end

    def valid?
      !position.nil?
    end

    def display?
      valid?
    end

    def draw(view)
      view.note_input_draw
    end

    def clear
      @position = nil
      @tooltip = ""
    end
  end

  # The host's Camera, with the stub's defaults: looking down from the eye, perspective, 35 degrees.
  Camera = Struct.new(:eye, :target, :up, :perspective, :fov, :height) do
    def initialize(eye, target = nil, up = nil, perspective = true, fov = 35.0, height = 0.0)
      super(eye, target || Geom::Point3d.new(eye.x, eye.y, 0), up || Geom::Vector3d.new(0, 1, 0), perspective, fov,
            height)
    end

    def perspective?
      perspective
    end

    def fov_is_height?
      !@fov_is_width
    end

    attr_writer :fov_is_width
    attr_accessor :two_point_center, :two_point_scale

    def is_2d?
      !two_point_center.nil?
    end

    def center_2d
      Geom::Point3d.new(*two_point_center, 0)
    end

    def scale_2d
      two_point_scale
    end
  end

  class View
    attr_accessor :line_width, :drawing_color, :pick_result, :line_stipple, :tooltip
    attr_accessor :model_units_per_pixel, :apertures
    attr_reader :camera
    attr_reader :model, :draws, :screen_draws, :texts, :invalidations, :refreshes, :zoomed, :picks, :inferences,
                :input_draws

    def initialize(model)
      @model = model
      @draws = []
      @screen_draws = []
      @texts = []
      @invalidations = 0
      @refreshes = 0
      @zoomed = []
      @picks = {}
      @inferences = {}
      @input_draws = 0
      # Far enough above the fixtures that a lift toward it is a clean +z, and one model unit a
      # pixel, so a test can state the lift it expects.
      @camera = Camera.new(Geom::Point3d.new(0, 0, 1_000_000))
      @model_units_per_pixel = 1.0
    end

    def note_input_draw
      @input_draws += 1
    end

    # The viewport's size in pixels, and the images write_image wrote: a small placeholder file whose bytes
    # name the size asked for. The host renders the Model's geometry; nothing here draws.
    def vpwidth
      1600
    end

    def vpheight
      1000
    end

    # A test sets `write_image_hook` to stand in for what the host does while writing: answer false, write
    # other bytes, or move the view.
    attr_accessor :write_image_hook

    def write_image(options)
      (@images ||= []) << options
      return write_image_hook.call(options) if write_image_hook

      File.binwrite(options.fetch(:filename), "\x89PNG\r\n\x1A\n#{options[:width]}x#{options[:height]}".b)
      true
    end

    def images
      @images || []
    end

    # A camera change notifies the view's observers, as the host's onViewChanged does.
    def camera=(camera)
      @camera = camera
      (@observers || []).each { |observer| observer.onViewChanged(self) if observer.respond_to?(:onViewChanged) }
    end

    def add_observer(observer)
      (@observers ||= []) << observer
      true
    end

    def remove_observer(observer)
      (@observers || []).delete(observer)
      true
    end

    def pixels_to_model(pixels, _point)
      pixels * @model_units_per_pixel
    end

    # Looking straight down at one model unit a pixel: a point's pixel is its own x and y, so a test puts the
    # pointer where a point stands.
    def screen_coords(point)
      Geom::Point3d.new(point.x, point.y, 0)
    end

    def pick_helper
      @pick_helper ||= PickHelper.new(self)
    end

    def draw(mode, points)
      @draws << [mode, points.dup, @drawing_color, @line_width]
    end

    def draw2d(mode, points)
      @screen_draws << [mode, points.dup, @drawing_color]
    end

    def draw_text(point, text, options = {})
      @texts << [point, text, options]
    end

    def invalidate
      @invalidations += 1
      self
    end

    def refresh
      @refreshes += 1
      self
    end

    def zoom(entity)
      @zoomed << entity
    end
  end

  # `folder` is the LayerFolder holding the tag, nil at the top level, as on the host since SketchUp 2021.
  # A tag's persistent id is allocated on first read from its own sequence, as a Vertex's is.
  Tag = Struct.new(:name, :visible, :folder) do
    def visible?
      visible != false
    end

    def valid?
      @invalid != true
    end

    def invalidate!
      @invalid = true
    end

    def name=(value)
      self[:name] = value
      Sketchup.active_model&.layers&.notify_observers(:onLayerChanged, self)
      value
    end

    def persistent_id
      @persistent_id ||= (Tag.next_persistent_id += 1)
    end
  end
  class << Tag
    attr_writer :next_persistent_id

    def next_persistent_id
      @next_persistent_id ||= 700_000_000
    end
  end

  # A tag folder: hidden, it hides every tag inside it and inside the folders it holds.
  # Inherits from Entity on SketchUp 2021+ with a durable persistent_id (measured on 27.0.300).
  LayerFolder = Struct.new(:name, :visible, :folder) do
    def visible?
      visible != false
    end

    def valid?
      @invalid != true
    end

    def invalidate!
      @invalid = true
    end

    def persistent_id
      @persistent_id ||= (LayerFolder.next_persistent_id += 1)
    end

    def name=(value)
      self[:name] = value
      Sketchup.active_model&.layers&.notify_observers(:onLayerFolderChanged, self)
      value
    end

    def folders
      @subfolders ||= []
      @subfolders.dup
    end

    def layers
      @child_layers ||= []
      @child_layers.select { |tag| tag.folder.equal?(self) && tag.valid? }
    end

    def add_folder(child_name)
      @subfolders ||= []
      LayerFolder.new(child_name, true, self).tap do |sub|
        @subfolders << sub
        Sketchup.active_model&.layers&.notify_observers(:onLayerFolderAdded, sub)
      end
    end

    def add_layer(tag)
      tag.folder&.detach_layer(tag)
      tag.folder = self
      @child_layers ||= []
      @child_layers << tag unless @child_layers.include?(tag)
      Sketchup.active_model&.layers&.notify_observers(:onParentFolderChanged, tag)
      tag
    end

    def detach_layer(tag)
      @child_layers&.delete(tag)
    end

    def remove_layer(tag)
      return false unless detach_layer(tag)

      tag.folder = nil
      Sketchup.active_model&.layers&.notify_observers(:onParentFolderChanged, tag)
      true
    end

    def remove_folder(sub)
      @subfolders ||= []
      raise ArgumentError, "folder is not a child" unless @subfolders.delete(sub)

      sub.layers.each do |tag|
        tag.folder = self
        @child_layers ||= []
        @child_layers << tag unless @child_layers.include?(tag)
      end
      sub.folders.each do |grandchild|
        grandchild.folder = self
        @subfolders << grandchild
      end
      sub.invalidate!
      true
    end
  end
  class << LayerFolder
    attr_writer :next_persistent_id

    def next_persistent_id
      @next_persistent_id ||= 800_000_000
    end
  end

  # A host Vertex has a persistent id. Here it is allocated on first read from its own sequence, so
  # vertices never shift the ids tests expect other entities to receive.
  class Vertex
    attr_reader :position

    class << self
      def allocate_persistent_id
        @next_persistent_id = (@next_persistent_id || 500_000_000) + 1
      end
    end

    def initialize(position)
      @position = position
    end

    def persistent_id
      @persistent_id ||= self.class.allocate_persistent_id
    end

    def transform!(transformation)
      @position = @position.transform(transformation)
    end
  end

  class Loop
    attr_reader :vertices, :edges

    def initialize(points, edges: [], outer: false)
      @vertices = points.map { |point| Vertex.new(point) }
      @edges = edges
      @outer = outer
    end

    def outer?
      @outer
    end

    def transform!(transformation)
      @vertices.each { |vertex| vertex.transform!(transformation) }
    end

    def reverse!
      @vertices.reverse!
    end

    def insert_corner!(index, point)
      @vertices.insert(index, Vertex.new(point))
    end
  end

  class AttributeDictionary
    include Enumerable

    attr_reader :name

    def initialize(name, values = {})
      @name = name
      @values = values.dup
    end

    def [](key)
      @values[key]
    end

    def []=(key, value)
      @values[key] = value
    end

    def delete_key(key)
      @values.delete(key)
    end

    def empty?
      @values.empty?
    end

    def each(&block)
      @values.each(&block)
    end
  end

  class Entity
    attr_reader :persistent_id
    attr_accessor :layer, :parent_entities
    attr_writer :hidden

    def model
      Sketchup.active_model
    end

    # The host answers the Model or ComponentDefinition; what a caller reads from either is `entities`, and from a
    # definition its `persistent_id`. Only the active Model is known here as a parent.
    def parent
      model = Sketchup.active_model
      return model if model && !parent_entities.nil? && model.entities.equal?(parent_entities)

      if model && !parent_entities.nil?
        defn = model.definitions.find { |candidate| candidate.entities.equal?(parent_entities) }
        return defn if defn
      end

      Parent.new(parent_entities)
    end
    Parent = Struct.new(:entities) do
      def persistent_id
        entities&.definition_id
      end

      # A Group's definition answers the Groups drawn from it, as the host's definition does.
      def instances
        entities ? entities.group_instances.dup : []
      end
    end

    # The host's type name: "Group", "Face", "ComponentInstance".
    def typename
      self.class.name.split("::").last
    end

    def initialize(persistent_id, dictionaries = {})
      @persistent_id = persistent_id
      @hidden = false
      @dictionaries = dictionaries.each_with_object({}) do |(name, values), result|
        result[name] = AttributeDictionary.new(name, values)
      end
      @layer = Tag.new("Untagged", true)
    end

    def hidden?
      @hidden
    end

    def add_observer(observer)
      (@observers ||= []) << observer
      true
    end

    def remove_observer(observer)
      (@observers ||= []).delete(observer)
      true
    end

    # Native observers do not persist in SKP/Undo state. Marshal models those boundaries here.
    def marshal_dump
      instance_variables.reject { |key| key == :@observers }.to_h { |key| [key, instance_variable_get(key)] }
    end

    def marshal_load(values)
      values.each { |key, value| instance_variable_set(key, value) }
      @observers = []
    end

    def attribute_dictionaries
      @dictionaries.values unless @dictionaries.empty?
    end

    def attribute_dictionary(name, create = false)
      return @dictionaries[name] unless create

      @dictionaries[name] ||= AttributeDictionary.new(name)
    end

    def get_attribute(dictionary_name, key, default = nil)
      dictionary = @dictionaries[dictionary_name]
      dictionary ? (dictionary[key].nil? ? default : dictionary[key]) : default
    end

    def set_attribute(dictionary_name, key, value)
      dictionary = (@dictionaries[dictionary_name] ||= AttributeDictionary.new(dictionary_name))
      dictionary[key] = value
      value
    end

    def delete_attribute(dictionary_name, key = nil)
      if key
        dictionary = @dictionaries[dictionary_name]
        return nil unless dictionary

        value = dictionary.delete_key(key)
        @dictionaries.delete(dictionary_name) if dictionary.empty?
        value
      else
        @dictionaries.delete(dictionary_name)
      end
    end

    def entityID
      @persistent_id
    end
  end

  # The host's base for everything an entities collection holds: Faces, Edges, Groups, instances. An
  # Entity that is not one, as a test plants to stand for a non-geometric child, is not.
  class Drawingelement < Entity; end

  # A text label. The measured CAD import brought none (context/SKETCHUP_HOST_BEHAVIOR.md, "CAD import"); a
  # fixture plants one to stand for text another importer or a script leaves.
  class Text < Drawingelement; end

  class Face < Drawingelement
    attr_reader :loops, :outer_loop, :normal, :edges
    attr_accessor :material, :back_material

    # `edges` is opt-in. The host always gives a Face its bounding Edges, but most fixtures here do
    # not care about topology, so a Face built without them simply reports none and any rule that
    # reads topology is vacuously satisfied. A fixture that means to test edge sharing passes them.
    # `hole_edges` names which of them each hole's loop holds, in `holes` order.
    def initialize(persistent_id, dictionaries = {}, points: nil, holes: [], normal: nil, edges: [], hole_edges: [])
      super(persistent_id, dictionaries)
      points ||= [Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(1, 0, 0), Geom::Point3d.new(1, 1, 0)]
      @outer_loop = Loop.new(points, :edges => Array(edges) - hole_edges.flatten, :outer => true)
      @loops = [@outer_loop] + holes.each_with_index.map do |loop, index|
        Loop.new(loop, :edges => hole_edges[index] || [])
      end
      @normal = normal || Face.newell_normal(@outer_loop.vertices.map(&:position))
      @edges = Array(edges)
      @edges.each { |edge| edge.attach_face(self) }
    end

    # Every vertex of every loop, as the host's `Face#vertices` lists them.
    def vertices
      @loops.flat_map(&:vertices).uniq
    end

    # Membership and glue only: the stub does not simulate native opening-cut geometry.
    def get_glued_instances
      return [] unless parent_entities

      parent_entities.to_a.grep(ComponentInstance).select { |instance| instance.glued_to.equal?(self) }
    end

    # The host derives a Face's normal from its winding. A fixture that says nothing about the
    # normal gets the one its own points imply, so a Face built by add_face faces the right way.
    def self.newell_normal(points)
      vector = points.each_with_index.reduce([0.0, 0.0, 0.0]) do |sum, (point, index)|
        following = points[(index + 1) % points.length]
        [sum[0] + ((point.y - following.y) * (point.z + following.z)),
         sum[1] + ((point.z - following.z) * (point.x + following.x)),
         sum[2] + ((point.x - following.x) * (point.y + following.y))]
      end
      length = Math.sqrt(vector.sum { |value| value**2 })
      return Geom::Vector3d.new(0, 0, 1) if length < 1.0e-12

      Geom::Vector3d.new(*vector.map { |value| value / length })
    end

    # As the host does, a Face's area is its outline less its holes.
    def area(transformation = Geom::Transformation.new)
      @loops.each_with_index.sum do |loop, index|
        value = loop_area(loop, transformation)
        index.zero? ? value : -value
      end
    end

    def loop_area(loop, transformation)
      points = loop.vertices.map { |vertex| vertex.position.transform(transformation) }
      vector = points.each_with_index.reduce([0.0, 0.0, 0.0]) do |sum, (point, index)|
        following = points[(index + 1) % points.length]
        [
          sum[0] + (point.y - following.y) * (point.z + following.z),
          sum[1] + (point.z - following.z) * (point.x + following.x),
          sum[2] + (point.x - following.x) * (point.y + following.y)
        ]
      end
      Math.sqrt(vector.sum { |value| value**2 }) / 2.0
    end
    private :loop_area

    def transform!(transformation)
      @loops.each { |loop| loop.transform!(transformation) }
    end

    # The host reverses the loop winding and the normal together and keeps every attribute
    # dictionary on the Face. Nothing else about the Face changes.
    def reverse!
      @loops.each(&:reverse!)
      @normal = Geom::Vector3d.new(-@normal.x, -@normal.y, -@normal.z)
      true
    end

    # Used by the split model: the host reshapes a Face in place, keeping its identity and every
    # attribute dictionary on it.
    def replace_outline!(points)
      @outer_loop = Loop.new(points)
      @loops[0] = @outer_loop
      self
    end

    def add_hole!(points)
      @loops << Loop.new(points)
      self
    end

    # Used by `Entities#erase_entities` when it merges Faces: the survivor takes the joined outline and holes.
    def replace_loops!(outer, holes)
      @outer_loop = Loop.new(outer, :outer => true)
      @loops = [@outer_loop] + holes.map { |hole| Loop.new(hole) }
      self
    end

    # Used by `Entities#erase_entities`: the Edges of a hole are gone, so the hole is.
    def remove_hole!(loop)
      @loops.delete(loop)
      self
    end

    # The host triangulates a Face, holes and concavity included, and hands back a PolygonMesh. This
    # stub fans the outer loop instead, which is only right for a convex outline: it exists so the
    # Colour-by cache can be tested for what it batches and counts, never as evidence about how
    # SketchUp tessellates. See tests/ruby/sketchup_stub_deviations_test.rb.
    def mesh(_flags = 0)
      PolygonMesh.new(@outer_loop.vertices.map(&:position))
    end
  end

  # A fan over the points it was given: 1-based indices, as the host's PolygonMesh uses.
  class PolygonMesh
    attr_reader :points

    def initialize(points)
      @points = points
    end

    def polygons
      (1..(@points.length - 2)).map { |index| [1, index + 1, index + 2] }
    end

    def count_polygons
      polygons.length
    end

    def point_at(index)
      @points[index - 1]
    end
  end

  class Edge < Drawingelement
    attr_reader :start, :end, :faces

    def initialize(persistent_id, start_point, end_point, dictionaries = {})
      super(persistent_id, dictionaries)
      # A Vertex passed in is shared, as two host Edges meeting at a point share one.
      @start = start_point.is_a?(Vertex) ? start_point : Vertex.new(start_point)
      @end = end_point.is_a?(Vertex) ? end_point : Vertex.new(end_point)
      @faces = []
    end

    def attach_face(face)
      @faces << face unless @faces.include?(face)
    end

    # The stub's Edge#split: the Edge now ends at `point`.
    def end_at!(point)
      @end = Vertex.new(point)
    end

    # Used by `Entities#erase_entities` when it heals two collinear halves: the Edge now runs `from` to `to`.
    def span!(from, to)
      @start = Vertex.new(from)
      @end = Vertex.new(to)
    end

    # Erasing a Face keeps its Edges, which then bound it no longer.
    def detach_face(face)
      @faces.delete(face)
    end

    def valid?
      !parent_entities.nil?
    end

    # Makes the Faces the Edge could bound and answers how many.
    def find_faces
      parent_entities.find_faces_along_lines
    end

    def transform!(transformation)
      @start.transform!(transformation)
      @end.transform!(transformation)
    end
  end

  class Entities
    attr_reader :active_section_plane

    def active_section_plane=(plane)
      @active_section_plane = plane
      Array(@observers).each do |observer|
        observer.onActiveSectionPlaneChanged(self) if observer.respond_to?(:onActiveSectionPlaneChanged)
      end
    end

    include Enumerable

    @next_persistent_id = 100_000

    class << self
      attr_accessor :next_persistent_id
      attr_writer :merge_survivor

      # Which Face survives when erasing the Edges between Faces in one plane merges them: :first (the default)
      # or :last of them in collection order, or :new, a Face none of them was. The host's choice is not measured.
      def merge_survivor
        @merge_survivor || :first
      end

      def allocate_persistent_id
        self.next_persistent_id ||= 100_000
        self.next_persistent_id += 1
      end
    end

    attr_accessor :root
    attr_reader :each_count, :scan_count

    # The Groups drawn from this collection. A Group registers itself when it is built on one.
    def group_instances
      @group_instances ||= []
    end

    def register_group(group)
      @group_definition_id ||= self.class.allocate_persistent_id
      group_instances << group unless group_instances.include?(group)
    end

    def group_definition_id
      @group_definition_id
    end

    # Set by the ComponentDefinition built on this collection.
    attr_writer :component_definition_id

    def definition_id
      @component_definition_id || @group_definition_id
    end

    def initialize(values = [])
      @values = []
      @observers = []
      @root = false
      @each_count = 0
      @scan_count = 0
      values.each { |entity| self << entity }
    end

    # Collection observers, like entity observers, are live attachments rather than saved data.
    def marshal_dump
      instance_variables.reject { |key| key == :@observers }.to_h { |key| [key, instance_variable_get(key)] }
    end

    def marshal_load(values)
      values.each { |key, value| instance_variable_set(key, value) }
      @observers = []
    end

    def each(&block)
      @each_count += 1 if @root
      @values.each(&block)
    end

    def to_a
      @values.dup
    end

    def length
      @values.length
    end

    def [](index)
      # ModelWalker begins each root traversal at index zero instead of Enumerable#each.
      @scan_count += 1 if @root && index.zero?
      @values[index]
    end

    # An erased Group is no longer an instance of its definition (measured on 26.1.188, 2026-10-15:
    # context/SKETCHUP_HOST_BEHAVIOR.md, "Re-placing a Group's definition").
    def delete(entity)
      deleted = @values.delete(entity)
      entity.parent_entities = nil if deleted && entity.respond_to?(:parent_entities=)
      entity.entities.group_instances.delete(entity) if deleted && entity.is_a?(Group)
      deleted
    end

    def <<(entity)
      entity.parent_entities.delete(entity) if entity.respond_to?(:parent_entities) && entity.parent_entities &&
                                               !entity.parent_entities.equal?(self)
      entity.parent_entities = self if entity.respond_to?(:parent_entities=)
      entity.entities.register_group(entity) if entity.is_a?(Group)
      @values << entity
      @observers.each { |observer| observer.onElementAdded(self, entity) if observer.respond_to?(:onElementAdded) }
      self
    end

    def include?(entity)
      @values.include?(entity)
    end

    def add_group(entities = [])
      members = Array(entities)
      unless members.all? { |entity| include?(entity) }
        raise ArgumentError, "all grouped entities must belong to this collection"
      end

      members.each { |entity| delete(entity) }
      group = Group.new(self.class.allocate_persistent_id, Entities.new(members))
      self << group
      group.reads_world_while_open = true
      group.layer = Sketchup.active_model.active_layer if Sketchup.active_model&.active_layer
      Sketchup.active_model&.note_empty_group(group) if members.empty?
      group
    end

    # A model of how the host splits a Face, not evidence about it. Drawing an outline onto a
    # coplanar Face that contains it leaves the shared region as a new Face and the original Face
    # holding what is left: its outline shrinks when the region touches its boundary, and it gains
    # a hole when the region sits wholly inside it, which is what SketchUp does. The original keeps
    # its persistent id here; on the host that is measured, not assumed, which is why the caller
    # looks the survivor up rather than relying on it.
    #
    # An outline that shares an edge with an earlier cut leaves a second Face on top of the drawn one
    # (measured on 26.1.188, 2026-12-16: context/SKETCHUP_HOST_BEHAVIOR.md, "Cutting one Face into
    # regions that touch").
    def add_face(points)
      face = Face.new(self.class.allocate_persistent_id, {}, :points => Array(points))
      host = to_a.grep(Face).find { |candidate| PhComposerStub.splittable?(candidate, face) }
      self << face
      cut_face(host, face) if host
      face
    end

    def cut_face(host, face)
      corners = face.outer_loop.vertices.map(&:position)
      boundary = host.loops.flat_map { |loop| sides_of(loop) }
      PhComposerStub.split!(host, face).each { |piece| self << piece }
      sides = corners.zip(corners.rotate)
      if sides.any? { |side| cut_sides.any? { |earlier| PhComposerStub.overlap?(side, earlier) } }
        self << Face.new(self.class.allocate_persistent_id, {}, :points => corners, :normal => face.normal)
      end
      cut_sides.concat(sides.reject { |side| boundary.any? { |other| PhComposerStub.overlap?(side, other) } })
      (corners + host.vertices.map(&:position)).each { |point| PhComposerStub.divide_sides!(grep(Face), point) }
    end
    private :cut_face

    # The sides earlier cuts drew across a Face, as [from, to] points.
    def cut_sides
      @cut_sides ||= []
    end
    private :cut_sides

    def sides_of(loop)
      corners = loop.vertices.map(&:position)
      corners.zip(corners.rotate)
    end
    private :sides_of

    # A model of drawing a line, from the same measurement: both its ends become corners of every Face
    # side they lie on, a Face it closes a part of splits, and a line over part of a side leaves a spike.
    def add_line(from, to)
      from, to = [from, to].map { |point| point.is_a?(Array) ? Geom::Point3d.new(*point) : point }
      return nil if same_point?(from, to)

      PhComposerStub.spike_sides!(grep(Face), from, to)
      [from, to].each { |point| PhComposerStub.divide_sides!(grep(Face), point) }
      split_edges_at([from, to])
      drawn = lines.find { |edge| PhComposerStub.same_segment?([edge.start.position, edge.end.position], [from, to]) }
      unless drawn
        drawn = Edge.new(self.class.allocate_persistent_id, from, to)
        self << drawn
        lines << drawn
      end
      split_faces_along_lines
      drawn
    end

    # A line that ends part way along an Edge splits it: the Edge keeps its persistent id on one half, the other
    # half is a new Edge, and both carry the whole dictionary (measured on 26.1.188, 2026-10-21:
    # context/SKETCHUP_HOST_BEHAVIOR.md, "Components, glue and edge attributes"). Only the Edges a fixture plants
    # are split; the lines `add_line` drew are cuts.
    def split_edges_at(points)
      (grep(Edge) - lines).each do |edge|
        points.each do |point|
          next unless PhComposerStub.between?(point, edge.start.position, edge.end.position)

          dictionaries = (edge.attribute_dictionaries || []).to_h { |dictionary| [dictionary.name, dictionary.to_h] }
          self << Edge.new(self.class.allocate_persistent_id, point, edge.end.position, dictionaries)
          edge.end_at!(point)
        end
      end
    end
    private :split_edges_at

    def find_faces_along_lines
      split_faces_along_lines(:islands => true)
    end

    # The Edges `add_line` drew; the Edges a fixture plants are not cuts.
    def lines
      @lines ||= []
    end
    private :lines

    def split_faces_along_lines(islands: false)
      segments = lines.map { |edge| [edge.start.position, edge.end.position] }
      made = grep(Face).flat_map { |face| PhComposerStub.split_along_lines!(face, segments, :islands => islands) }
      made.each { |piece| self << piece }
      unless made.empty?
        corners = grep(Face).flat_map { |face| face.vertices.map(&:position) } + segments.flatten(1)
        corners.each { |point| PhComposerStub.divide_sides!(grep(Face), point) }
      end
      attach_lines
      made.length
    end
    private :split_faces_along_lines

    def attach_lines
      lines.each do |edge|
        edge.faces.clear
        segment = [edge.start.position, edge.end.position]
        grep(Face).each do |face|
          bounds = face.loops.flat_map { |loop| sides_of(loop) }
          edge.attach_face(face) if bounds.any? { |side| PhComposerStub.overlap?(segment, side) }
        end
      end
    end
    private :attach_lines

    # A Group's definition places a new Group over the same entities, carrying none of the original's
    # instance dictionaries or name (measured on 26.1.188, 2026-10-15: context/SKETCHUP_HOST_BEHAVIOR.md,
    # "Re-placing a Group's definition").
    def add_instance(definition, transformation)
      transformation = relative_to_outer_open_owner(transformation)
      persistent_id = self.class.allocate_persistent_id
      if definition.is_a?(GroupDefinition)
        group = Group.new(persistent_id, definition.entities, {}, :transformation => transformation)
        self << group
        return group
      end

      instance = ComponentInstance.new(persistent_id, definition, {}, :transformation => transformation)
      self << instance
      instance
    end

    # `add_instance` into a collection on the open edit path above the innermost open Group takes world
    # coordinates (measured on 26.1.188, 2026-11-09: context/SKETCHUP_HOST_BEHAVIOR.md, "Re-placing a Group's
    # definition"), so the stub stores what that transform is relative to its owner.
    def relative_to_outer_open_owner(transformation)
      open = Array(Sketchup.active_model&.active_path)
      index = open.index { |entity| entity.respond_to?(:entities) && entity.entities.equal?(self) }
      return transformation unless index && index < open.length - 1

      owner = open[0..index].reduce(Geom::Transformation.new) { |carried, entity| carried * entity.transformation }
      owner.inverse * transformation
    end

    # The host refuses to erase a Group or instance on the open edit path (context/SKETCHUP_HOST_BEHAVIOR.md).
    def erase_entities(*entities)
      open = Array(Sketchup.active_model&.active_path)
      if entities.flatten.any? { |entity| open.include?(entity) }
        raise ArgumentError, "cannot remove an instance in the active editing path"
      end

      erased = entities.flatten
      merging = faces_to_merge(erased.grep(Edge))
      erased.each { |entity| delete(entity) }
      erased.grep(Face).each { |face| face.edges.each { |edge| edge.detach_face(face) } }
      heal_holes(erased.grep(Edge))
      lines.reject! { |edge| erased.include?(edge) }
      merging.each { |faces| merge_faces(faces) }
      heal_split_edges(erased.grep(Edge))
      true
    end

    # A model of erasing the line between Faces in one plane: SketchUp merges them into one Face
    # (context/SKETCHUP_HOST_BEHAVIOR.md, "Cutting one Face into regions that touch"). Each group is the Faces
    # the erased Edges joined, each Edge bounding exactly two of this collection's Faces facing one way.
    def faces_to_merge(erased_edges)
      groups = []
      erased_edges.each do |edge|
        pair = edge.faces.select { |face| include?(face) }
        next unless pair.length == 2 && edge.faces.length == 2 &&
                    (pair[0].normal.x * pair[1].normal.x) + (pair[0].normal.y * pair[1].normal.y) +
                    (pair[0].normal.z * pair[1].normal.z) > 1.0 - 1.0e-9

        touching = groups.select { |group| group.intersect?(pair) }
        groups -= touching
        groups << (touching.flatten + pair).uniq
      end
      groups
    end
    private :faces_to_merge

    # The joined outline is worked out with the production join (Zones::Grade::Rejoin), as the split model leans
    # on the production overlay: this models the host's answer so the records can be tested, and is not evidence
    # about the geometry. A component glued to a Face that goes loses its glue.
    def merge_faces(faces)
      snapshots = faces.map { |face| PhComposer::FaceCapture.call(face, Geom::Transformation.new) }
      loops_m = PhComposer::Zones::Grade::Rejoin.outline(snapshots, PhComposer::Zones::Adjacency::POINT_TOLERANCE_M)
      return unless loops_m

      outer, *holes = loops_m.map { |loop| loop.map { |point| Geom::Point3d.new(*point.map { |m| m / 0.0254 }) } }
      survivor = case self.class.merge_survivor
                 when :last then faces.last
                 when :new
                   Face.new(self.class.allocate_persistent_id, {}, :points => outer, :normal => faces.first.normal)
                       .tap { |face| self << face }
                 else faces.first
                 end
      survivor.replace_loops!(outer, holes)
      gone = faces - [survivor]
      gone.each { |face| delete(face) }
      to_a.grep(ComponentInstance).each { |instance| instance.glued_to = nil if gone.include?(instance.glued_to) }
    end
    private :merge_faces

    # Erasing a line that split an Edge heals the two collinear halves into one: the half that kept the original
    # persistent id stays, with its own dictionary (context/SKETCHUP_HOST_BEHAVIOR.md, "Components, glue and edge
    # attributes"). Only the Edges a fixture plants are split, so only they heal.
    def heal_split_edges(erased_edges)
      erased_edges.flat_map { |edge| [edge.start.position, edge.end.position] }.each do |point|
        meeting = grep(Edge).select do |edge|
          same_point?(edge.start.position, point) || same_point?(edge.end.position, point)
        end
        halves = meeting - lines
        next unless halves.length == 2 && meeting.length == 2

        keeper, other = halves.sort_by(&:persistent_id)
        ends = [keeper, other].map do |edge|
          same_point?(edge.start.position, point) ? edge.end.position : edge.start.position
        end
        next unless PhComposerStub.between?(point, *ends)

        keeper.span!(*ends)
        delete(other)
      end
    end
    private :heal_split_edges

    # Erasing the Edges of a rectangle drawn inside a Face leaves that Face whole: a hole goes once as
    # many of its Edges as it has sides are erased and every corner is on one, the Face keeping its
    # persistent id and dictionaries (context/SKETCHUP_HOST_BEHAVIOR.md, Convert to Window Type's H1).
    def heal_holes(erased_edges)
      corners = erased_edges.flat_map { |edge| [edge.start.position, edge.end.position] }
      to_a.grep(Face).each do |face|
        face.loops.drop(1).each do |loop|
          ends = loop.vertices.map(&:position)
          next unless erased_edges.length >= ends.length &&
                      ends.all? { |point| corners.any? { |corner| same_point?(point, corner) } }

          face.remove_hole!(loop)
        end
      end
    end
    private :heal_holes

    def same_point?(left, right)
      (left - right).length < 0.001
    end
    private :same_point?

    def clear!
      erase_entities(to_a)
    end

    def transform_entities(transformation, entities)
      Array(entities).each { |entity| entity.transform!(transformation) if entity.respond_to?(:transform!) }
      true
    end

    def contains_entities_collection?(target)
      return true if equal?(target)

      @values.grep(Group).any? { |group| group.entities.contains_entities_collection?(target) }
    end

    def add_observer(observer)
      @observers << observer
      true
    end

    def remove_observer(observer)
      @observers.delete(observer)
      true
    end
  end

  class Behavior
    attr_writer :cuts_opening, :is2d, :no_scale_mask
    attr_accessor :snapto

    def cuts_opening?
      @cuts_opening == true
    end

    def is2d?
      @is2d == true
    end

    def no_scale_mask?
      @no_scale_mask || 0
    end
  end

  class ComponentDefinition
    # `path` is the file an import read, with no writer, as on the host (context/SKETCHUP_HOST_BEHAVIOR.md,
    # "CAD import"); DefinitionList#import sets it.
    attr_reader :entities, :guid, :persistent_id, :behavior, :path
    attr_accessor :name

    def initialize(entities = Entities.new, guid: nil, name: "Definition", dictionaries: {})
      @entities = entities
      @guid = guid || "definition-#{object_id}"
      @behavior = Behavior.new
      @persistent_id = Entities.allocate_persistent_id
      entities.component_definition_id = @persistent_id if entities.respond_to?(:component_definition_id=)
      @name = name
      @dictionaries = dictionaries.each_with_object({}) do |(dictionary_name, values), result|
        result[dictionary_name] = AttributeDictionary.new(dictionary_name, values)
      end
    end

    def group?
      false
    end

    def image?
      false
    end

    def attribute_dictionary(name, create = false)
      return @dictionaries[name] unless create

      @dictionaries[name] ||= AttributeDictionary.new(name)
    end

    # Fixtures select their owning Model as active. Enumerate storage, including unused
    # definitions, once so copied parent occurrences do not duplicate native instances.
    def instances
      model = Sketchup.active_model
      return [] unless model

      pending = [model.entities] + model.definitions.map(&:entities)
      visited = {}
      result = []
      until pending.empty?
        entities = pending.shift
        next if visited[entities.object_id]

        visited[entities.object_id] = true
        items = entities.instance_variable_get(:@values) || []
        items.each do |entity|
          if entity.is_a?(ComponentInstance)
            result << entity if entity.definition.equal?(self)
            pending << entity.definition.entities
          elsif entity.is_a?(Group)
            pending << entity.entities
          end
        end
      end
      result
    end

    # The box round every vertex the definition draws, nested Groups and instances at their transforms.
    def bounds
      box = Geom::BoundingBox.new
      ComponentDefinition.add_vertices(box, @entities, Geom::Transformation.new)
      box
    end

    def self.add_vertices(box, entities, transform)
      entities.to_a.each do |entity|
        if entity.is_a?(Face)
          box.add(entity.vertices.map { |vertex| vertex.position.transform(transform) })
        elsif entity.is_a?(Edge)
          box.add([entity.start.position, entity.end.position].map { |point| point.transform(transform) })
        elsif entity.is_a?(Group) || entity.is_a?(ComponentInstance)
          contents = entity.is_a?(Group) ? entity.entities : entity.definition.entities
          add_vertices(box, contents, transform * entity.transformation)
        end
      end
    end

    def attribute_dictionaries
      @dictionaries.values unless @dictionaries.empty?
    end

    def get_attribute(dictionary_name, key, default = nil)
      dictionary = @dictionaries[dictionary_name]
      dictionary ? (dictionary[key].nil? ? default : dictionary[key]) : default
    end

    def set_attribute(dictionary_name, key, value)
      dictionary = (@dictionaries[dictionary_name] ||= AttributeDictionary.new(dictionary_name))
      dictionary[key] = value
      value
    end
  end

  # The host's `volume` (cubic inches), as measured (context/SKETCHUP_HOST_BEHAVIOR.md, "Solid volume"): a
  # solid's volume scaled by the placement's own transform and no parent's, and negative when the container is
  # not a solid. A fixture states the unscaled solid volume with `solid_volume=`.
  module SolidVolume
    attr_writer :solid_volume

    def volume
      return -1.0 unless @solid_volume

      m = transformation.to_a
      determinant = (m[0] * ((m[5] * m[10]) - (m[9] * m[6]))) - (m[4] * ((m[1] * m[10]) - (m[9] * m[2]))) +
                    (m[8] * ((m[1] * m[6]) - (m[5] * m[2])))
      @solid_volume * determinant.abs
    end
  end

  class ComponentInstance < Drawingelement
    include SolidVolume

    attr_accessor :definition
    attr_accessor :transformation, :name, :glued_to

    def locked?
      !!@locked
    end

    def locked=(value)
      @locked = !!value
    end

    def initialize(persistent_id, definition, dictionaries = {}, transformation: nil, name: "", glued_to: nil)
      super(persistent_id, dictionaries)
      @definition = definition
      @transformation = transformation || Geom::Transformation.new
      @name = name
      @glued_to = glued_to
    end

    def make_unique
      @definition = Marshal.load(Marshal.dump(@definition))
      self
    end
  end

  # What a Group's contents are, and which Groups are drawn from them. The host models this as a
  # ComponentDefinition with instances; here it is derived from the Entities collection, so two
  # Groups built on one collection report each other exactly as two copies do on the host.
  class GroupDefinition
    attr_reader :entities, :behavior

    def initialize(entities)
      @entities = entities
      @behavior = Behavior.new
    end

    def instances
      @entities.group_instances
    end

    def group?
      true
    end

    def image?
      false
    end

    def name
      ""
    end

    def attribute_dictionaries
      nil
    end

    def persistent_id
      @entities.group_definition_id
    end

    def guid
      "group-#{persistent_id}"
    end
  end

  class Group < Drawingelement
    include SolidVolume

    attr_reader :entities
    attr_writer :transformation, :reads_world_while_open
    attr_reader :name

    def initialize(persistent_id, entities = Entities.new, dictionaries = {},
                   transformation: nil, name: "", locked: false)
      super(persistent_id, dictionaries)
      @entities = entities
      @transformation = transformation || Geom::Transformation.new
      @name = name
      @locked = locked
      @entities.register_group(self) if @entities.respond_to?(:register_group)
    end

    # The host reports a child of the innermost open Group in world coordinates. The stub models that for a Group
    # `Entities#add_group` makes there, and every other Group reads relative to its parent, as closed Groups do.
    def transformation
      return @transformation unless @reads_world_while_open

      open = Array(Sketchup.active_model&.active_path)
      return @transformation unless !open.empty? && open.last.respond_to?(:entities) &&
                                    open.last.entities.equal?(parent_entities)

      Sketchup.active_model.edit_transform * @transformation
    end

    def locked?
      @locked
    end

    # This delivers a property notification only; native transaction timing and Undo callbacks
    # must be measured on the host, not inferred from the setter used by offline tests. Naming a Group whose
    # definition has more than one instance makes it unique first, as the host does (measured on 26.1.188,
    # 2026-12-11: context/SKETCHUP_HOST_BEHAVIOR.md, "Re-placing a Group's definition").
    def name=(value)
      make_unique
      @name = value
      (@observers ||= []).each do |observer|
        observer.onChangeEntity(self) if observer.respond_to?(:onChangeEntity)
      end
      value
    end

    def locked=(value)
      @locked = !!value
    end

    # Copying a Group natively on the host makes both Groups instances of one definition, sharing every
    # entity in it (Ruby `copy` does not; see below). A fixture models that by giving two Groups the same
    # Entities collection; the definition each reports then knows both of them.
    def definition
      GroupDefinition.new(@entities)
    end

    # Measured on 26.1.188, 2026-10-12, on copied Zones: Make Unique gives this placement a
    # new definition whose Faces are new entities carrying copies of the shared Faces' dictionaries.
    # The other placement keeps its definition and entities. A nested Group becomes a new placement
    # of its own definition, so it stays shared until it is made unique in turn.
    # Every member becomes a new entity with a new persistent id and copied dictionaries. A Component
    # Instance keeps its definition and transform and is glued to the new copy of its glued Face
    # (measured, context/SKETCHUP_HOST_BEHAVIOR.md, "Window Units inside a copied Zone").
    def make_unique
      return self unless definition.instances.length > 1

      copies = {}.compare_by_identity
      vertices = {}.compare_by_identity
      @entities.to_a.each { |entity| copies[entity] = unique_member(entity, vertices) }
      copies.each_value do |copy|
        copy.glued_to = copies.fetch(copy.glued_to, copy.glued_to) if copy.is_a?(ComponentInstance) && copy.glued_to
      end
      members = copies.values
      @entities.group_instances.delete(self)
      @entities = Entities.new(members)
      @entities.register_group(self)
      self
    end

    # Ruby `Group#copy`, unlike a native copy, gives a Group beside this one with no attribute dictionaries, no
    # name, unlocked, over a definition of its own: its direct members are new entities as Make Unique makes
    # them, and a nested Group is a new placement of the original nested definition, shared until it is made
    # unique in turn (measured on 26.1.188, 2026-12-11: context/SKETCHUP_HOST_BEHAVIOR.md,
    # "Observers and edit contexts").
    def copy
      raise ArgumentError, "group has no parent entities" unless parent_entities

      copy = Group.new(Entities.allocate_persistent_id, @entities, {}, :transformation => @transformation)
      copy.make_unique
      parent_entities << copy
      copy
    end

    def explode
      raise ArgumentError, "group has no parent entities" unless parent_entities

      destination = parent_entities
      members = @entities.to_a
      destination.delete(self)
      members.each do |entity|
        if entity.respond_to?(:transformation) && entity.respond_to?(:transformation=)
          entity.transformation = @transformation * entity.transformation
        elsif entity.respond_to?(:transform!)
          entity.transform!(@transformation)
        end
        destination << entity
      end
      model = Sketchup.active_model
      if model && model.entities.contains_entities_collection?(destination)
        model.observers.dup.each { |observer| observer.onExplode(model) if observer.respond_to?(:onExplode) }
      end
      members
    end

    private

    # `vertices` maps each original Vertex to its copy, so copied Edges that met still share one.
    def unique_member(entity, vertices)
      dictionaries = Marshal.load(Marshal.dump(
        (entity.attribute_dictionaries || []).to_h { |dictionary| [dictionary.name, dictionary.to_h] }
      ))
      id = Entities.allocate_persistent_id
      copy = case entity
             when Face
               Face.new(id, dictionaries, :points => entity.outer_loop.vertices.map(&:position),
                                          :normal => entity.normal)
             when Edge
               ends = [entity.start, entity.end].map { |vertex| vertices[vertex] ||= Vertex.new(vertex.position) }
               Edge.new(id, *ends, dictionaries)
             when Group
               Group.new(id, entity.entities, dictionaries, :transformation => entity.transformation,
                                                            :name => entity.name, :locked => entity.locked?)
             when ComponentInstance
               ComponentInstance.new(id, entity.definition, dictionaries, :transformation => entity.transformation,
                                                                          :name => entity.name,
                                                                          :glued_to => entity.glued_to)
                                .tap { |instance| instance.locked = entity.locked? }
             else
               return entity
             end
      copy.instance_variable_set(:@hidden, entity.hidden?)
      copy.layer = entity.layer if entity.respond_to?(:layer) && copy.respond_to?(:layer=)
      copy
    end
  end

  class Selection
    include Enumerable

    attr_reader :observers

    def initialize(model = nil)
      @model = model
      @values = []
      @observers = []
    end

    def length
      @values.length
    end

    def each(&block)
      @values.each(&block)
    end

    def to_a
      @values.dup
    end

    def add(values)
      candidates = Array(values)
      changed = false
      candidates.each do |value|
        # SketchUp 26.1.188 adds out-of-context entities passed to Selection#add without highlighting
        # them (context/SKETCHUP_HOST_BEHAVIOR.md), so callers filter against active_entities / active_path.
        next if @values.include?(value)

        @values << value
        changed = true
        @observers.each do |observer|
          observer.onSelectionAdded(self, value) if observer.respond_to?(:onSelectionAdded)
        end
      end
      if changed && candidates.length > 1
        @observers.each do |observer|
          observer.onSelectionBulkChange(self) if observer.respond_to?(:onSelectionBulkChange)
        end
      end
      self
    end

    def clear
      changed = @values.any?
      @values.clear
      if changed
        @observers.each do |observer|
          observer.onSelectionCleared(self) if observer.respond_to?(:onSelectionCleared)
        end
      end
      self
    end

    def remove(value)
      removed = @values.delete(value)
      if removed
        @observers.each do |observer|
          observer.onSelectionRemoved(self, value) if observer.respond_to?(:onSelectionRemoved)
        end
      end
      removed
    end

    def add_observer(observer)
      @observers << observer
      true
    end

    def remove_observer(observer)
      @observers.delete(observer)
      true
    end
  end
end
