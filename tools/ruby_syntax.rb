# frozen_string_literal: true

# Check Ruby syntax across every path on ARGV in one interpreter process instead of spawning `ruby -c`
# per file. Runs on both Ruby 2.7 (the SketchUp 2023 floor) and Ruby 3.2+.
Encoding.default_external = Encoding::UTF_8

failed = 0
ARGV.each do |path|
  RubyVM::InstructionSequence.compile_file(path)
rescue ScriptError, SystemCallError, ArgumentError => error
  message = error.message.start_with?("#{path}:") ? error.message : "#{path}: #{error.message}"
  warn message
  failed += 1
end

exit 1 if failed.positive?
puts "Ruby syntax: #{ARGV.length} files OK"
