# frozen_string_literal: true

module PhComposer
  # Where files behave differently on Windows, for every module that writes one
  # (context/TECH_STACK.md, "Files on Windows").
  module HostFiles
    # Flags for a new file whose bytes must be the ones given. Without BINARY, Windows writes each line end as CRLF.
    NEW_FILE = File::WRONLY | File::CREAT | File::EXCL | File::BINARY
    # The longest a write waits for another program to let a file go. SketchUp waits with it.
    HELD_SECONDS = 1.0
    PAUSE_SECONDS = 0.02
    # The longest path Windows takes unless both the computer and SketchUp opt in to longer ones.
    WINDOWS_PATH_LENGTH = 259
    DRIVE = %r{\A[A-Za-z]:[\\/]}.freeze
    # A server and a share. `\\?\` and `\\.\` name devices, not shares.
    SHARE = %r{\A[\\/]{2}(?![?.][\\/])[^\\/]+[\\/]+[^\\/]+}.freeze

    module_function

    def windows?
      Sketchup.platform == :platform_win
    end

    # Runs the block, and on Windows runs it again while the file it renames, deletes or opens is refused, for at
    # most `seconds`. Windows refuses these with EACCES while another program has the file open, such as a scanner
    # or a second SketchUp reading it. A refusal for any other reason has the same error, so it waits too, then
    # raises. The block must be safe to repeat after it fails.
    def wait_while_held(seconds = HELD_SECONDS)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      begin
        yield
      rescue Errno::EACCES
        raise if !windows? || Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

        sleep(PAUSE_SECONDS)
        retry
      end
    end

    # Whether `path` names one place on Windows whatever the current drive and folder are: a drive and a separator,
    # or a network share. `C:folder` and `\folder` do not.
    def windows_absolute?(path)
      DRIVE.match?(path) || SHARE.match?(path)
    end
  end
end
