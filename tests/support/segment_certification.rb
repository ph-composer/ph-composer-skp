# frozen_string_literal: true

# Takes a Building Segment out of certification the way the settings dialog does: Zones' settings Save, with the
# certification feature's extension payload. It connects as its own caller, so it needs only the test's `@session`.
module SegmentCertificationSupport
  SEGMENT = PhComposer::Certification::Segment

  def uncertify(name)
    context = PhComposer::API.connect(:session_id => @session.id)
    all = PhComposer::API.query(:context => context, :name => "#{PhComposer::Zones::Options::PREFIX}.all")
                         .fetch("value")
    row = all.fetch("building_segments").find { |segment| segment.dig("values", "name") == name }
    values = row.fetch("values").slice("name", "colour")
    default = all.fetch("default_segment_id")
    params = { "id" => row.fetch("id"), "values" => values, "expected_values" => values,
               "default" => default == row.fetch("id"), "expected_default_segment_id" => default,
               "extension_payloads" => { SEGMENT::NAMESPACE => SEGMENT::DEFAULTS.merge("certified" => false) },
               "expected_extension_data" => row.fetch("extension_data", {}) }
    saved = PhComposer::API.invoke(:context => context, :name => PhComposer::Zones::Options::SegmentSettings::SAVE,
                                   :params => params,
                                   :request => { "sequence" => 1, "expected_revision" => @session.revision })
    assert_equal "completed", saved["status"], saved.inspect[0, 400]
  end
end
