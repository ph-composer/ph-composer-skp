# frozen_string_literal: true

require_relative "face_geometry"

module PhComposer
  # The SketchUp adapter for FaceGeometry: reads one live Face under a world transform into the pure
  # detached value. The only native reads are here.
  module FaceCapture
    INCH_TO_M = FaceGeometry::INCH_TO_M

    Measurements = Struct.new(:area_m2, :normal, :highest_mm, :loops_m, keyword_init: true)

    module_function

    # A SketchUp point (inches) as [x, y, z] metres.
    def point_m(point, z_in = point.z.to_f)
      [point.x.to_f * INCH_TO_M, point.y.to_f * INCH_TO_M, z_in * INCH_TO_M]
    end

    def call(face, transform)
      loops_m = read_world_loops(face, transform) { |point| point_m(point) }
      normal = read_world_normal(face, transform)
      FaceGeometry.build(:loops_m => loops_m, :normal => normal,
                         :has_glued_instances => face.get_glued_instances.any?)
    end

    # Area and classification use the same transformed points, with no geometry stamp or glue read.
    def measure(face, transform)
      highest_in = -Float::INFINITY
      loops_m = read_world_loops(face, transform) do |point|
        z_in = point.z.to_f
        highest_in = z_in if z_in > highest_in
        point_m(point, z_in)
      end
      normal = read_world_normal(face, transform)
      # Convert directly from inches to preserve the exact comparison at ground depth.
      Measurements.new(:area_m2 => FaceGeometry.area_m2(loops_m), :normal => normal,
                       :highest_mm => highest_in * 25.4, :loops_m => loops_m)
    end

    def read_world_loops(face, transform)
      face.loops.map do |loop|
        loop.vertices.map { |vertex| yield vertex.position.transform(transform) }
      end
    end

    def read_world_normal(face, transform)
      normal = face.normal
      FaceGeometry.world_normal([normal.x, normal.y, normal.z], transform.to_a)
    end

    private_class_method :read_world_loops, :read_world_normal
  end
end
