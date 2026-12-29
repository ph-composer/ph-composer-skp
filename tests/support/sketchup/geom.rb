# frozen_string_literal: true

# Geom: transformations, points and bounding boxes. Deviations from the host API are pinned by
# tests/ruby/sketchup_stub_deviations_test.rb.

module Geom
  class BoundingBox
    attr_reader :points

    def initialize
      @points = []
    end

    def add(values)
      @points.concat(Array(values))
      self
    end

    # The host's center and diagonal length, from the extremes of the points added.
    def center
      low, high = extremes
      Point3d.new((low.x + high.x) / 2.0, (low.y + high.y) / 2.0, (low.z + high.z) / 2.0)
    end

    def diagonal
      low, high = extremes
      (high - low).length
    end

    # The host numbers the eight corners with x in bit 0, y in bit 1 and z in bit 2: 0 is the lowest of all.
    def corner(index)
      low, high = extremes
      Point3d.new(index[0].zero? ? low.x : high.x, index[1].zero? ? low.y : high.y, index[2].zero? ? low.z : high.z)
    end

    private

    def extremes
      axes = %i[x y z].map { |axis| @points.map(&axis) }
      [Point3d.new(*axes.map(&:min)), Point3d.new(*axes.map(&:max))]
    end
  end

  class Transformation
    attr_reader :values

    def initialize(values = nil)
      @values = if values.is_a?(Array) && values.length == 16
                  values.map(&:to_f)
                else
                  [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0,
                   0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0]
                end
    end

    def self.translation(vector)
      values = new.to_a
      values[12], values[13], values[14] = vector.map(&:to_f)
      new(values)
    end

    def self.scaling(x, y = x, z = x)
      values = new.to_a
      values[0], values[5], values[10] = x.to_f, y.to_f, z.to_f
      new(values)
    end

    def *(other)
      output = Array.new(16, 0.0)
      4.times do |column|
        4.times do |row|
          output[column * 4 + row] = 4.times.sum do |index|
            @values[index * 4 + row] * other.values[column * 4 + index]
          end
        end
      end
      self.class.new(output)
    end

    def transform(point)
      Point3d.new(
        @values[0] * point.x + @values[4] * point.y + @values[8] * point.z + @values[12],
        @values[1] * point.x + @values[5] * point.y + @values[9] * point.z + @values[13],
        @values[2] * point.x + @values[6] * point.y + @values[10] * point.z + @values[14]
      )
    end

    def to_a
      @values.dup
    end

    def inverse
      self.class.new(Matrix.columns(@values.each_slice(4).to_a).inverse.transpose.to_a.flatten)
    end
  end

  class Point3d
    attr_reader :x, :y, :z

    def initialize(x, y, z)
      @x = x.to_f
      @y = y.to_f
      @z = z.to_f
    end

    def transform(transformation)
      transformation.transform(self)
    end

    # The host's Point3d arithmetic, enough for a drawing offset: point minus point is the vector
    # between them, and `offset` moves a point along a vector by a length.
    def -(other)
      Vector3d.new(@x - other.x, @y - other.y, @z - other.z)
    end

    def offset(vector, length = nil)
      scale = length.nil? ? 1.0 : length.to_f / vector.length
      Point3d.new(@x + (vector.x * scale), @y + (vector.y * scale), @z + (vector.z * scale))
    end

    def length
      Math.sqrt((@x**2) + (@y**2) + (@z**2))
    end

    # Points up to 0.001 in apart are one point to the host (measured on 26.1.188, 2026-12-28:
    # context/SKETCHUP_HOST_BEHAVIOR.md, "Drawing many Edges").
    def ==(other)
      other.instance_of?(self.class) && (self - other).length <= 0.001
    end
  end

  class Vector3d < Point3d
    def reverse
      Vector3d.new(-x, -y, -z)
    end
  end
end
