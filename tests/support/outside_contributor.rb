# frozen_string_literal: true

# An export contributor from outside the shipped features, whose preflight query answers what the test gives it.
module OutsideContributor
  def outside_contributor(refuses: [], result: PhComposer::Export::PREFLIGHT_RESULT, &handler)
    feature = Module.new do
      define_singleton_method(:install) do |registry|
        scope = registry.feature("outside.probe", :contract_version => 1)
        scope.query("outside.probe.preflight", :description => "Probe checks.", :refuses => refuses,
                                               :params => { "type" => "object" }, :result => result,
                                               :examples => [{}]) { |_request| handler.call }
        scope.export_contributor("outside.probe.export", :section_version => 1,
                                                         :preflight => "outside.probe.preflight") { [] }
      end
    end
    PhComposer::Registry.install([feature])
  end
end
