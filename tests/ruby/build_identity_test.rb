# frozen_string_literal: true

require_relative "../test_helper"

# Which package is running: the RBZ's recorded build, or a development build from a source checkout.
class BuildIdentityTest < PhComposerTestCase
  BuildIdentity = PhComposer::BuildIdentity
  def setup
    super
    @directory = Dir.mktmpdir("phc-build-")
    BuildIdentity.record_path = File.join(@directory, "build.json")
  end

  def teardown
    FileUtils.remove_entry(@directory)
    super
  end

  def test_a_source_checkout_is_a_development_build
    assert_equal ["development", nil], [BuildIdentity.build, BuildIdentity.commit]
    assert BuildIdentity.development?
    assert_match(/\A[0-9a-f]{12}\z/, BuildIdentity.manifest)
  end

  def test_a_package_reports_its_recorded_build_and_commit
    File.write(File.join(@directory, "build.json"),
               JSON.generate("build" => "0123456789ab", "commit" => "a1b2c3d4e5f6-dirty",
                             "ruby_files" => ["extension.rb"]))

    assert_equal %w[0123456789ab a1b2c3d4e5f6-dirty], [BuildIdentity.build, BuildIdentity.commit]
  end

  def test_a_record_it_cannot_trust_is_unavailable_rather_than_development
    File.write(File.join(@directory, "build.json"),
               JSON.generate("build" => "/Users/example", "commit" => "not a commit"))

    assert_equal ["unavailable", nil], [BuildIdentity.build, BuildIdentity.commit]
  end

  # Installing over an older build leaves the files it no longer ships (context/SKETCHUP_HOST_BEHAVIOR.md).
  def test_a_package_walks_only_its_listed_files_and_remembers_the_rest
    root = foundation_tree("core/a.rb", "core/nested/b.rb", "core/left_behind.rb", "shell/c.rb")
    record("ruby_files" => %w[core/a.rb core/nested/b.rb shell/c.rb extension.rb])

    walked = BuildIdentity.foundation_files(root, %w[core shell])

    assert_equal %w[core/a.rb core/nested/b.rb shell/c.rb].map { |name| File.join(root, name) }, walked
    assert_equal ["core/left_behind.rb"], BuildIdentity.leftover_files
    assert_equal "0123456789ab", BuildIdentity.build
  end

  def test_a_source_checkout_walks_every_file
    root = foundation_tree("core/a.rb", "core/left_behind.rb")

    assert_equal %w[core/a.rb core/left_behind.rb].map { |name| File.join(root, name) },
                 BuildIdentity.foundation_files(root, %w[core])
    assert_empty BuildIdentity.leftover_files
  end

  # Nothing is skipped on the word of a record that does not list its files; the build reads unavailable.
  def test_a_record_without_a_file_list_walks_every_file_and_is_unavailable
    root = foundation_tree("core/a.rb", "core/left_behind.rb")
    [{}, { "ruby_files" => [] }, { "ruby_files" => "core/a.rb" }, { "ruby_files" => ["core/a.rb", 7] },
     { "ruby_files" => ["core/a.rb"] }, { "ruby_files" => ["extension.rb", "core/a.rb", 7] },
     { "ruby_files" => %w[extension.rb core/a.rb core/notes.txt] }].each do |list|
      BuildIdentity.reset_for_test
      BuildIdentity.record_path = File.join(@directory, "build.json")
      record(list)

      assert_equal 2, BuildIdentity.foundation_files(root, %w[core]).length, list.inspect
      assert_empty BuildIdentity.leftover_files
      assert_equal ["unavailable", "a1b2c3d4e5f6"], [BuildIdentity.build, BuildIdentity.commit], list.inspect
    end
  end

  private

  def record(fields)
    File.write(File.join(@directory, "build.json"),
               JSON.generate({ "build" => "0123456789ab", "commit" => "a1b2c3d4e5f6" }.merge(fields)))
  end

  def foundation_tree(*names)
    root = File.join(@directory, "ph_composer")
    names.each do |name|
      FileUtils.mkdir_p(File.dirname(File.join(root, name)))
      File.write(File.join(root, name), "# #{name}\n")
    end
    root
  end
end
