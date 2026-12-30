# frozen_string_literal: true

require "ripper"
require "set"

# Enforces Ruby architectural boundaries and comment hygiene across `src/ph_composer/`:
#   1. Foundation -> feature isolation (`extension.rb` `FOUNDATION_DIRECTORIES` vs `FEATURES`)
#   2. Feature `:requires` honesty (`features/<name>/install.rb`)
#   3. SketchUp `ModelOperation` transaction wrapper (`core/model_operation.rb`)
#   4. Pure-vs-host path classifiers (`reads.rb`, `eligibility.rb`, `codes.rb`, `thermal.rb`, `schema.rb`,
#      `*_pure.rb`, `pure/`, and `DEFAULT_PURE_FEATURES` vs `host/`, `*_host.rb`, `*_tool.rb`, `*_menu.rb`, `menu.rb`)
#   5. Agent escape-hatch comment guard (`TODO`/`FIXME`/`HACK`/`XXX` and unexplained `rubocop:disable`)
#   6. Host ownership: `active_path=` only in `session/edit_context.rb`; no `active_tool` or `delete_attribute`
#      on an identifiable Model
#   7. Feature shortcuts: no `Panel` or direct `HandlerRequest.for/new` in features, and no literal
#      `set_attribute` on a record dictionary outside `Records::EntityStore`
#   8. Errors: no string, `StandardError` or `RuntimeError` raise, and no bare `Error` outside `library/`, where the
#      name is the coded `Library::Error`
#   9. Ruby syntax newer than 2.7: no endless method, pattern matching or hash shorthand
#  10. Contributed errors: no `rescue StandardError` around a contributed call, since an unimplemented method or a
#      failed `require` is not one
#  11. Windows: `set_on_closed` only in `shell/kept_dialogs.rb`, which keeps the dialog from being freed, and
#      `bring_to_front` only in `shell/window_raise.rb`, which leaves the page the keyboard
#  12. Kept objects: an overlay or observer that refers to its owner defines `release`, since SketchUp keeps it after
#      the Model closes
#
# Usage:
#   ruby tools/lint_architecture.rb [path ...]
module ArchitectureLint
  HOST_CONSTANTS = Set.new(%w[Sketchup UI Geom]).freeze
  ALWAYS_PURE_BASENAMES = Set.new(%w[reads.rb eligibility.rb codes.rb thermal.rb schema.rb]).freeze
  HOST_FILE_PATTERN = /(?:_host|_tool|_menu)\.rb\z|\Amenu\.rb\z/
  DEFAULT_PURE_FEATURES = Set.new(%w[shading underlays window_comfort]).freeze
  TRANSACTION_METHODS = %w[start_operation commit_operation abort_operation].freeze
  TRANSACTION_OWNER = "src/ph_composer/core/model_operation.rb"
  # Observer adapters that open transparent operations themselves. They may start and commit, never abort:
  # aborting transparent work undoes the native step it joined (context/SKETCHUP_HOST_BEHAVIOR.md).
  TRANSPARENT_ADAPTERS = Set.new(%w[
    src/ph_composer/shell/host_follow_up.rb
    src/ph_composer/features/building_versions/copy_watch.rb
    src/ph_composer/features/zones/zone/names.rb
    src/ph_composer/features/spaces/context/protection.rb
  ]).freeze
  TRANSPARENT_START_FLAGS = %w[true false true].freeze
  # Pure core files from the role table in context/EXTENSIBILITY.md ("Pure values and rules").
  PURE_CORE_PATHS = Set.new(%w[
    json_value json_walk json_schema canonical_json deep_copy vector3 face_geometry schema_shapes
    records/record_kind records/fields records/authoring_fields
  ].map { |name| "src/ph_composer/core/#{name}.rb" }).freeze
  # Calls on a dialog that SketchUp 2027 makes unsafe: the file that may use each, and what others call instead.
  WINDOW_CALLS = {
    "set_on_closed" => [
      "src/ph_composer/shell/kept_dialogs.rb",
      "SketchUp 2027 crashes when Ruby frees a dialog that has an `on_closed` callback " \
      "(context/SKETCHUP_HOST_BEHAVIOR.md). Call `KeptDialogs.on_closed(dialog) { ... }`, which keeps it."
    ],
    "bring_to_front" => [
      "src/ph_composer/shell/window_raise.rb",
      "SketchUp 2027 takes the keyboard from the page, and Escape then ends the window " \
      "(context/SKETCHUP_HOST_BEHAVIOR.md). Call `WindowRaise.request(dialog)`, which asks the page first."
    ]
  }.freeze
  # What SketchUp is given for a Model and keeps after it closes.
  KEPT_SUPERCLASS = /<\s*(?:::)?Sketchup::\w*(?:Overlay|Observer)\b/
  EDIT_CONTEXT_PATH = "src/ph_composer/session/edit_context.rb"
  ENTITY_STORE_PATH = "src/ph_composer/core/records/entity_store.rb"
  # The named scope adaptations and nested move in context/EXTENSIBILITY.md. One call per file.
  REQUEST_ADAPTATIONS = {
    "thermal_bridges/assignment/operations.rb" => "scope",
    "thermal_bridges/run_locate.rb" => "params",
    "windows/units/changes.rb" => "scope",
    "windows/units/repairs.rb" => "scope",
    "windows/units/type_retargeter.rb" => "scope",
    "zones/faces/steps.rb" => "scope"
  }.freeze
  MODEL_RECEIVERS = Set.new(%w[model @model active_model]).freeze
  MODEL_ONLY_CALLS = {
    "active_tool" => "`Model#active_tool` exists only in the offline stub; ask the tool whether it is active",
    "delete_attribute" => "`Model#delete_attribute` returns nil without deleting; use " \
                          "`model.attribute_dictionary(name, false)&.delete_key(key)`"
  }.freeze
  # Stores whose constructors take a constant instead of a literal dictionary name.
  STORE_DICTIONARIES = Set.new(%w[
    ph_composer.building_version ph_composer.zone ph_composer.zone_stamp ph_composer.face_assignment
    ph_composer.shading ph_composer.ducting ph_composer.ducting.group ph_composer.piping ph_composer.piping.group
  ]).freeze
  RECORD_STORE_LITERAL = /^[^#\n]*EntityStore\.new\(\s*['"](ph_composer\.[^'"]+)['"]/
  IGNORED_TOKENS = Set.new(%i[on_sp on_nl on_ignored_nl]).freeze
  PLACEHOLDER_MARKER = /\b(?:TODO|FIXME|HACK|XXX)\b/
  RUBOCOP_DISABLE = /\brubocop:disable\b/
  EXPLAINED_DISABLE = /rubocop:disable\b.*--\s*\S/
  MAGIC_COMMENT = /\A#\s*(?:frozen_string_literal|encoding|coding|warn_indent|shareable_constant_value)\s*:/i

  UNTYPED_ERRORS = Set.new(%w[StandardError RuntimeError Exception]).freeze
  # Files whose every rescue guards contributed code, some of it reached through a `yield` or another object, where
  # `check_contributed_rescues` cannot see the call.
  CONTRIBUTED_BOUNDARIES = Set.new(%w[
    core/model_settings.rb core/records/engine.rb core/records/extension.rb
    export/task.rb features/building_versions/copy_watch.rb
    library/callback_invoker.rb library/catalog.rb library/coordinator.rb library/import.rb library/state.rb
    library/connection/load.rb library/connection/manager.rb library/connection/use.rb
    session/container_watch.rb session/outcome_store.rb session/sessions.rb
    shell/commands.rb shell/commit.rb shell/dispatch.rb shell/handler_request.rb shell/host_follow_up.rb
    shell/outcome.rb shell/panel.rb shell/participant_invocation.rb shell/registry.rb
    shell/registry_validation.rb shell/setup_entries.rb
  ].map { |name| "src/ph_composer/#{name}" }).freeze

  Config = Struct.new(
    :root, :foundation_dirs, :feature_modules, :dir_to_module, :module_to_id,
    :core_bv_consts, :core_bv_methods, :feature_requires, :record_dictionaries,
    :keyword_init => true
  )

  Finding = Struct.new(:file, :line, :check, :message, :keyword_init => true) do
    def format_line
      "#{file}:#{line}: [#{check}] #{message}"
    end
  end

  module_function

  def load_config(root)
    ext_path = File.join(root, "src/ph_composer/extension.rb")
    ext_text = File.exist?(ext_path) ? File.read(ext_path, :encoding => "UTF-8") : ""
    foundation_dirs = (ext_text[/FOUNDATION_DIRECTORIES\s*=\s*%w\[(.*?)\]/m, 1] || "").split
    feature_modules = Set.new((ext_text[/FEATURES\s*=\s*\[(.*?)\]/m, 1] || "").scan(/[A-Z][A-Za-z0-9]*/))
    dir_to_module, module_to_id = discover_features(root, feature_modules)
    core_bv_consts, core_bv_methods = parse_core_bv_defs(root)
    feature_requires = parse_all_requires(root, dir_to_module, module_to_id)
    Config.new(
      :root => root, :foundation_dirs => foundation_dirs, :feature_modules => feature_modules,
      :dir_to_module => dir_to_module, :module_to_id => module_to_id,
      :core_bv_consts => core_bv_consts, :core_bv_methods => core_bv_methods,
      :feature_requires => feature_requires, :record_dictionaries => parse_record_dictionaries(root)
    )
  end

  # Dictionary names passed as string literals to `Records::EntityStore.new` anywhere under `src/`.
  def parse_record_dictionaries(root)
    Dir.glob("src/ph_composer/**/*.rb", :base => root).each_with_object(STORE_DICTIONARIES.dup) do |rel, names|
      File.read(File.join(root, rel), :encoding => "UTF-8").scan(RECORD_STORE_LITERAL) { |(name)| names.add(name) }
    end
  end

  def discover_features(root, feature_modules)
    dir_to_module = {}
    module_to_id = {}
    Dir.glob(File.join(root, "src/ph_composer/features/*/install.rb")).sort.each do |path|
      dir = File.basename(File.dirname(path))
      text = File.read(path, :encoding => "UTF-8")
      mod = text[/^\s*module PhComposer\s+module ([A-Z][A-Za-z0-9]*)/m, 1]
      next unless mod

      feature_modules.add(mod)
      dir_to_module[dir] = mod
      module_to_id[mod] = "ph_composer.#{dir}"
    end
    [dir_to_module, module_to_id]
  end

  def parse_core_bv_defs(root)
    bv_path = File.join(root, "src/ph_composer/core/building_versions.rb")
    return [Set.new, Set.new] unless File.exist?(bv_path)

    text = File.read(bv_path, :encoding => "UTF-8")
    consts = Set.new
    text.each_line do |line|
      match = line.match(/^\s*(?:module|class)\s+([A-Z][A-Za-z0-9_]*)/) ||
              line.match(/^\s*([A-Z][A-Z0-9_]*)\s*=/)
      consts.add(match[1]) if match
    end
    methods = parse_bv_module_methods(text)
    [consts - %w[PhComposer BuildingVersions], methods]
  end

  def parse_bv_module_methods(text)
    methods = Set.new
    each_bv_module_body(Ripper.sexp(text)) do |stmts|
      stmts.each do |stmt|
        next unless stmt.is_a?(Array)

        methods.add(stmt[1][1]) if stmt[0] == :def
        methods.add(stmt[3][1]) if stmt[0] == :defs
      end
    end
    methods
  end

  def each_bv_module_body(node, &block)
    return unless node.is_a?(Array)

    if node[0] == :module && node[1]&.last&.dig(1) == "BuildingVersions"
      stmts = node.dig(2, 1)
      return yield(stmts) if stmts.is_a?(Array)
    end

    node.each { |child| each_bv_module_body(child, &block) }
  end

  def parse_all_requires(root, dir_to_module, module_to_id)
    requires = {}
    dir_to_module.each_key do |dir|
      install_path = File.join(root, "src/ph_composer/features/#{dir}/install.rb")
      text = File.read(install_path, :encoding => "UTF-8")
      requires["ph_composer.#{dir}"] = parse_install_requires(text, module_to_id)
    end
    requires
  end

  def parse_install_requires(text, module_to_id)
    tokens = significant_tokens(Ripper.lex(text))
    found = Set.new
    tokens.each_with_index do |tok, index|
      next unless requires_key?(tokens, index, tok)

      collect_requires_array(tokens, index + 1, module_to_id, found)
    end
    found
  end

  def requires_key?(tokens, index, tok)
    return true if tok[1] == :on_label && tok[2] == "requires:"

    tok[1] == :on_symbeg && tokens[index + 1]&.[](1) == :on_ident && tokens[index + 1][2] == "requires"
  end

  def collect_requires_array(tokens, start_index, module_to_id, found)
    cursor = start_index
    cursor += 1 while tokens[cursor] && %i[on_ident on_op].include?(tokens[cursor][1]) &&
                      ["requires", "=>"].include?(tokens[cursor][2])
    opener = tokens[cursor]
    return unless opener

    if opener[1] == :on_qwords_beg || opener[1] == :on_words_beg
      collect_word_array(tokens, cursor + 1, found)
    elsif opener[1] == :on_lbracket
      collect_bracket_array(tokens, cursor + 1, module_to_id, found)
    end
  end

  def collect_word_array(tokens, cursor, found)
    while (tok = tokens[cursor])
      break if tok[1] == :on_tstring_end

      found.add(tok[2]) if tok[1] == :on_tstring_content
      cursor += 1
    end
  end

  def collect_bracket_array(tokens, cursor, module_to_id, found)
    depth = 1
    while (tok = tokens[cursor]) && depth.positive?
      if tok[1] == :on_lbracket
        depth += 1
      elsif tok[1] == :on_rbracket
        depth -= 1
      elsif tok[1] == :on_tstring_content
        found.add(tok[2])
      elsif tok[1] == :on_const && tokens[cursor + 1]&.[](2) == "::" &&
            tokens[cursor + 2]&.[](1) == :on_const && tokens[cursor + 2][2] == "FEATURE_ID"
        id = module_to_id[tok[2]]
        found.add(id) if id
      end
      cursor += 1
    end
  end

  def significant_tokens(tokens)
    tokens.reject { |tok| IGNORED_TOKENS.include?(tok[1]) }
  end

  def scan(root, paths = nil)
    config = load_config(root)
    targets = resolve_targets(root, paths)
    findings = []
    targets.each do |rel_path|
      text = File.read(File.join(root, rel_path), :encoding => "UTF-8")
      tokens = Ripper.lex(text)
      sig = significant_tokens(tokens)
      findings.concat(check_foundation_isolation(config, rel_path, sig))
      findings.concat(check_feature_requires(config, rel_path, sig))
      findings.concat(check_pure_host_boundary(rel_path, sig))
      host = HostSyntax.new(text)
      host.parse if text.include?("active_path") || TRANSPARENT_ADAPTERS.include?(rel_path)
      findings.concat(check_transaction_boundary(rel_path, sig, host))
      findings.concat(check_host_ownership(rel_path, sig, host))
      findings.concat(check_window_calls(rel_path, sig))
      findings.concat(check_feature_shortcuts(config, rel_path, sig))
      findings.concat(check_escape_hatches(rel_path, tokens))
      findings.concat(check_error_taxonomy(rel_path, sig))
      findings.concat(check_contributed_rescues(rel_path, text))
      findings.concat(check_newer_syntax(rel_path, text))
      findings.concat(check_kept_objects(rel_path, text))
    end
    findings
  end

  def resolve_targets(root, paths)
    if paths && !paths.empty?
      return paths.filter_map do |raw|
        abs = File.expand_path(raw, root)
        rel = abs.start_with?("#{root}/") ? abs.delete_prefix("#{root}/") : raw
        next unless shipped_ruby_path?(rel) && File.file?(File.join(root, rel))

        rel
      end.uniq.sort
    end

    (["src/ph_composer.rb"] + Dir.glob("src/ph_composer/**/*.rb", :base => root))
      .select { |rel| shipped_ruby_path?(rel) && File.file?(File.join(root, rel)) }
      .uniq
      .sort
  end

  def shipped_ruby_path?(rel)
    return true if rel == "src/ph_composer.rb"

    rel.start_with?("src/ph_composer/") && rel.end_with?(".rb") && !rel.start_with?("src/ph_composer/vendor/")
  end

  def check_foundation_isolation(config, rel_path, sig)
    dir = rel_path.split("/")[2]
    return [] unless config.foundation_dirs.include?(dir)

    const_refs(sig).filter_map do |line, mod, sub, method|
      next unless config.feature_modules.include?(mod)
      next if mod == "BuildingVersions" && rel_path == "src/ph_composer/core/building_versions.rb"
      next if core_bv_ref?(config, mod, sub, method)

      ref = sub ? "#{mod}::#{sub}" : (method ? "#{mod}.#{method}" : mod)
      Finding.new(
        :file => rel_path, :line => line, :check => "foundation-isolation",
        :message => "Foundation file references feature constant `#{ref}`. " \
                    "Foundation directories must name no feature (context/EXTENSIBILITY.md): " \
                    "move the call behind a foundation contract or contribution hook."
      )
    end
  end

  def check_feature_requires(config, rel_path, sig)
    parts = rel_path.split("/")
    return [] unless parts[2] == "features" && parts[3]

    feature_dir = parts[3]
    own_mod = config.dir_to_module[feature_dir]
    own_id = "ph_composer.#{feature_dir}"
    declared = config.feature_requires.fetch(own_id, Set.new)
    local_consts = local_feature_consts(sig, own_mod)

    const_refs(sig).filter_map do |line, mod, sub, method|
      next unless config.feature_modules.include?(mod) && mod != own_mod
      next if local_consts.include?(mod)
      next if core_bv_ref?(config, mod, sub, method)

      target_id = config.module_to_id[mod]
      next if target_id && declared.include?(target_id)

      ref = sub ? "#{mod}::#{sub}" : (method ? "#{mod}.#{method}" : mod)
      Finding.new(
        :file => rel_path, :line => line, :check => "feature-requires",
        :message => "Feature `#{own_id}` references `#{ref}` without declaring `#{target_id}` in `:requires` " \
                    "in `src/ph_composer/features/#{feature_dir}/install.rb` (context/EXTENSIBILITY.md). " \
                    "Declare `#{target_id}` in `:requires` or remove the direct dependency."
      )
    end
  end

  def core_bv_ref?(config, mod, sub, method)
    return false unless mod == "BuildingVersions"
    return config.core_bv_consts.include?(sub) if sub
    return config.core_bv_methods.include?(method) if method

    true
  end

  def local_feature_consts(sig, own_mod)
    declared = Set.new
    inside_own = false
    sig.each_with_index do |tok, idx|
      next unless tok[1] == :on_kw && %w[module class].include?(tok[2])

      name = sig[idx + 1]&.[](1) == :on_const ? sig[idx + 1][2] : nil
      next unless name

      inside_own = true if name == own_mod
      declared.add(name) if inside_own && name != own_mod
    end
    declared
  end

  def const_refs(sig)
    refs = []
    sig.each_with_index do |tok, idx|
      next unless tok[1] == :on_const

      prev = idx.positive? ? sig[idx - 1] : nil
      next if prev && prev[1] == :on_kw && %w[module class].include?(prev[2])

      if prev && prev[1] == :on_op && prev[2] == "::"
        prev2 = idx >= 2 ? sig[idx - 2] : nil
        next unless prev2 && prev2[1] == :on_const && prev2[2] == "PhComposer"
      end

      nxt1 = sig[idx + 1]
      nxt2 = sig[idx + 2]
      sub = nxt1 && nxt1[1] == :on_op && nxt1[2] == "::" && nxt2 && nxt2[1] == :on_const ? nxt2[2] : nil
      method = if !sub && nxt1 && ((nxt1[1] == :on_period) || (nxt1[1] == :on_op && %w[. ::].include?(nxt1[2]))) &&
                  nxt2 && nxt2[1] == :on_ident
                 nxt2[2]
               end
      refs << [tok[0][0], tok[2], sub, method]
    end
    refs
  end

  def check_pure_host_boundary(rel_path, sig)
    core = PURE_CORE_PATHS.include?(rel_path)
    return [] unless core || pure_feature_file?(rel_path)

    sig.each_with_index.filter_map do |tok, idx|
      next unless host_constant_token?(sig, idx, tok)

      Finding.new(
        :file => rel_path, :line => tok[0][0], :check => "pure-host-boundary",
        :message => core ? pure_core_message(tok[2]) : pure_feature_message(tok[2])
      )
    end
  end

  def pure_feature_message(const)
    "Pure feature file references SketchUp host constant `#{const}` " \
      "(context/CODING_STANDARDS.md, \"Pure vs host path classifiers\"). " \
      "Move host-touching code to `host/*.rb` or `*_host.rb` / `*_tool.rb` / `*_menu.rb`."
  end

  def pure_core_message(const)
    "Pure core file references SketchUp host constant `#{const}` (context/EXTENSIBILITY.md, core role table). " \
      "Keep it host-free and reach the Model through a native adapter."
  end

  def pure_feature_file?(rel_path)
    parts = rel_path.split("/")
    return false unless parts[2] == "features" && parts[3]

    feature_dir = parts[3]
    inner = parts[4..]
    base = parts.last
    return true if ALWAYS_PURE_BASENAMES.include?(base) || base.end_with?("_pure.rb") || inner.include?("pure")
    return false unless DEFAULT_PURE_FEATURES.include?(feature_dir)

    !inner.include?("host") && !HOST_FILE_PATTERN.match?(base)
  end

  def host_constant_token?(sig, idx, tok)
    return false unless tok[1] == :on_const && HOST_CONSTANTS.include?(tok[2])

    prev = idx.positive? ? sig[idx - 1] : nil
    return false if prev && ((prev[1] == :on_kw && %w[module class def].include?(prev[2])) || prev[1] == :on_symbeg)
    return false if prev && prev[1] == :on_op && prev[2] == "::" && prev[3].anybits?(Ripper::EXPR_DOT)

    true
  end

  # Ripper distinguishes a setter in a multiple assignment from a read, and knows where
  # the arguments of a command without parentheses end.
  class HostSyntax < Ripper::SexpBuilderPP
    def path_writes
      @path_writes ||= Set.new
    end

    def transparent_commands
      @transparent_commands ||= Set.new
    end

    def on_field(receiver, operator, name)
      path_writes.add(name.last) if name[1] == "active_path"
      super
    end

    def on_command_call(receiver, operator, method, arguments)
      if method[1] == "start_operation" && arguments[0] == :args_add_block
        args = arguments[1]
        flags = args.last(3).map { |arg| arg[1][1] if arg[0] == :var_ref && arg[1][0] == :@kw }
        transparent_commands.add(method.last) if args.length == 4 && flags == TRANSPARENT_START_FLAGS
      end
      super
    end
  end

  # Syntax Ruby 2.7 cannot parse, or parses only as an experiment. Collected while the tree is built.
  class NewerSyntax < Ripper::SexpBuilderPP
    def uses
      @uses ||= []
    end

    def on_def(name, _params, body)
      uses << [name.last[0], "an endless method"] if endless?(body)
      super
    end

    def on_defs(_target, _operator, name, _params, body)
      uses << [name.last[0], "an endless method"] if endless?(body)
      super
    end

    def on_in(*)
      uses << [lineno, "pattern matching"]
      super
    end

    def on_blockarg(name)
      uses << [lineno, "an anonymous block argument"] if name.nil?
      super
    end

    def on_args_add_star(_args, value)
      uses << [lineno, "an anonymous rest argument"] if value.nil?
      super
    end

    def on_assoc_splat(value)
      uses << [lineno, "an anonymous keyword argument"] if value.nil?
      super
    end

    def on_assoc_new(key, value)
      uses << [key.last[0], "hash shorthand"] if value.nil?
      super
    end

    private

    # An endless method's body is one expression; an ordinary body is a list of statements.
    def endless?(body)
      body[0] != :bodystmt || body[1][0].is_a?(Symbol)
    end
  end

  def check_transaction_boundary(rel_path, sig, host)
    return [] if rel_path == TRANSACTION_OWNER

    adapter = TRANSPARENT_ADAPTERS.include?(rel_path)
    sig.each_with_index.filter_map do |tok, idx|
      next unless tok[1] == :on_ident && TRANSACTION_METHODS.include?(tok[2])

      prev = idx.positive? ? sig[idx - 1] : nil
      next if prev && ((prev[1] == :on_kw && prev[2] == "def") || prev[1] == :on_symbeg)

      next if adapter && host.transparent_commands.include?(tok[0])

      message = adapter ? adapter_transaction_message(sig, idx, tok[2]) : direct_transaction_message(tok[2])
      next unless message

      Finding.new(:file => rel_path, :line => tok[0][0], :check => "transaction-boundary", :message => message)
    end
  end

  def direct_transaction_message(method)
    "Direct `#{method}` outside `PhComposer::ModelOperation` and documented transparent " \
      "observers. Wrap native mutations with `PhComposer::ModelOperation.run` " \
      "(context/SKETCHUP_HOST_BEHAVIOR.md)."
  end

  def adapter_transaction_message(sig, idx, method)
    if method == "abort_operation"
      "Transparent observer adapters never call `abort_operation`: aborting transparent work undoes the " \
        "native step it joined (context/SKETCHUP_HOST_BEHAVIOR.md). Write back what changed and commit."
    elsif method == "start_operation" && !transparent_start?(sig, idx)
      "Transparent observer adapters open operations as `start_operation(name, true, false, true)` " \
        "(context/TECH_STACK.md, \"Join the user's Undo step\")."
    end
  end

  # Whether the call at `idx` passes exactly four arguments ending in the literal flags `true, false, true`.
  def transparent_start?(sig, idx)
    return false unless sig[idx + 1]&.[](1) == :on_lparen

    args = call_arguments(sig, idx + 1)
    args.length == 4 && args.last(3).map { |arg| arg.length == 1 ? arg[0][2] : nil } == TRANSPARENT_START_FLAGS
  end

  # Top-level argument token lists of the call whose `(` is at `open_idx`.
  def call_arguments(sig, open_idx)
    args = [[]]
    depth = 0
    sig[open_idx..].each do |tok|
      depth -= 1 if %i[on_rparen on_rbracket on_rbrace].include?(tok[1])
      break if depth.zero? && tok[1] != :on_lparen

      if depth == 1 && tok[1] == :on_comma
        args << []
      elsif depth.positive?
        args.last << tok
      end
      depth += 1 if %i[on_lparen on_lbracket on_lbrace on_tlambeg].include?(tok[1])
    end
    args.reject(&:empty?)
  end

  def check_host_ownership(rel_path, sig, host)
    sig.each_with_index.filter_map do |tok, idx|
      next unless idx > 1 && tok[1] == :on_ident && %w[. &.].include?(sig[idx - 1][2])

      message = host_ownership_message(rel_path, sig, idx, host)
      next unless message

      Finding.new(:file => rel_path, :line => tok[0][0], :check => "host-ownership", :message => message)
    end
  end

  def host_ownership_message(rel_path, sig, idx, host)
    name = sig[idx][2]
    if name == "active_path" && host.path_writes.include?(sig[idx][0])
      return if rel_path == EDIT_CONTEXT_PATH

      "Only `PhComposer::EditContext` (`session/edit_context.rb`) writes `model.active_path` " \
        "(context/TECH_STACK.md, \"SketchUp Model and transaction rules\")."
    elsif MODEL_ONLY_CALLS.key?(name) && model_receiver?(sig[idx - 2])
      "#{MODEL_ONLY_CALLS[name]} (context/SKETCHUP_HOST_BEHAVIOR.md)."
    end
  end

  def model_receiver?(tok)
    %i[on_ident on_ivar].include?(tok[1]) && MODEL_RECEIVERS.include?(tok[2])
  end

  def check_window_calls(rel_path, sig)
    sig.filter_map do |tok|
      next unless %i[on_ident on_tstring_content].include?(tok[1])

      owner, message = WINDOW_CALLS[tok[2]]
      next if owner.nil? || owner == rel_path

      Finding.new(:file => rel_path, :line => tok[0][0], :check => "window-calls", :message => message)
    end
  end

  def check_feature_shortcuts(config, rel_path, sig)
    findings = record_write_findings(config, rel_path, sig)
    return findings unless rel_path.split("/")[2] == "features"

    allowed = REQUEST_ADAPTATIONS[rel_path.delete_prefix("src/ph_composer/features/")]
    sig.each_with_index do |tok, idx|
      next unless tok[1] == :on_ident && tok[2] == "with" && idx >= 2
      next unless %w[. &.].include?(sig[idx - 1][2]) && %w[request @request].include?(sig[idx - 2][2])

      if allowed && request_adaptation?(sig, idx, allowed)
        allowed = nil
        next
      end

      findings << Finding.new(
        :file => rel_path, :line => tok[0][0], :check => "feature-shortcut",
        :message => "Pass named values instead of deriving a handler request (context/EXTENSIBILITY.md)."
      )
    end
    const_refs(sig).each do |line, mod, _sub, method|
      shortcut = if mod == "Panel"
                   "Feature code never references the shell's `Panel`; end a mutation with " \
                     "`session.changed` and report background failures through `session.notice`"
                 elsif mod == "HandlerRequest" && %w[for new].include?(method)
                   "Feature code never builds `HandlerRequest.#{method}`; the shell creates handler requests"
                 end
      next unless shortcut

      findings << Finding.new(
        :file => rel_path, :line => line, :check => "feature-shortcut",
        :message => "#{shortcut} (context/TECH_STACK.md, \"Durable delivery rules\"; context/CONTRACTS.md)."
      )
    end
    findings
  end

  def request_adaptation?(sig, idx, allowed)
    return false unless sig[idx + 1]&.[](1) == :on_lparen

    args = call_arguments(sig, idx + 1)
    args.size == 1 && args.first.take(3).map { |tok| tok[2] } == [":", allowed, "=>"]
  end

  def record_write_findings(config, rel_path, sig)
    return [] if rel_path == ENTITY_STORE_PATH

    sig.each_with_index.filter_map do |tok, idx|
      next unless idx.positive? && tok[1] == :on_ident && tok[2] == "set_attribute"
      next unless %w[. &.].include?(sig[idx - 1][2])

      name = record_dictionary(config, sig, idx)
      next unless name

      Finding.new(
        :file => rel_path, :line => tok[0][0], :check => "feature-shortcut",
        :message => "Direct `set_attribute` on record dictionary `#{name}`; write records through " \
                    "`Records::EntityStore` (context/EXTENSIBILITY.md)."
      )
    end
  end

  def record_dictionary(config, sig, idx)
    cursor = sig[idx + 1]&.[](1) == :on_lparen ? idx + 2 : idx + 1
    kinds = sig[cursor, 3]&.map { |tok| tok[1] }
    if kinds == %i[on_tstring_beg on_tstring_content on_tstring_end]
      name = sig[cursor + 1][2]
      return name if config.record_dictionaries.include?(name)
    end

    cursor += 2 while sig[cursor]&.[](1) == :on_const && sig[cursor + 1]&.[](2) == "::"
    return unless sig[cursor]&.[](1) == :on_const

    name = sig[cursor][2]
    return name if %w[ZONE_DICTIONARY FACE_DICTIONARY STAMP_DICTIONARY VERSION_DICTIONARY].include?(name)
    return unless name.end_with?("_STORE") && sig[cursor + 1, 2].map { |tok| tok[2] } == %w[. dictionary]

    "#{name}.dictionary"
  end

  def check_escape_hatches(rel_path, tokens)
    comments = tokens.select { |tok| tok[1] == :on_comment }
    comment_by_line = comments.to_h { |tok| [tok[0][0], tok[2]] }
    findings = []
    comments.each do |tok|
      line = tok[0][0]
      text = tok[2]
      if (match = text.match(PLACEHOLDER_MARKER))
        findings << Finding.new(
          :file => rel_path, :line => line, :check => "escape-hatch-comment",
          :message => "Remove placeholder `#{match[0]}` comment from `src/` (context/CODING_STANDARDS.md, " \
                      "\"Comments\"; .agents/skills/ph-composer-comment-review/SKILL.md)."
        )
      end
      next unless RUBOCOP_DISABLE.match?(text)
      next if explained_rubocop_disable?(text, comment_by_line[line - 1])

      findings << Finding.new(
        :file => rel_path, :line => line, :check => "escape-hatch-comment",
        :message => "`rubocop:disable` in `src/` requires a reason on a preceding comment line or after `--` " \
                    "(context/CODING_STANDARDS.md, \"Line and size limits\")."
      )
    end
    findings
  end

  def check_error_taxonomy(rel_path, sig)
    sig.each_with_index.filter_map do |tok, idx|
      next unless tok[1] == :on_ident && %w[raise fail].include?(tok[2])
      next if idx.positive? && [".", "&.", "def", ":"].include?(sig[idx - 1][2])

      raised = sig[idx + 1]&.[](1) == :on_lparen ? idx + 2 : idx + 1
      raised += 1 if sig[raised]&.[](2) == "::"
      raised += 2 if sig[raised]&.[](2) == "PhComposer" && sig[raised + 1]&.[](2) == "::"
      # A bare re-raise ends its line; what follows is another statement.
      next unless sig[raised] && sig[raised][0][0] == tok[0][0] && untyped_error?(rel_path, sig, raised)

      Finding.new(
        :file => rel_path, :line => tok[0][0], :check => "error-taxonomy",
        :message => "Raise `UserError` for a message the panel shows, `CodedError` when a caller reads the code, or " \
                    "`InternalError` for the log (src/ph_composer/core/errors.rb)."
      )
    end
  end

  def untyped_error?(rel_path, sig, index)
    tok = sig[index]
    return true if %i[on_tstring_beg on_heredoc_beg].include?(tok[1])
    return false unless tok[1] == :on_const && sig[index + 1]&.[](2) != "::"

    UNTYPED_ERRORS.include?(tok[2]) || (tok[2] == "Error" && !rel_path.start_with?("src/ph_composer/library/"))
  end

  def check_contributed_rescues(rel_path, text)
    return [] unless text.include?("StandardError")

    lines = []
    boundary = CONTRIBUTED_BOUNDARIES.include?(rel_path)
    each_guarded_body(Ripper.sexp(text)) do |body, rescued|
      line = rescued["StandardError"]
      lines << line if line && (boundary || contributed_call?(body))
    end
    lines.sort.map do |line|
      Finding.new(
        :file => rel_path, :line => line, :check => "contributed-rescue",
        :message => "`rescue StandardError` around contributed code misses an unimplemented method or a failed " \
                    "`require`. Rescue `*CONTRIBUTED_ERRORS` (src/ph_composer/core/errors.rb; " \
                    "context/TECH_STACK.md, \"Errors\")."
      )
    end
  end

  # Every body that has a rescue, with the constants its clauses name and the line of each.
  def each_guarded_body(node, &block)
    return unless node.is_a?(Array)

    yield(node[1], rescued_constants(node[2])) if node[0] == :bodystmt && node[2]
    node.each { |child| each_guarded_body(child, &block) }
  end

  def rescued_constants(clause)
    found = {}
    while clause
      each_node(clause[1]) { |node| found[node[1]] = node[2][0] if node[0] == :@const }
      clause = clause[4]
    end
    found
  end

  # Whether `node` calls a declaration's callable (`item.summary.call`) or a host follow-up. The statements of a
  # nested body that rescues `CONTRIBUTED_ERRORS` answer for themselves; its rescue, else and ensure do not.
  def contributed_call?(node)
    return false unless node.is_a?(Array)
    return true if declared_callable?(node) || follow_up?(node)

    guarded = node[0] == :bodystmt && node[2] && rescued_constants(node[2]).key?("CONTRIBUTED_ERRORS")
    (guarded ? node.drop(2) : node).any? { |child| contributed_call?(child) }
  end

  # `.call` or `.()` on what another object's method answered, so not on a local, an instance variable or a constant.
  def declared_callable?(node)
    return false unless called_method(node) == "call"

    receiver = node[1]
    receiver = receiver[1] if receiver[0] == :method_add_arg
    receiver[0] == :call
  end

  def follow_up?(node)
    called_method(node) == "run" && node[1].flatten.include?("HostFollowUp")
  end

  # The method a call names, with or without parentheses. Ripper gives `.()` the bare symbol `:call`.
  def called_method(node)
    return unless %i[call command_call].include?(node[0])

    node[3].is_a?(Array) ? node[3][1] : node[3].to_s
  end

  def each_node(node, &block)
    return unless node.is_a?(Array)

    yield(node) if node[0].is_a?(Symbol)
    node.each { |child| each_node(child, &block) }
  end

  def check_kept_objects(rel_path, text)
    return [] unless KEPT_SUPERCLASS.match?(text)

    findings = []
    each_node(Ripper.sexp(text)) do |node|
      next unless node[0] == :class && kept_superclass?(node[2])

      kept = kept_references(node[3])
      next if kept.empty?

      findings << Finding.new(
        :file => rel_path, :line => node[1].last[2][0], :check => "kept-objects",
        :message => "SketchUp keeps this object after its Model closes, and so its #{kept.join(', ')} " \
                    "(context/SKETCHUP_HOST_BEHAVIOR.md, \"Models that have closed\"). Define `release`, which sets " \
                    "each to nil, and call it from the owner's `detach`."
      )
    end
    findings
  end

  # `Sketchup::Overlay` or `::Sketchup::Overlay`, and any observer.
  def kept_superclass?(node)
    node && node[0] == :const_path_ref && node[1][1][1] == "Sketchup" && node[2][1].match?(/(?:Overlay|Observer)\z/)
  end

  # The instance variables a class sets, by any form of assignment, and its own `release` does not set to nil.
  # `@model` is SketchUp's own object.
  def kept_references(body)
    set, cleared = [], ["@model"]
    each_own_node(body) do |node|
      set << node[1][1] if node[0] == :var_field && node[1]&.first == :@ivar
      next unless node[0] == :def && node[1][1] == "release"

      each_own_node(node.last) do |inner|
        cleared << inner[1][1][1] if inner[0] == :assign && inner[2].flatten.first(3) == [:var_ref, :@kw, "nil"]
      end
    end
    set.uniq - cleared
  end

  # Every node but those of a class, module or singleton class inside this one.
  def each_own_node(node, &block)
    return if !node.is_a?(Array) || %i[class module sclass].include?(node[0])

    yield(node) if node[0].is_a?(Symbol)
    node.each { |child| each_own_node(child, &block) }
  end

  def check_newer_syntax(rel_path, text)
    NewerSyntax.new(text).tap(&:parse).uses.map do |line, name|
      Finding.new(
        :file => rel_path, :line => line, :check => "newer-syntax",
        :message => "Write this without #{name}: `src/` keeps to Ruby 2.7 syntax plus `Data.define` " \
                    "(context/CODING_STANDARDS.md, \"Ruby\")."
      )
    end
  end

  def explained_rubocop_disable?(text, previous_comment)
    return true if EXPLAINED_DISABLE.match?(text)
    return false unless previous_comment
    return false if MAGIC_COMMENT.match?(previous_comment) || RUBOCOP_DISABLE.match?(previous_comment)

    !previous_comment.sub(/\A#+/, "").strip.empty?
  end

  def main(argv = ARGV)
    root = File.expand_path("..", __dir__)
    findings = scan(root, argv)
    if findings.empty?
      puts "lint-architecture: ok"
      0
    else
      findings.each { |finding| warn finding.format_line }
      warn "lint-architecture: #{findings.length} violation(s)"
      1
    end
  end
end

exit(ArchitectureLint.main) if $PROGRAM_NAME == __FILE__
