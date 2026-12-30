# frozen_string_literal: true

require_relative "../test_helper"

# The HBJSON and its report are written as one pair or not at all, only into test-owned temporary
# folders. Every injected failure leaves the previous pair, and any unrelated file
# beside it, byte for byte as it was.
class ArtifactPairTest < PhComposerTestCase
  Pair = PhComposer::Export::ArtifactPair
  Crash = Class.new(Exception)

  def test_writes_and_replaces_one_coordinated_pair
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      report = Pair.report_path(hbjson)
      first = Pair::Transaction.new(hbjson, :run_id => "one").commit(model("one"), report_html("one"))
      refute first.replaced
      second = Pair::Transaction.new(hbjson, :run_id => "two").commit(model("two"), report_html("two"))

      assert second.replaced
      assert_equal model("two"), File.read(hbjson)
      assert_equal report_html("two"), File.read(report)
      assert_empty owned_files(directory)
    end
  end

  # On Windows a file opened as text would end each line in CRLF, and the byte check would refuse every export.
  def test_the_pair_holds_the_bytes_it_was_given
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      texts = [JSON.pretty_generate("type" => "Model", "name" => "Zoë"), "#{report_html('one')}\n"]
      Pair::Transaction.new(hbjson, :run_id => "one").commit(*texts)

      assert_equal texts.map(&:b), [hbjson, Pair.report_path(hbjson)].map { |path| File.binread(path) }
    end
  end

  # The journal is UTF-8 whatever this computer's default encoding is.
  def test_a_file_name_outside_ascii_recovers_under_another_default_encoding
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "Zoë 東.hbjson")
      Pair::Transaction.new(hbjson, :run_id => "old").commit(model("old"), report_html("old"))
      fault = proc { |point| raise Crash if point == :after_hbjson_commit }
      assert_raises(Crash) do
        Pair::Transaction.new(hbjson, :run_id => "new", :fault => fault).commit(model("new"), report_html("new"))
      end

      with_default_external(Encoding::Windows_1252) { Pair::Transaction.new(hbjson, :run_id => "next").recover }

      assert_equal model("old").b, File.binread(hbjson)
      assert_empty owned_files(directory)
    end
  end

  def test_on_windows_the_commit_waits_for_a_program_that_has_a_file_open
    Sketchup.platform_value = :platform_win
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      Pair::Transaction.new(hbjson, :run_id => "old").commit(model("old"), report_html("old"))
      refused = Hash.new(0)
      %i[rename delete].each do |name|
        original = File.method(name)
        refused[name] = lambda do |*paths|
          key = [name, *paths]
          raise Errno::EACCES, paths.first if (refused[key] += 1) == 1

          original.call(*paths)
        end
      end

      File.stub(:rename, refused[:rename]) do
        File.stub(:delete, refused[:delete]) do
          Pair::Transaction.new(hbjson, :run_id => "new").commit(model("new"), report_html("new"))
        end
      end
      assert_equal model("new"), File.read(hbjson)
      assert_empty owned_files(directory)
    end
  end

  # The user agreed to replace the files as they were, so one changed during the wait is kept.
  def test_a_file_changed_while_the_commit_waits_is_not_replaced
    Sketchup.platform_value = :platform_win
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      Pair::Transaction.new(hbjson, :run_id => "old").commit(model("old"), report_html("old"))
      rename = File.method(:rename)
      changing = lambda do |from, to|
        if from == Pair.report_path(hbjson) && File.read(from) == report_html("old")
          File.write(from, "edited")
          raise Errno::EACCES, from
        end
        rename.call(from, to)
      end

      File.stub(:rename, changing) do
        assert_raises(Pair::PairError) do
          Pair::Transaction.new(hbjson, :run_id => "new").commit(model("new"), report_html("new"))
        end
      end
      assert_equal [model("old"), "edited"], [hbjson, Pair.report_path(hbjson)].map { |path| File.read(path) }
      assert_empty owned_files(directory)
    end
  end

  # The report cannot be placed and the new HBJSON cannot be removed again. The journal and the old files stay for the
  # next run, and the user is told what to close.
  def test_a_rollback_that_is_refused_says_so_and_the_next_run_finishes_it
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      Pair::Transaction.new(hbjson, :run_id => "old").commit(model("old"), report_html("old"))
      fault = proc { |point| raise Errno::EACCES if point == :after_hbjson_commit }

      error = File.stub(:delete, ->(path) { raise Errno::EACCES, path }) do
        assert_raises(Pair::UnrecoveredPairError) do
          Pair::Transaction.new(hbjson, :run_id => "new", :fault => fault).commit(model("new"), report_html("new"))
        end
      end
      refute_includes error.message, directory
      Pair::Transaction.new(hbjson, :run_id => "next").recover

      assert_equal [model("old"), report_html("old")],
                   [hbjson, Pair.report_path(hbjson)].map { |path| File.read(path) }
      assert_empty owned_files(directory)
    end
  end

  # Windows answers "not found" for a path that is too long. The names the commit writes beside the destination are
  # longer than the user's own, so the user is told what to shorten.
  def test_a_path_too_long_for_windows_is_named_as_the_reason
    Sketchup.platform_value = :platform_win
    fault = proc { |point| raise Errno::ENOENT if point == :after_journal }
    Dir.mktmpdir("phc-export-pair") do |directory|
      commit = lambda do |name|
        Pair::Transaction.new(File.join(directory, "#{name}.hbjson"), :run_id => "one", :fault => fault)
                         .commit(model("one"), report_html("one"))
      end

      error = assert_raises(Pair::LongPathError) { commit.call("n" * (230 - directory.length)) }
      assert_match(/too long for Windows by \d+ characters/, error.message)
      refute_includes error.message, directory
      refute_kind_of Pair::DestinationError, assert_raises(Pair::PairError) { commit.call("n") }
      assert_empty Dir.children(directory)
    end
  end

  def test_the_pair_gets_the_users_ordinary_file_permissions
    skip "Windows has no POSIX modes" if Gem.win_platform?
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      Pair::Transaction.new(hbjson, :run_id => "one").commit(model("one"), report_html("one"))

      expected = 0o666 & ~File.umask
      assert_equal expected, File.stat(hbjson).mode & 0o777
      assert_equal expected, File.stat(Pair.report_path(hbjson)).mode & 0o777
    end
  end

  def test_refuses_an_incomplete_prior_pair
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      File.write(hbjson, model("old"))

      assert_equal Pair::INCOMPLETE, Pair.destination_problem(hbjson), "a native client refuses before asking"
      assert_includes Pair.destination_problem(File.join(directory, "model")), ".hbjson"
      assert_raises(Pair::IncompletePriorPairError) do
        Pair::Transaction.new(hbjson, :run_id => "new").commit(model("new"), report_html("new"))
      end
      assert_equal model("old"), File.read(hbjson)
      refute File.exist?(Pair.report_path(hbjson))
    end
  end

  def test_a_failed_rename_restores_the_prior_pair_and_leaves_other_files_alone
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      report = Pair.report_path(hbjson)
      File.write(hbjson, model("old"))
      File.write(report, report_html("old"))
      File.write(File.join(directory, "notes.txt"), "unrelated")
      before = snapshot(directory)
      rename = File.method(:rename)
      failing = lambda do |from, to|
        raise Errno::EACCES, to if to == report && from.include?(".stage")

        rename.call(from, to)
      end

      File.stub(:rename, failing) do
        assert_raises(Pair::PairError) do
          Pair::Transaction.new(hbjson, :run_id => "new").commit(model("new"), report_html("new"))
        end
      end
      assert_equal before, snapshot(directory)
    end
  end

  def test_every_recoverable_commit_failure_restores_the_prior_pair
    points = %i[
      after_hbjson_stage after_report_stage after_journal after_hbjson_backup after_report_backup
      after_hbjson_commit after_report_commit
    ]
    points.each do |point|
      Dir.mktmpdir("phc-export-pair") do |directory|
        hbjson = File.join(directory, "model.hbjson")
        report = Pair.report_path(hbjson)
        File.write(hbjson, model("old"))
        File.write(report, report_html("old"))
        fault = proc { |current| raise IOError, current.to_s if current == point }

        assert_raises(Pair::PairError, point) do
          Pair::Transaction.new(hbjson, :run_id => "new", :fault => fault).commit(
            model("new"), report_html("new")
          )
        end
        assert_equal model("old"), File.read(hbjson), point
        assert_equal report_html("old"), File.read(report), point
        assert_empty owned_files(directory), point
      end
    end
  end

  def test_next_run_recovers_an_interrupted_commit_before_working
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      report = Pair.report_path(hbjson)
      File.write(hbjson, model("old"))
      File.write(report, report_html("old"))
      fault = proc { |point| raise Crash, "simulated process loss" if point == :after_hbjson_commit }

      assert_raises(Crash) do
        Pair::Transaction.new(hbjson, :run_id => "crash", :fault => fault).commit(
          model("new"), report_html("crash")
        )
      end

      assert_nil Pair.destination_problem(hbjson), "an interrupted run's journal is left to the commit's recovery"
      Pair::Transaction.new(hbjson, :run_id => "recovery").recover
      assert_equal model("old"), File.read(hbjson)
      assert_equal report_html("old"), File.read(report)
      assert_empty owned_files(directory)
    end
  end

  # The file system finds the lost run's journal under either name, so the recovery must take the two as one.
  def test_next_run_recovers_an_interrupted_commit_when_only_the_case_of_the_name_differs
    Dir.mktmpdir("phc-export-pair") do |directory|
      skip "This file system takes names in another case as other files" unless ignores_case?(directory)
      hbjson = File.join(directory, "model.hbjson")
      Pair::Transaction.new(hbjson, :run_id => "old").commit(model("old"), report_html("old"))
      before = snapshot(directory)
      { "MODEL.hbjson" => :after_hbjson_commit, "model.HBJSON" => :after_report_backup }.each do |name, point|
        lose_commit(hbjson, point)
        Pair::Transaction.new(File.join(directory, name), :run_id => "next").recover
        assert_equal before, snapshot(directory), "the prior pair is back under its own names"
      end

      lose_commit(hbjson)
      Pair::Transaction.new(File.join(directory, "MODEL.hbjson"), :run_id => "next")
                       .commit(model("next"), report_html("next"))
      assert_equal({ "MODEL.hbjson" => model("next"), "MODEL-export-report.html" => report_html("next") },
                   snapshot(directory))
    end
  end

  def test_a_journal_that_names_a_different_file_is_refused
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      lose_commit(hbjson)
      journal = File.join(directory, ".model.hbjson.ph-composer-export-commit.json")
      others = ["other.hbjson"]
      others << "MODEL.hbjson" unless ignores_case?(directory)
      others.each do |name|
        FileUtils.cp(journal, journal.sub("model.hbjson", name))
        before = snapshot(directory)

        error = assert_raises(Pair::PairError, name) do
          Pair::Transaction.new(File.join(directory, name), :run_id => "next").recover
        end
        assert_includes error.message, "targets another artifact"
        assert_equal before, snapshot(directory), name
      end
    end
  end

  # Some file systems list a name in another encoding than it was saved in, so the recovery must not read the list.
  def test_next_run_recovers_when_the_case_and_the_encoding_of_an_accent_differ
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "Cafe\u0301.hbjson")
      Pair::Transaction.new(hbjson, :run_id => "old").commit(model("old"), report_html("old"))
      asked = File.join(directory, "CAF\u00c9.hbjson")
      skip "This file system takes the two encodings as two files" unless File.exist?(asked)
      lose_commit(hbjson)

      Pair::Transaction.new(asked, :run_id => "next").recover

      assert_equal model("old"), File.read(hbjson)
      assert_empty owned_files(directory)
    end
  end

  # A link to a journal is another name for the same bytes, not the same destination.
  def test_a_journal_linked_under_another_name_is_refused
    kinds = Gem.win_platform? ? %i[link] : %i[link symlink]
    kinds.each do |kind|
      Dir.mktmpdir("phc-export-pair") do |directory|
        hbjson = File.join(directory, "model.hbjson")
        lose_commit(hbjson)
        journal = File.join(directory, ".model.hbjson.ph-composer-export-commit.json")
        File.public_send(kind, journal, journal.sub("model", "other"))
        names = ignores_case?(directory) ? %w[other OTHER] : %w[other]
        before = snapshot(directory)

        names.each do |name|
          assert_raises(Pair::PairError, "#{kind} #{name}") do
            Pair::Transaction.new(File.join(directory, "#{name}.hbjson"), :run_id => "next").recover
          end
          assert_equal before, snapshot(directory), "#{kind} #{name}"
        end
      end
    end
  end

  def test_a_journal_that_records_no_usable_file_name_is_refused
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      lose_commit(hbjson)
      path = File.join(directory, ".model.hbjson.ph-composer-export-commit.json")
      journal = JSON.parse(File.read(path))
      ["a\0.hbjson", "../model.hbjson", 5, nil].each do |name|
        File.write(path, JSON.generate(journal.merge("hbjson_final" => name)))

        assert_raises(Pair::PairError, name.inspect) { Pair::Transaction.new(hbjson, :run_id => "next").recover }
        assert_equal model("lost"), File.read(hbjson), name.inspect
      end
    end
  end

  # Process loss between staging the committed journal and renaming it leaves the prepared journal and
  # the new stage file. The next run rolls back from the journal and must also clear that stage.
  def test_next_commit_recovers_a_process_lost_while_marking_the_journal_committed
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      report = Pair.report_path(hbjson)
      File.write(hbjson, model("old"))
      File.write(report, report_html("old"))
      fault = proc { |point| raise Crash, "simulated process loss" if point == :after_committed_journal_stage }

      assert_raises(Crash) do
        Pair::Transaction.new(hbjson, :run_id => "crash", :fault => fault).commit(model("new"), report_html("crash"))
      end
      written = Pair::Transaction.new(hbjson, :run_id => "next").commit(model("next"), report_html("next"))

      [[hbjson, "hbjson"], [report, "report"]].each do |file, key|
        bytes = File.binread(file)
        assert_equal [Digest::SHA256.hexdigest(bytes), bytes.bytesize],
                     written.files.fetch(key).values_at("sha256", "bytes")
      end
      assert_equal model("next"), File.read(hbjson)
      assert_equal report_html("next"), File.read(report)
      assert_empty owned_files(directory)
    end
  end

  def test_cleanup_interruption_keeps_the_verified_new_pair
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      report = Pair.report_path(hbjson)
      File.write(hbjson, model("old"))
      File.write(report, report_html("old"))
      fault = proc do |point|
        raise Crash, "simulated cleanup interruption" if point == :after_hbjson_backup_cleanup
      end

      assert_raises(Crash) do
        Pair::Transaction.new(hbjson, :run_id => "new", :fault => fault).commit(
          model("new"), report_html("new")
        )
      end

      assert_equal model("new"), File.read(hbjson)
      assert_equal report_html("new"), File.read(report)
      Pair::Transaction.new(hbjson, :run_id => "recovery").recover
      assert_equal model("new"), File.read(hbjson)
      assert_equal report_html("new"), File.read(report)
      assert_empty owned_files(directory)
    end
  end

  def test_failed_new_destination_leaves_no_partial_final
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      fault = proc { |point| raise IOError, "stop" if point == :after_hbjson_commit }

      assert_raises(Pair::PairError) do
        Pair::Transaction.new(hbjson, :run_id => "new", :fault => fault).commit(
          model("new"), report_html("new")
        )
      end
      refute File.exist?(hbjson)
      refute File.exist?(Pair.report_path(hbjson))
      assert_empty owned_files(directory)
    end
  end

  def test_next_run_removes_an_interrupted_journal_stage_before_any_artifact_write
    Dir.mktmpdir("phc-export-pair") do |directory|
      hbjson = File.join(directory, "model.hbjson")
      journal_stage = File.join(directory, ".model.hbjson.ph-composer-export-commit.json.stage")
      File.write(journal_stage, "partial journal")

      Pair::Transaction.new(hbjson, :run_id => "recovery").recover

      refute File.exist?(journal_stage)
      refute File.exist?(hbjson)
      refute File.exist?(Pair.report_path(hbjson))
    end
  end

  private

  def model(run_id)
    JSON.generate("type" => "Model", "run_id" => run_id)
  end

  def report_html(run_id)
    "<html><script id=\"phc-export-result\">#{run_id}</script></html>"
  end

  # Ends a commit to `hbjson` partway, as a crash of SketchUp would; by default between its two final renames.
  def lose_commit(hbjson, at = :after_hbjson_commit)
    fault = proc { |point| raise Crash, "simulated process loss" if point == at }
    assert_raises(Crash) do
      Pair::Transaction.new(hbjson, :run_id => "lost", :fault => fault).commit(model("lost"), report_html("lost"))
    end
  end

  def ignores_case?(directory)
    probe = File.join(directory, "probe")
    File.write(probe, "")
    File.exist?(File.join(directory, "PROBE"))
  ensure
    File.delete(probe)
  end

  def with_default_external(encoding)
    before = Encoding.default_external
    verbose, $VERBOSE = $VERBOSE, nil
    Encoding.default_external = encoding
    yield
  ensure
    Encoding.default_external = before
    $VERBOSE = verbose
  end

  def snapshot(directory)
    Dir.children(directory).sort.to_h { |name| [name, File.binread(File.join(directory, name))] }
  end

  def owned_files(directory)
    Dir.children(directory).grep(/ph-composer-export/)
  end
end
