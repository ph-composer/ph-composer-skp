# frozen_string_literal: true

# Named native collections. Captured in the same Marshal graph as instances so transaction
# restore preserves shared definitions and materials, rather than restoring independent copies.
module Sketchup
  class DefinitionList
    include Enumerable

    def initialize
      @values = []
    end

    def each(&block)
      @values.each(&block)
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

    # Unused-definition removal; owning test fixtures remove instances separately. This does
    # not simulate SketchUp's destructive removal of a definition's remaining live instances.
    def remove(definition)
      !@values.delete(definition).nil?
    end
  end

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
