# frozen_string_literal: true

require "digest"
require "fileutils"
require "securerandom"
require "tmpdir"

module PhComposer
  module Underlays
    # The drawing files chosen in this session, each kept under a `file_id` with its name, size and SHA-256. Only
    # this module and the import step see a path: a result, the Model, the log and a step's descriptor carry the
    # file's name and checksum, never its folder (context/CONTRACTS.md, "Underlays").
    #
    # An import never reads the chosen file in place. SketchUp keeps the path it read on the definition, with no
    # writer, and its importer writes side files beside it (context/SKETCHUP_HOST_BEHAVIOR.md, "CAD import"), so
    # `stage` copies the bytes into a private temporary folder under a fixed name and checks the copy's SHA-256
    # against the one read at choosing immediately before the importer reads it.
    module Files
      EXTENSIONS = %w[.dxf .dwg].freeze
      # The name the importer reads, with the chosen file's extension.
      STAGED_BASENAME = "underlay"
      FILE_ID_PREFIX = "ulf"

      # One chosen file. `path` never leaves this module and the import step.
      Chosen = Data.define(:file_id, :path, :file_name, :extension, :size_bytes, :sha256) do
        def to_h
          { "file_id" => file_id, "file_name" => file_name, "size_bytes" => size_bytes, "sha256" => sha256 }
        end
      end

      module_function

      # Reads the chosen file's name, size and SHA-256 and keeps it for this session.
      def choose(session, path)
        chosen = describe(path, :file_id => "#{FILE_ID_PREFIX}_#{SecureRandom.alphanumeric(12)}")
        chosen_files(session)[chosen.file_id] = chosen
        chosen
      end

      # The chosen file under `file_id`, its bytes still those read at choosing.
      def fetch!(session, file_id)
        chosen = chosen_files(session)[file_id]
        unless chosen
          raise CodedError.new("underlay.file_changed", "That file is not chosen in this session. Choose it again.")
        end

        check_unchanged!(chosen)
        chosen
      end

      # Copies the chosen bytes into a new private folder under a fixed name, checks the copy against the SHA-256
      # read at choosing, yields the copy's path and removes the folder, the importer's side files with it.
      def stage(chosen)
        Dir.mktmpdir("ph-composer-underlay") do |folder|
          copy = File.join(folder, "#{STAGED_BASENAME}#{chosen.extension}")
          begin
            FileUtils.copy_file(chosen.path, copy)
          rescue SystemCallError, IOError
            raise changed, :cause => nil
          end
          raise changed unless sha256(copy) == chosen.sha256

          yield copy
        end
      end

      # The extension must be .dxf or .dwg, in any case, and the path a readable file.
      def describe(path, file_id:)
        extension = File.extname(path.to_s).downcase
        unless EXTENSIONS.include?(extension)
          raise CodedError.new("underlay.file_unsupported", "Choose a DXF or DWG file.")
        end

        Chosen.new(:file_id => file_id, :path => path, :file_name => File.basename(path), :extension => extension,
                   :size_bytes => File.size(path), :sha256 => sha256(path))
      rescue SystemCallError, IOError
        raise CodedError.new("underlay.import_failed", "The file could not be read."), :cause => nil
      end

      def check_unchanged!(chosen)
        raise changed unless File.file?(chosen.path) && sha256(chosen.path) == chosen.sha256
      rescue SystemCallError, IOError
        raise changed, :cause => nil
      end

      def sha256(path)
        Digest::SHA256.file(path).hexdigest
      end

      def changed
        CodedError.new("underlay.file_changed", "The file changed after it was chosen. Choose it again.")
      end

      def chosen_files(session)
        session.feature_state(:underlays_chosen_files) { {} }
      end
      private_class_method :describe, :check_unchanged!, :changed, :chosen_files
    end
  end
end
