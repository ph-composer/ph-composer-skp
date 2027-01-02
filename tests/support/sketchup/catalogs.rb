# frozen_string_literal: true

# Named native collections. Captured in the same Marshal graph as instances so transaction
# restore preserves shared definitions and materials, rather than restoring independent copies.
module Sketchup
  class DefinitionList
    include Enumerable

    attr_accessor :group_definitions

    def initialize
      @values = []
      @group_definitions = nil
    end

    def stub_omits_groups?
      @group_definitions.nil?
    end

    def each(&block)
      return to_enum(:each) unless block

      @values.each(&block)
      @group_definitions&.each(&block)
    end

    def [](name)
      name.is_a?(Integer) ? @values[name] : @values.find { |definition| definition.name == name }
    end

    def add(name)
      candidate = name
      suffix = 0
      while self[candidate]
        suffix += 1
        candidate = "#{name}##{suffix}"
      end
      definition = ComponentDefinition.new(:name => candidate)
      @values << definition
      definition
    end

    def length
      @values.length
    end

    # A model of the measured CAD import (context/SKETCHUP_HOST_BEHAVIOR.md, "CAD import"), not evidence about
    # it: an unplaced definition whose read-only `path` is the file read, no dialog, an IOError for a file it
    # cannot read, a side file written beside the input, and the file's layers added as tags. A block arrives as
    # an instance of a definition of its own, a solid hatch as an instance holding a Face.
    #
    # The file is a synthetic drawing, one entity per line after the header `PHC-SYNTHETIC-CAD`, in inches:
    # `EDGE tag x1 y1 x2 y2`, `BLOCK tag x1 y1 x2 y2` (an instance of a new definition holding that Edge),
    # `HATCH tag x1 y1 x2 y2` (an instance holding a Face over that box), `TEXT tag` and `USE tag name` (an instance
    # of the definition already named `name`, to stand for an importer that reuses one).
    #
    # `MISWRAPPED tag x1 y1 x2 y2` stands for the import on SketchUp 26.1 Mac that hands Ruby a non-geometry object
    # reporting typename Edge (context/SKETCHUP_HOST_BEHAVIOR.md, "CAD import"); a copy of its definition reads it as
    # that Edge. `STUCK` is one a copy reads wrong too. `MISBLOCK tag x1 y1 x2 y2` is an instance of a new
    # definition named MisBlock holding an Edge, a text label and a MISWRAPPED one; `USE tag MisBlock` shares it.
    def import(path, options = {})
      self.class.imports << { "path" => path, "options" => options.dup }
      lines = File.read(path).lines.map(&:split)
      raise IOError, "Unable to import the file." unless lines.shift == ["PHC-SYNTHETIC-CAD"]

      File.write("#{path}.log", "imported\n")
      definition = add_imported(File.basename(path, ".*"), path)
      lines.each { |line| import_line(definition, line) }
      definition
    end

    class << self
      def imports
        @imports ||= []
      end

      def reset_imports
        @imports = []
      end
    end

    def import_line(definition, line)
      kind, tag_name, *numbers = line
      tag = Sketchup.active_model.layers.add(tag_name) if tag_name
      x1, y1, x2, y2 = numbers.map { |value| Float(value, :exception => false) }
      entity = case kind
               when "EDGE" then Edge.new(Entities.allocate_persistent_id, point(x1, y1), point(x2, y2))
               when "BLOCK"
                 block = add_imported("Block", nil)
                 block.entities << Edge.new(Entities.allocate_persistent_id, point(x1, y1), point(x2, y2))
                 ComponentInstance.new(Entities.allocate_persistent_id, block)
               when "HATCH"
                 hatch = add_imported("Hatch", nil)
                 corners = [point(x1, y1), point(x2, y1), point(x2, y2), point(x1, y2)]
                 hatch.entities << Face.new(Entities.allocate_persistent_id, {}, :points => corners)
                 ComponentInstance.new(Entities.allocate_persistent_id, hatch)
               when "TEXT" then Text.new(Entities.allocate_persistent_id)
               when "MISWRAPPED", "STUCK"
                 miswrapped(definition, point(x1, y1), point(x2, y2), :recovers => kind == "MISWRAPPED")
               when "MISBLOCK"
                 block = add_imported("MisBlock", nil)
                 block.entities << Edge.new(Entities.allocate_persistent_id, point(x1, y1), point(x2, y2))
                 block.entities << Text.new(Entities.allocate_persistent_id)
                 block.entities << miswrapped(block, point(x2, y2), point(x1, y1), :recovers => true)
                 ComponentInstance.new(Entities.allocate_persistent_id, block)
               when "USE" then ComponentInstance.new(Entities.allocate_persistent_id, self[numbers.first.to_s])
               else raise IOError, "Unable to import the file."
               end
      entity.layer = tag if tag
      definition.entities << entity
    end
    private :import_line

    def add_imported(name, path)
      add(name).tap { |definition| definition.instance_variable_set(:@path, path) }
    end
    private :add_imported

    def point(x, y)
      Geom::Point3d.new(x, y, 0.0)
    end
    private :point

    # The definition holding one is copied as the host copies it on Make Unique (MiswrappedCopy).
    def miswrapped(holder, start, finish, recovers:)
      holder.instance_variable_set(:@host_copy, true)
      Miswrapped.new(Entities.allocate_persistent_id, start, finish, :recovers => recovers)
    end
    private :miswrapped

    # Unused-definition removal; owning test fixtures remove instances separately. This does
    # not simulate SketchUp's destructive removal of a definition's remaining live instances.
    def remove(definition)
      !@values.delete(definition).nil?
    end
  end

  # Not a Drawingelement, as the host's wrong wrapper is a Layer, but reporting typename Edge.
  class Miswrapped < Entity
    attr_reader :start, :end

    def initialize(persistent_id, start, finish, recovers:)
      super(persistent_id)
      @start = start
      @end = finish
      @recovers = recovers
    end

    def typename
      "Edge"
    end

    def copy
      id = Entities.allocate_persistent_id
      @recovers ? Edge.new(id, @start, @end) : Miswrapped.new(id, @start, @end, :recovers => false)
    end
  end

  # Make Unique as the import-recovery case measured it on 26.1.188: nothing for a definition's only instance;
  # otherwise a new definition in the Model's list, with its own persistent id, holding a copy of each entity,
  # whose instances keep their definitions. Only for a definition the stub importer gave a Miswrapped entity, so
  # the stub's other Make Unique callers are unchanged.
  module MiswrappedCopy
    def make_unique
      original = definition
      return super unless original.instance_variable_get(:@host_copy)
      return self if original.instances.length < 2

      self.definition = Sketchup.active_model.definitions.add(original.name)
      original.entities.to_a.each { |entity| definition.entities << MiswrappedCopy.copy(entity) }
      self
    end

    def self.copy(entity)
      id = Entities.allocate_persistent_id
      copied = case entity
               when Miswrapped then entity.copy
               when Edge then Edge.new(id, entity.start.position, entity.end.position)
               when ComponentInstance
                 ComponentInstance.new(id, entity.definition, {}, :transformation => entity.transformation)
               when Text then Text.new(id)
               else raise NotImplementedError, "The stub copies no #{entity.typename}."
               end
      copied.layer = entity.layer
      copied
    end
  end
  ComponentInstance.prepend(MiswrappedCopy)

  class Material
    attr_reader :name
    attr_accessor :color, :alpha

    def initialize(name)
      @name = name
      @color = Color.new(255, 255, 255)
      @alpha = 1.0
      @dictionaries = {}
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

  class Materials
    include Enumerable

    def initialize
      @values = []
    end

    def each(&block)
      @values.each(&block)
    end

    def [](name)
      name.is_a?(Integer) ? @values[name] : @values.find { |material| material.name == name }
    end

    def add(name)
      self[name] || Material.new(name).tap { |material| @values << material }
    end

    def length
      @values.length
    end
  end
end
