# frozen_string_literal: true

require "digest"
require "json"
require "securerandom"

module PhComposer
  module Export
    # Writes the HBJSON and its report as one pair, or leaves the destination as it was. Both files are
    # staged beside the destination and verified, a journal records the plan, then the previous pair
    # (if any) moves aside and the new pair is renamed into place. A run interrupted at any step is
    # rolled back from the journal by the next run to the same destination. `fault` is a test hook
    # called at each named step.
    module ArtifactPair
      class PairError < UserError; end
      # A PairError whose message says what the user can change, so the export shows it as written.
      class DestinationError < PairError; end
      class IncompletePriorPairError < DestinationError; end
      class LongPathError < DestinationError; end
      class UnrecoveredPairError < DestinationError; end

      INCOMPLETE = "Only one destination artifact exists. Move or rename it before replacing the coordinated pair."
      LONG_PATH = "The export folder and file name are too long for Windows by %d characters. Choose a shorter " \
                  "folder or name. The destination was left as it was."
      UNRECOVERED = "The export stopped partway and could not put the destination back yet. Close any program that " \
                    "has the exported files open, then export to the same name: PH-Composer first restores what was " \
                    "there."

      # `files` is each committed file's SHA-256 and byte size, by "hbjson" and "report", from the bytes the
      # final verification read.
      Result = Struct.new(:hbjson_path, :report_path, :replaced, :files, keyword_init: true)

      class Transaction
        attr_reader :hbjson_path, :report_path

        def initialize(hbjson_path, run_id:, fault: nil)
          @hbjson_path = File.expand_path(hbjson_path.to_s)
          unless @hbjson_path.downcase.end_with?(".hbjson")
            raise PairError, "The export destination must end in .hbjson."
          end

          @report_path = ArtifactPair.report_path(@hbjson_path)
          @directory = File.dirname(@hbjson_path)
          @run_id = run_id.to_s
          raise PairError, "The export run id is missing." if @run_id.empty?

          @fault = fault
          @owned = []
        end

        # Exactly one of the pair exists and no interrupted run's journal could restore the other.
        def incomplete_prior_pair?
          !File.file?(journal_path) && File.exist?(@hbjson_path) != File.exist?(@report_path)
        end

        # `replaces` is the digests (ArtifactPair.digests) of the two files the user agreed to replace, taken when
        # the caller checked them; without it, those of the files there now. A file that no longer matches is kept
        # and the commit undone.
        def commit(hbjson, report_html, replaces: nil)
          @committed = false
          recover
          assert_prior_pair!
          replaces ||= ArtifactPair.digests(@hbjson_path)
          paths = owned_paths
          @owned = paths.values
          prior = File.exist?(@hbjson_path)
          journal = journal_payload(paths, prior)
          write_journal(paths, journal)
          trip(:after_journal)
          write_exclusive(paths.fetch("hbjson_stage"), hbjson)
          trip(:after_hbjson_stage)
          write_exclusive(paths.fetch("report_stage"), report_html)
          trip(:after_report_stage)
          verify_staged!(paths, hbjson, report_html)

          if prior
            set_aside(@hbjson_path, paths.fetch("hbjson_backup"), replaces[0])
            trip(:after_hbjson_backup)
            set_aside(@report_path, paths.fetch("report_backup"), replaces[1])
            trip(:after_report_backup)
          end
          rename(paths.fetch("hbjson_stage"), @hbjson_path)
          trip(:after_hbjson_commit)
          rename(paths.fetch("report_stage"), @report_path)
          trip(:after_report_commit)
          files = verify_final!(hbjson, report_html)
          mark_committed(paths, journal)
          @committed = true
          cleanup_committed(paths)
          result(prior, files)
        rescue StandardError => error
          if @committed
            cleanup_committed(paths) if paths
            return result(prior, files)
          end
          restore_from_journal
          @owned.each { |path| safe_delete(path) }
          raise pair_error(error)
        ensure
          @owned = []
        end

        def recover
          safe_delete(journal_stage_path) unless File.file?(journal_path)
          restore_from_journal
          true
        end

        private

        # The PairError a commit that raised `error` ends on.
        def pair_error(error)
          return error if error.is_a?(PairError)

          excess = path_excess
          return LongPathError.new(format(LONG_PATH, excess)) if error.is_a?(Errno::ENOENT) && excess.positive?

          PairError.new("The coordinated artifact pair could not be committed (#{error.class}: #{error.message}).")
        end

        # How far the longest path this run uses passes what Windows takes; zero or less elsewhere, or when the
        # folder itself is gone. Asked only
        # once a write has failed, since a computer set up for long paths takes them.
        def path_excess
          return 0 unless HostFiles.windows? && File.directory?(@directory)

          (@owned + [@report_path]).map(&:length).max - HostFiles::WINDOWS_PATH_LENGTH
        end

        def owned_paths
          token = @run_id.gsub(/[^A-Za-z0-9_-]/, "_") + "-" + SecureRandom.hex(6)
          hb_name = File.basename(@hbjson_path)
          report_name = File.basename(@report_path)
          {
            "hbjson_stage" => File.join(@directory, ".#{hb_name}.ph-composer-export-#{token}.stage"),
            "report_stage" => File.join(@directory, ".#{report_name}.ph-composer-export-#{token}.stage"),
            "hbjson_backup" => File.join(@directory, ".#{hb_name}.ph-composer-export-#{token}.backup"),
            "report_backup" => File.join(@directory, ".#{report_name}.ph-composer-export-#{token}.backup"),
            "journal" => journal_path,
            "journal_stage" => journal_stage_path
          }
        end

        def journal_path(name = File.basename(@hbjson_path))
          File.join(@directory, ".#{name}.ph-composer-export-commit.json")
        end

        def journal_stage_path
          journal_path + ".stage"
        end

        def journal_payload(paths, prior)
          {
            "schema_version" => 1,
            "state" => "prepared",
            "run_id" => @run_id,
            "prior_pair" => prior,
            "hbjson_final" => File.basename(@hbjson_path),
            "report_final" => File.basename(@report_path),
            "hbjson_stage" => File.basename(paths.fetch("hbjson_stage")),
            "report_stage" => File.basename(paths.fetch("report_stage")),
            "hbjson_backup" => File.basename(paths.fetch("hbjson_backup")),
            "report_backup" => File.basename(paths.fetch("report_backup"))
          }
        end

        def restore_from_journal
          return unless File.file?(journal_path)

          journal = JSON.parse(File.binread(journal_path))
          validate_journal!(journal)
          paths = journal.transform_values do |value|
            value.is_a?(String) && value.start_with?(".") ? File.join(@directory, value) : value
          end
          paths["journal"] = journal_path
          paths["journal_stage"] = journal_stage_path
          # The names the files had, which can differ from the ones asked for now (same_destination?).
          hbjson_final, report_final = journal.values_at("hbjson_final", "report_final")
                                              .map { |name| File.join(@directory, name) }
          hb_backup = paths["hbjson_backup"]
          report_backup = paths["report_backup"]
          if journal["state"] == "committed"
            cleanup_committed(paths)
            return
          end
          if journal["prior_pair"]
            safe_delete(hbjson_final) if File.exist?(hb_backup) && File.exist?(hbjson_final)
            safe_delete(report_final) if File.exist?(report_backup) && File.exist?(report_final)
            rename(hb_backup, hbjson_final) if File.exist?(hb_backup)
            rename(report_backup, report_final) if File.exist?(report_backup)
          else
            safe_delete(hbjson_final)
            safe_delete(report_final)
          end
          # The journal stage too: a run lost while marking the journal committed leaves one beside the
          # prepared journal. The journal goes last, so an interruption here is recovered again.
          %w[hbjson_stage report_stage hbjson_backup report_backup journal_stage].each do |key|
            safe_delete(paths[key])
          end
          safe_delete(journal_path)
        rescue JSON::ParserError, KeyError => error
          raise PairError, "The prior Export commit journal is unreadable (#{error.message})."
        rescue SystemCallError
          # The journal and the backups stay, so the next run to this destination puts the files back.
          raise UnrecoveredPairError, UNRECOVERED
        end

        def validate_journal!(journal)
          raise PairError, "The prior Export commit journal has the wrong schema." unless journal["schema_version"] == 1
          unless %w[prepared committed].include?(journal.fetch("state"))
            raise PairError, "The prior Export commit journal has an invalid state."
          end

          hbjson, report = %w[hbjson_final report_final].map { |key| journal.fetch(key) }
          unless same_destination?(hbjson) && report == ArtifactPair.report_path(hbjson)
            raise PairError, "The prior Export commit journal targets another artifact."
          end

          %w[hbjson_stage report_stage hbjson_backup report_backup].each do |key|
            name = journal.fetch(key)
            unless File.basename(name) == name && name.start_with?(".") && name.include?(".ph-composer-export-")
              raise PairError, "The prior Export commit journal contains an unsafe path."
            end
          end
        end

        # Whether the HBJSON file name a journal records is the one asked for now. macOS and Windows usually take
        # `model` and `MODEL` as one file, and macOS two encodings of one accent, so the file system is asked. It is
        # asked about the journal, since the exported files may not be there.
        def same_destination?(name)
          return true if name == File.basename(@hbjson_path)
          return false unless name.is_a?(String) && !name.include?("\0") && File.basename(name) == name

          one_entry?(journal_path(name), journal_path)
        end

        # Whether two paths in one folder reach one entry of it. A linked file has an entry for each link.
        def one_entry?(first, second)
          File.identical?(first, second) && [first, second].none? { |path| File.symlink?(path) } &&
            File.stat(second).nlink < 2
        end

        def assert_prior_pair!
          return if File.exist?(@hbjson_path) == File.exist?(@report_path)

          raise IncompletePriorPairError, INCOMPLETE
        end

        def write_exclusive(path, content)
          # The final files take the user's ordinary permissions (0666 less the umask), like any saved file.
          File.open(path, HostFiles::NEW_FILE, 0o666) do |file|
            file.write(content)
            file.flush
            file.fsync
          end
        end

        def write_journal(paths, journal)
          write_exclusive(paths.fetch("journal_stage"), JSON.generate(journal))
          rename(paths.fetch("journal_stage"), paths.fetch("journal"))
        end

        def verify_staged!(paths, hbjson, report_html)
          unless File.binread(paths["hbjson_stage"]) == hbjson.b
            raise PairError, "The staged HBJSON does not match the serialized export."
          end
          unless File.binread(paths["report_stage"]) == report_html.b
            raise PairError, "The staged report does not match the rendered export."
          end

          JSON.parse(hbjson)
          unless report_html.include?(@run_id) && report_html.include?(Report::RESULT_ELEMENT_ID)
            raise PairError, "The staged report does not identify the export run."
          end
        rescue JSON::ParserError => error
          raise PairError, "The staged HBJSON is invalid JSON (#{error.message})."
        end

        # Answers each file's SHA-256 and size, from the bytes it compared.
        def result(prior, files)
          Result.new(:hbjson_path => @hbjson_path, :report_path => @report_path, :replaced => prior, :files => files)
        end

        def verify_final!(hbjson, report_html)
          written = { "hbjson" => File.binread(@hbjson_path), "report" => File.binread(@report_path) }
          unless written.fetch("hbjson") == hbjson.b && written.fetch("report") == report_html.b
            raise PairError, "The final artifact pair failed byte verification."
          end

          written.transform_values { |bytes|
            { "sha256" => Digest::SHA256.hexdigest(bytes), "bytes" => bytes.bytesize }
          }
        end

        def mark_committed(paths, journal)
          committed = journal.merge("state" => "committed")
          write_exclusive(paths.fetch("journal_stage"), JSON.generate(committed))
          trip(:after_committed_journal_stage)
          rename(paths.fetch("journal_stage"), paths.fetch("journal"))
        end

        def cleanup_committed(paths)
          safe_delete(paths["hbjson_backup"])
          trip(:after_hbjson_backup_cleanup)
          safe_delete(paths["report_backup"])
          trip(:after_report_backup_cleanup)
          %w[hbjson_stage report_stage journal_stage journal].each do |key|
            safe_delete(paths[key])
          end
        rescue StandardError
          # Both final files were byte-verified and the journal is marked committed. Leave any
          # remaining journal and backups for the next run to clean without rolling back the pair.
          nil
        end

        def safe_delete(path)
          return unless path && File.file?(path)

          HostFiles.wait_while_held { File.delete(path) }
        end

        # Moves a prior file out of the way, only while it is still the one the user agreed to replace: another
        # program can change it before the first try or between two.
        def set_aside(path, backup, digest)
          HostFiles.wait_while_held do
            unless ArtifactPair.digest(path) == digest
              raise PairError, "The destination changed while the export was being written."
            end

            File.rename(path, backup)
          end
        end

        def rename(from, to)
          HostFiles.wait_while_held { File.rename(from, to) }
        end

        def trip(point)
          @fault.call(point) if @fault
        end
      end

      module_function

      # Why a commit to `hbjson_path` would be refused before it writes anything, or nil: a destination
      # without the .hbjson extension, or half a prior pair. A native client checks this before asking to
      # replace, so it never asks a question whose answer the commit refuses. A destination holding an
      # interrupted run's journal is left to the commit, which recovers it first.
      def destination_problem(hbjson_path)
        Transaction.new(hbjson_path, :run_id => "check").incomplete_prior_pair? ? INCOMPLETE : nil
      rescue PairError => error
        error.message
      end

      # What the pair at `hbjson_path` holds now, as export_preflight reports it and a replacement
      # consent names it: one SHA-256 over the HBJSON's and the report's, and each file in `beside` (an
      # exporter's file written with the pair), or nil when none exists.
      def state(hbjson_path, beside: [])
        state_of(digests(hbjson_path, :beside => beside))
      end

      # The state `digests` add up to, so a caller can keep each file's digest from the read it compared.
      def state_of(digests)
        digests.all?(&:empty?) ? nil : Digest::SHA256.hexdigest(digests.join(":"))
      end

      # The digest of the HBJSON, of its report and of each file in `beside`, in that order.
      def digests(hbjson_path, beside: [])
        [hbjson_path, report_path(hbjson_path), *beside].map { |path| HostFiles.wait_while_held { digest(path) } }
      end

      # The SHA-256 of a file's bytes, or "" when there is none. It does not wait for a held file, so a caller that
      # reads it inside its own wait waits once.
      def digest(path)
        File.file?(path) ? Digest::SHA256.file(path).hexdigest : ""
      end

      def report_path(hbjson_path)
        base = hbjson_path.to_s.sub(/\.hbjson\z/i, "")
        base + "-export-report.html"
      end
    end
  end
end
