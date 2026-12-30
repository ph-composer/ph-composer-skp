# frozen_string_literal: true

require "minitest/mock"
require_relative "../test_helper"

# The file rules that differ on Windows, on any computer. `windows_host_test.rb` checks the same rules against
# real Windows files.
class HostFilesTest < PhComposerTestCase
  HostFiles = PhComposer::HostFiles

  def test_a_file_another_program_holds_is_tried_again_on_windows_only
    held = lambda do
      tries = 0
      HostFiles.wait_while_held do
        tries += 1
        raise Errno::EACCES if tries < 3
      end
      tries
    end
    Sketchup.platform_value = :platform_win
    assert_equal 3, held.call

    Sketchup.platform_value = :platform_osx
    assert_raises(Errno::EACCES) { held.call }
  end

  def test_the_wait_is_bounded_and_any_other_error_is_raised_at_once
    Sketchup.platform_value = :platform_win
    tries = 0
    assert_raises(Errno::EACCES) do
      HostFiles.wait_while_held(0.05) do
        tries += 1
        raise Errno::EACCES
      end
    end
    assert_includes 2..5, tries

    tries = 0
    assert_raises(Errno::ENOENT) do
      HostFiles.wait_while_held do
        tries += 1
        raise Errno::ENOENT
      end
    end
    assert_equal 1, tries
  end

  def test_an_absolute_windows_path_names_a_drive_and_a_separator_or_a_share
    ["C:\\Work", "c:/Work", "D:/", "\\\\server\\share", "//server.example/share/folder"].each do |path|
      assert HostFiles.windows_absolute?(path), path
    end
    ["", "Work", "C:", "C:Work", "\\Work", "/Work", "%APPDATA%\\Work", "\\\\server", "\\\\?\\C:\\Work",
     "\\\\.\\COM1", " C:\\Work"].each do |path|
      refute HostFiles.windows_absolute?(path), path
    end
  end
end
