# frozen_string_literal: true

require "ripper"

# Keeps every difference between SketchUp versions in `src/ph_composer/core/host_versions.rb`, and counts them.
# In every other shipped Ruby or panel JavaScript file it refuses:
#   1. A read of the SketchUp or Ruby version, unless it is shown to a person as it is: inside a longer text
#      (`"Ruby #{RUBY_VERSION}"`) or as a value under a name in `SHOWN_KEYS` (`"sketchup" => Sketchup.version.to_s`).
#   2. A test on such a value once it is stored, and the number of a SketchUp build, which only a comparison needs.
#   3. In the panel, the browser's version, and the `sketchup` value Ruby sends unless it is joined to text or listed.
#   4. A call to a method marked `2026 only` on a line without that mark, and a mark that would count too little.
# In the owning file it refuses what the counts would miss. It fails when there are more places, or more lines marked
# `2026 only`, than the limits.
#
# It cannot see a version worked out some other way, such as from a method SketchUp added later.
#
# Usage:
#   ruby tools/lint_sketchup_versions.rb
module SketchupVersionLint
  OWNER = "src/ph_composer/core/host_versions.rb"
  MODULE_NAME = "HostVersions"
  MAX_PLACES = 5
  MAX_LINES = 50
  # The mark is a comment that begins with these words. A comment after code that says it any other way is refused.
  MARK = %r{(?:#|//|/\*)\s*2026 only\b}
  NEAR_MARK = %r{\S.*(?:#|//|/\*).*\b2026.?only\b}i
  # Ruby words and a trailing bracket that open a block: the lines after a marked one would not be counted.
  OPENS_BLOCK = /[{(\[]\s*\z|\bdo\b(?:\s*\|[^|]*\|)?|(?:\A|[=(])\s*(?:if|unless|while|until|case|begin|for)\b/
  QUOTED = /"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/
  # Three parts, as in 26.1.188. Two are an ordinary measurement.
  BUILD = /\A2[6-9]\.\d+\.\d+\z/
  VERSION_METHODS = %w[version version_number].freeze
  SHOWN_KEYS = %w[sketchup sketchup_version ruby].freeze
  STORED_TEST = /[:"'](?:sketchup|sketchup_version)["']?\s*[\])]\s*(?:\.to_s\s*)*(?:\.(?!to_s\b)\w|[=!]=|=~|[<>])/
  IGNORED = %i[on_sp on_nl on_ignored_nl on_comment].freeze
  VALUE_END = [:on_comma, :on_rparen, :on_rbrace, nil].freeze
  STRING_USES = %w[. &. == != =~ < > <= >= <=> ===].freeze

  # The version as Ruby sends it, such as `host.sketchup`. `window.sketchup` is the page's way to Ruby.
  JS_VERSION = /(?<![\w$.\])])(?!(?:window|global|globalThis|self)\??\.sketchup\b)
                [\w$]+(?:\??\.[\w$]+|(?:\?\.)?\[[^\]]*\]|\([^()]*\))*?
                (?:\??\.sketchup\b|(?:\?\.)?\[["']sketchup["']\])/x
  JS_SHOWN_AFTER = /(?:[^\s(,=\[+]\s*\+|[\[:,]|\$\{)\s*\z/
  JS_SHOWN_BEFORE = /\A\s*(?:[+,;})]|\](?!\s*\??\.)|\z)/
  JS_TESTS = {
    /\buserAgent(?:Data)?\b|\bappVersion\b/ => "reads the browser's version",
    /\{[^{}]*\bsketchup\b[^{}]*\}\s*=(?!=)/ => "takes the SketchUp version out for a test",
    /(["'`])2[6-9]\.\d+\.\d+\1/ => "names a SketchUp build"
  }.freeze
  JS_TEXT_OR_COMMENT = %r{("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`)|/\*.*?\*/|//[^\n]*}m

  SECTION = '(context/TECH_STACK.md, "SketchUp versions")'
  MOVE = "Move the test into #{OWNER} as a method named for the behaviour, with the measured build and the reason, " \
         "and call that #{SECTION}. To show the version, put it in text: \"SketchUp \#{Sketchup.version}\".".freeze
  JS_MOVE = "Let the page act on what it observes, or let Ruby send the answer of a method in #{OWNER} #{SECTION}. " \
            "To show the version, join it to text: \"SketchUp \" + host.sketchup.".freeze

  Finding = Struct.new(:file, :line, :message) do
    def format_line
      "#{file}:#{line}: #{message}"
    end
  end
  Report = Struct.new(:findings, :places, :lines)

  module_function

  def scan(root)
    owner = read(root, OWNER)
    methods = owned_methods(owner)
    marked = methods.select { |_name, body| body.first.match?(MARK) }.keys
    findings = owner_findings(owner, methods) + mark_findings(OWNER, owner)
    lines = marked_lines(owner)
    shipped(root).each do |rel|
      text = read(root, rel)
      lines += marked_lines(text)
      findings.concat(rel.end_with?(".rb") ? ruby_findings(rel, text, marked) : js_findings(rel, text))
      findings.concat(mark_findings(rel, text))
    end
    Report.new(findings + over_limit(methods.length, lines), methods.length, lines)
  end

  def read(root, rel)
    File.read(File.join(root, rel), :encoding => "UTF-8")
  end

  def shipped(root)
    ruby = ["src/ph_composer.rb"] + Dir.glob("src/ph_composer/**/*.rb", :base => root)
    panel = Dir.glob("src/ph_composer/html/**/*.js", :base => root)
    (ruby + panel).uniq.sort.select { |rel| File.file?(File.join(root, rel)) }
                  .reject { |rel| rel == OWNER || rel.start_with?("src/ph_composer/vendor/") }
  end

  # ---------------------------------------------------------------------------------------------- marks and counts

  # Each Ruby method with its lines, from its `def` to the `end` at the same indent.
  def owned_methods(text)
    lines = text.lines
    lines.each_with_index.with_object({}) do |(line, index), found|
      match = line.match(/\A(\s*)def (?:self\.)?(\w+[?!]?)/)
      next unless match

      length = lines[index..].index { |later| later.match?(/\A#{match[1]}end\b/) } || 0
      found[match[2]] = lines[index, length + 1]
    end
  end

  # A mark on a Ruby `def` line covers the method; any other mark covers its own line.
  def marked_lines(text)
    methods = owned_methods(text).values.select { |body| body.first.match?(MARK) }
    methods.sum(&:length) + text.lines.count { |line| own_mark?(line) }
  end

  # Whether the line is marked for itself: not a `def`, and not a comment on a line of its own.
  def own_mark?(line)
    line.match?(MARK) && !line.match?(%r{\A\s*(?:def |#|//|/\*)})
  end

  def mark_findings(rel, text)
    text.lines.each_with_index.filter_map do |line, index|
      if own_mark?(line) && opens_block?(line)
        Finding.new(rel, index + 1, "This mark counts one line and the lines after it would be missed. Mark each " \
                                    "line, or move them into a method and mark its `def`.")
      elsif line.match?(NEAR_MARK) && !line.match?(MARK) && !line.match?(%r{\A\s*(?:#|//|/?\*)})
        Finding.new(rel, index + 1, "Begin the comment with `2026 only`, so that the line is counted.")
      end
    end
  end

  def opens_block?(line)
    code = line.partition(MARK).first.gsub(QUOTED, "")
    code.match?(OPENS_BLOCK) || code.count("{([") > code.count("})]")
  end

  # What the counts would miss in the owning file: a method that hands the version on, a version read outside a
  # method, and code for 2026 without the mark.
  def owner_findings(text, methods)
    bodies = methods.values
    counted = bodies.select { |body| body.first.match?(MARK) }.flatten
    text.lines.each_with_index.filter_map do |line, index|
      code = line.sub(/(?:\A|\s)#.*/, "")
      words = if code.match?(/\A\s*def /) && !code.match?(/\?\s*(?:\(|\z)/)
                "Name this method for a behaviour and end it in `?`. A caller given the version could test it."
              elsif code.match?(/\bSketchup\.version|\bRUBY_VERSION\b/) && !bodies.flatten.include?(line)
                "Read the version inside a method here, so that it is counted as a place."
              elsif code.match?(/(?<![\d.])26(?:\.|\b)/) && !line.match?(MARK) && !counted.include?(line)
                "End this line, or its method's `def` line, with `# 2026 only`, so that it is counted."
              end
      Finding.new(OWNER, index + 1, words) if words
    end
  end

  def over_limit(places, lines)
    over = []
    over << "#{places} version-specific places, over the limit of #{MAX_PLACES}" if places > MAX_PLACES
    over << "#{lines} lines marked `2026 only`, over the limit of #{MAX_LINES}" if lines > MAX_LINES
    over.map do |words|
      Finding.new(OWNER, 1, "#{words}. Do not raise the limit: whether PH-Composer keeps SketchUp 2026 is decided " \
                            "again first, by the maintainer.")
    end
  end

  # ---------------------------------------------------------------------------------------------- Ruby

  def ruby_findings(rel, text, marked)
    tokens = Ripper.lex(text).reject { |token| IGNORED.include?(token[1]) }
    lines = text.lines
    found = tokens.each_with_index.filter_map do |token, index|
      line = token[0][0]
      if version_read?(tokens, index)
        next if shown?(tokens, index)

        Finding.new(rel, line, "This tests the SketchUp version, or keeps it for a test. #{MOVE}")
      elsif token[1] == :on_tstring_content && token[2].match?(BUILD)
        Finding.new(rel, line, "This names the SketchUp build #{token[2]}. #{MOVE}")
      elsif marked.include?(token[2]) && tokens[index - 2][2] == MODULE_NAME && !lines[line - 1].match?(MARK)
        Finding.new(rel, line, "End this line with `# 2026 only`: `#{token[2]}` goes when SketchUp 2026 does.")
      end
    end
    found + stored_tests(rel, lines)
  end

  def stored_tests(rel, lines)
    lines.each_with_index.filter_map do |line, index|
      next unless line.sub(/(?:\A|\s)#(?!\{).*/, "").match?(STORED_TEST)

      Finding.new(rel, index + 1, "This tests a stored SketchUp version. #{MOVE}")
    end
  end

  # `Sketchup.version`, the same by name (`Sketchup.public_send(:version)`), and Ruby's own version, which differs
  # between SketchUp versions as well.
  def version_read?(tokens, index)
    kind, text = tokens[index][1, 2]
    return true if kind == :on_const && text == "RUBY_VERSION"
    return false unless %i[on_ident on_tstring_content].include?(kind) && VERSION_METHODS.include?(text)

    before = tokens[[index - 5, 0].max...index]
    host = before.rindex { |token| token[1] == :on_const && token[2] == "Sketchup" }
    !host.nil? && before[host..].none? { |token| %i[on_comma on_semicolon].include?(token[1]) }
  end

  # Whether a version goes straight to a reader, through `to_s` at most.
  def shown?(tokens, index)
    after = index + 1
    after += 2 if tokens[after]&.[](2) == "." && tokens[after + 1]&.[](2) == "to_s"
    before = tokens[index][1] == :on_const ? index - 1 : index - 3
    return false if tokens[index][1] == :on_tstring_content || before.negative?
    return in_text?(tokens, before, after) if tokens[before][1] == :on_embexpr_beg

    VALUE_END.include?(tokens[after]&.[](1)) && shown_key?(tokens, before)
  end

  # `"sketchup" => `, `:sketchup => ` or `sketchup: ` before the version.
  def shown_key?(tokens, before)
    return SHOWN_KEYS.include?(tokens[before][2].delete_suffix(":")) if tokens[before][1] == :on_label

    tokens[before][2] == "=>" && tokens[[before - 2, 0].max...before].any? { |token| SHOWN_KEYS.include?(token[2]) }
  end

  # Whether the version is part of a text with other words in it, which is not used further where it stands.
  def in_text?(tokens, opening, closing)
    return false unless tokens[closing]&.[](1) == :on_embexpr_end
    return false unless [tokens[opening - 1], tokens[closing + 1]].any? { |token| token&.[](1) == :on_tstring_content }

    ending = (closing...tokens.length).find { |place| %i[on_tstring_end on_heredoc_end].include?(tokens[place][1]) }
    ending.nil? || !STRING_USES.include?(tokens[ending + 1]&.[](2))
  end

  # ---------------------------------------------------------------------------------------------- the panel

  def js_findings(rel, text)
    without_comments(text).lines.each_with_index.flat_map do |line, index|
      words = JS_TESTS.select { |pattern, _words| line.match?(pattern) }.values
      words << "tests the SketchUp version, or keeps it for a test" unless js_shown?(line)
      words.map { |what| Finding.new(rel, index + 1, "This #{what}. #{JS_MOVE}") }
    end
  end

  def js_shown?(line)
    line.to_enum(:scan, JS_VERSION).all? do
      found = Regexp.last_match
      found.pre_match.match?(JS_SHOWN_AFTER) && found.post_match.chomp.match?(JS_SHOWN_BEFORE)
    end
  end

  # Comments become spaces; text that only looks like one stays.
  def without_comments(text)
    text.gsub(JS_TEXT_OR_COMMENT) { |found| Regexp.last_match(1) || found.gsub(/[^\n]/, " ") }
  end

  def main
    report = scan(File.expand_path("..", __dir__))
    counts = "#{report.places} of #{MAX_PLACES} version-specific places, " \
             "#{report.lines} of #{MAX_LINES} lines of 2026-only code"
    if report.findings.empty?
      puts "lint-versions: ok (#{counts})"
      return 0
    end
    report.findings.each { |finding| warn finding.format_line }
    warn "lint-versions: #{report.findings.length} violation(s) (#{counts})"
    1
  end
end

exit(SketchupVersionLint.main) if $PROGRAM_NAME == __FILE__
