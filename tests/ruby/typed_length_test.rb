# frozen_string_literal: true

require_relative "../test_helper"

# A typed length is read whole or refused, whatever SketchUp's parser makes of it.
class TypedLengthTest < PhComposerTestCase
  # What `Sketchup.parse_length` answers in a Model set to inches, measured the same in 26.1.188 and 27.0.300
  # (context/SKETCHUP_HOST_BEHAVIOR.md). Each entry reads as a length and is not the one typed.
  MISREAD = {
    ".5m edge" => 0.5, "0.5m edge" => 0.5, "2.5m x" => 2.5, "2.5 edge" => 2.5, "2.5m2" => 2.5, "2.5m 3" => 2.5,
    "2.5m 30cm" => 2.5, "2.5m." => 2.5, "2.5m;3m" => 2.5, "2.5 m m" => 2.5, "5.5.5" => 5.5, "1.000,5" => 1.0,
    "8''" => 96.0, "8'6'" => 168.0, "6\"8'" => 72.0, "3 1/2'" => 36.0, "1/2'" => 12.0,
    "8' 6mm" => 96.24, "8' -6\"" => 90.0, "" => 0.0, "mm" => 0.0, "'" => 0.0, "-2m" => -78.74
  }.freeze
  # Each entry with the text SketchUp is given for it.
  LENGTHS = {
    "2.5m" => "2.5m", "  2.5m  " => "2.5m", ".5 M" => ".5 M", "5.m" => "5.m", "2,5m" => "2,5m", "250 mm" => "250 mm",
    "25cm" => "25cm", "3yd" => "3yd", "12" => "12", "0" => "0", "1/2" => "1/2", "2 1/2m" => "2 1/2m", "8'" => "8'",
    "8.5 '" => "8.5 '", "6 1/2\"" => "6 1/2\"", "~ 98 7/16\"" => "98 7/16\"", "8' 6\"" => "8' 6\"",
    "~ 8' 2 7/16\"" => "8' 2 7/16\"", "8'6" => "8' 6\"", "8'-6\"" => "8' 6\"", "8'-6 1/2" => "8' 6 1/2\""
  }.freeze

  def metres(text, answer)
    asked = []
    Sketchup.define_singleton_method(:parse_length) { |entry| asked << entry && answer }
    [PhComposer::TypedLength.metres(text), asked]
  ensure
    Sketchup.singleton_class.remove_method(:parse_length)
  end

  def test_text_that_is_not_one_length_is_refused_though_sketchup_reads_one
    MISREAD.each { |text, inches| assert_equal [nil, []], metres(text, inches), text.inspect }
  end

  def test_a_length_reaches_sketchup_with_its_units_spelled_out
    LENGTHS.each do |text, given|
      value, asked = metres(text, 10.0)
      assert_equal [given], asked, text.inspect
      assert_in_delta 0.254, value, 1e-12, text.inspect
    end
  end

  def test_a_length_sketchup_refuses_is_refused
    assert_nil metres("2,5m", nil).first
  end
end
