# frozen_string_literal: true

# Takes a Building Segment out of certification the way the settings dialog does: Zones' settings Save, with the
# certification feature's extension payload. For a test that has `query` and `invoke`.
module SegmentCertificationSupport
  SEGMENT = PhComposer::Certification::Segment

  def uncertify(name)
    all = query("#{PhComposer::Zones::Options::PREFIX}.all")
    row = all.fetch("building_segments").find { |segment| segment.dig("values", "name") == name }
    values = row.fetch("values").slice("name", "colour")
    default = all.fetch("default_segment_id")
    saved = invoke(PhComposer::Zones::Options::SegmentSettings::SAVE,
                   "id" => row.fetch("id"), "values" => values, "expected_values" => values,
                   "default" => default == row.fetch("id"), "expected_default_segment_id" => default,
                   "extension_payloads" => { SEGMENT::NAMESPACE => SEGMENT::DEFAULTS.merge("certified" => false) },
                   "expected_extension_data" => row.fetch("extension_data", {}))
    assert_equal "completed", saved["status"], saved.inspect[0, 400]
  end
end
