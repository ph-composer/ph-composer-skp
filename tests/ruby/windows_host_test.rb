# frozen_string_literal: true

require "minitest/mock"
require_relative "../test_helper"

# What only real Windows can show, run by CI's Windows job and skipped elsewhere. It has Ruby and the file system
# but no SketchUp, so a pass says nothing about SketchUp for Windows (docs/DEVELOPMENT.md, "The Windows job").
class WindowsHostTest < PhComposerTestCase
  HostFiles = PhComposer::HostFiles
  Settings = PhComposer::ComputerSettings
  Pair = PhComposer::Export::ArtifactPair
  Credentials = PhComposer::Library::Connection::CredentialStore

  def setup
    skip "Needs Windows" unless Gem.win_platform?
    super
    # Folder names Windows allows and careless code trips on. `mktmpdir` would drop the letters outside ASCII.
    @folder = File.join(Dir.mktmpdir("windows_host"), "Zoë 東 [old] {a}").tap { |path| Dir.mkdir(path) }
  end

  def teardown
    FileUtils.rm_rf(File.dirname(@folder)) if @folder
    super
  end

  def test_a_new_file_keeps_the_bytes_it_is_given
    path = File.join(@folder, "new")
    File.open(path, HostFiles::NEW_FILE) { |file| file.write("one\ntwo\r\n") }

    assert_equal "one\ntwo\r\n".b, File.binread(path)
  end

  # Windows itself refuses the rename while the reader has the file open, and takes it once the reader is done.
  def test_a_replacement_waits_for_a_reader_to_let_the_file_go
    path, staged = %w[file staged].map { |name| File.join(@folder, name).tap { |file| File.write(file, name) } }
    reader = File.open(path)
    assert_raises(Errno::EACCES) { File.rename(staged, path) }
    closing = Thread.new do
      sleep(0.1)
      reader.close
    end
    HostFiles.wait_while_held { File.rename(staged, path) }
    closing.join

    assert_equal "staged", File.read(path)
  end

  def test_the_settings_go_where_windows_says_the_roaming_folder_is
    Settings.directory = nil
    assert_equal File.join(ENV.fetch("APPDATA").tr("\\", "/"), "PH-Composer"), Settings.directory

    before = ENV.fetch("APPDATA")
    ENV["APPDATA"] = @folder.tr("/", "\\")
    2.times { |count| Settings.write("ph_composer.first") { { "count" => count } } }
    assert_equal({ "count" => 1 }, Settings.read("ph_composer.first"))
    assert_equal %w[settings.json settings.lock], Dir.children(File.join(@folder, "PH-Composer")).sort
  ensure
    ENV["APPDATA"] = before if before
  end

  # Ruby's `File.dirname` of a drive's root is that root, so a search for an existing parent must stop there.
  def test_a_climate_folder_on_a_drive_that_is_gone_leaves_the_others_usable
    gone = ("D".."Z").map { |letter| "#{letter}:/" }.find { |root| !File.exist?(root) }
    rows = [{ "location" => "#{gone}Weather/Phius", "name" => "Gone" }]

    assert_nil PhComposer::Climate::Folders::Operations.send(:refuse_overlap, rows, @folder)
    assert_raises(PhComposer::CodedError) do
      PhComposer::Climate::Folders::Operations.send(:refuse_overlap, rows, "#{gone.downcase}weather/PHIUS/NY")
    end
  end

  # Windows takes `Phius` and `PHIUS` as one folder, and Ruby's real path keeps the case it was asked for.
  def test_a_climate_folder_reached_in_another_case_overlaps
    listed = File.join(@folder, "Phius").tap { |path| Dir.mkdir(path) }
    rows = [{ "location" => listed, "name" => "Listed" }]

    assert_raises(PhComposer::CodedError) do
      PhComposer::Climate::Folders::Operations.send(:refuse_overlap, rows, File.join(@folder, "PHIUS"))
    end
  end

  # The process is ended between the two renames, as a crash of SketchUp would.
  def test_a_pair_cut_off_by_a_lost_process_is_put_back_by_the_next_run
    hbjson = File.join(@folder, "model.hbjson")
    report = ->(run) { "<p id=\"phc-export-result\">#{run}</p>\n" }
    Pair::Transaction.new(hbjson, :run_id => "old").commit("{}\n", report.call("old"))
    child = start_other_process(<<~'RUBY', hbjson)
      die = ->(point) { Process.kill(:KILL, Process.pid) if point == :after_hbjson_commit }
      PhComposer::Export::ArtifactPair::Transaction.new(ARGV.fetch(0), :run_id => "lost", :fault => die)
                                                   .commit("[]", '<p id="phc-export-result">lost</p>')
    RUBY
    child.close
    assert_equal "[]", File.binread(hbjson)

    Pair::Transaction.new(hbjson, :run_id => "next").recover

    assert_equal ["{}\n", report.call("old")], [hbjson, Pair.report_path(hbjson)].map { |path| File.binread(path) }
    assert_equal 2, Dir.children(@folder).length
  end

  # The job turns long paths off, as Windows does unless an administrator turns them on.
  def test_a_destination_too_long_for_windows_says_so_and_leaves_nothing
    hbjson = File.join(@folder, "#{'n' * (230 - @folder.length)}.hbjson")
    error = assert_raises(Pair::LongPathError) do
      Pair::Transaction.new(hbjson, :run_id => "long").commit("{}", "<p id=\"phc-export-result\">long</p>")
    end

    refute_includes error.message, @folder
    assert_empty Dir.children(@folder)
  end

  def test_credential_manager_writes_reads_replaces_and_deletes_one_synthetic_item
    skip "Writes to this account's Credential Manager, so only CI runs it" unless ENV["CI"]
    Credentials.backend = Credentials::CredentialManager.new
    connection = "ci-#{SecureRandom.hex(8)}"
    assert_nil Credentials.read("test.windows", connection)
    ["\xFE\0a".b, "x" * Credentials::MAX_BYTES].each do |value|
      Credentials.write("test.windows", connection, value)
      assert_equal value.b, Credentials.read("test.windows", connection)
    end
    assert Credentials.delete("test.windows", connection)
    refute Credentials.delete("test.windows", connection)
  end
end
