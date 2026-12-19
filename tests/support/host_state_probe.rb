# frozen_string_literal: true

require_relative "framing_camera"

# Watch the offline host methods directly. A write followed by an undo, a second write of the
# same value or a dialog that closed before the read returned is still an effect. Session caches
# and diagnostics can change freely.
module HostStateProbe
  WRITERS = {
    Sketchup::Model => %i[set_attribute delete_attribute start_operation commit_operation abort_operation
                          undo redo active_path=],
    Sketchup::AttributeDictionary => %i[[]= delete_key],
    Sketchup::Entity => %i[set_attribute delete_attribute],
    Sketchup::Group => %i[name= locked=],
    Sketchup::ComponentInstance => %i[locked=],
    Sketchup::Material => %i[set_attribute],
    Sketchup::ComponentDefinition => %i[set_attribute],
    Sketchup::Entities => %i[add_group add_face add_line add_instance erase_entities],
    Sketchup::Selection => %i[add remove clear],
    Sketchup::View => %i[camera=],
    FramingCamera => %i[set],
    UI.singleton_class => %i[messagebox inputbox openpanel savepanel],
    UI::HtmlDialog => %i[show],
    UI::Notification => %i[show]
  }.freeze

  def self.observe
    probes = []
    calls = []
    WRITERS.each do |owner, methods|
      methods.each do |name|
        probe = TracePoint.new(:call) { calls << "#{owner}##{name}" if calls.size < 20 }
        probes << probe
        probe.enable(:target => owner.instance_method(name))
      end
    end
    [Sketchup::Model, Sketchup::Entity, Sketchup::ComponentDefinition].each do |owner|
      probe = TracePoint.new(:call) do |event|
        if event.binding.local_variable_get(:create) && calls.size < 20
          calls << "#{owner}#attribute_dictionary"
        end
      end
      probes << probe
      probe.enable(:target => owner.instance_method(:attribute_dictionary))
    end
    yield calls
    calls
  ensure
    probes.each(&:disable)
  end
end
