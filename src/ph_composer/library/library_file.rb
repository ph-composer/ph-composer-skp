# frozen_string_literal: true

require "json"
require "time"
require_relative "provider"

module PhComposer
  module Library
    # Neutral envelope reader. The adapter supplies an explicit wire schema, independently of its
    # mapping or provider. Unknown fields are omitted; invalid declared values cost their row.
    module LibraryFile
      MAX_BYTES = 32 * 1024 * 1024
      FORMAT = "ph-composer.library"
      # The note codes of a row left out of the catalog; any other note is about a row that is kept.
      LEFT_OUT = %w[library.row_required_invalid library.row_optional_invalid library.unit_invalid
                    library.row_semantic_invalid library.row_label_invalid].freeze

      module_function

      def parse(text, adapters:, max_rows: nil)
        admit(document(text), :adapters => adapters, :max_rows => max_rows)
      end

      # A file of the library format or of a registered one (Declarations::LibraryFileFormat): the first format
      # whose `detect` matches reads the document into an envelope, whose notes join the parsed warnings.
      # `modified_at` is the file's modification time, which a format may give as the envelope's `exported_at`.
      def read(text, adapters:, formats:, modified_at:, max_rows: nil)
        parsed = document(text)
        format = formats.find { |candidate| detected?(candidate, parsed) }
        return admit(parsed, :adapters => adapters, :max_rows => max_rows) unless format

        envelope, notes = translated(format, parsed, modified_at)
        # A row the format left out still counts toward the row limit, as a skipped row of a library file does.
        skipped = notes.select { |note| LEFT_OUT.include?(note["code"]) }
                       .map { |note| note.values_at("kind", "record_id", "index") }.uniq.length
        budget = max_rows && max_rows - skipped
        if budget&.negative?
          raise Error.new("library.catalog_too_many_rows", "The catalog exceeds the 20,000 row aggregate limit.")
        end

        result = admit(envelope, :adapters => adapters, :max_rows => budget)
        Provider.immutable(result.merge("warnings" => notes + result.fetch("warnings"),
                                        "raw_row_count" => result.fetch("raw_row_count") + skipped))
      end

      def document(text)
        if !text.is_a?(String) || text.bytesize > MAX_BYTES
          raise Error.new("library.file_too_large", "A library file exceeds the 32 MiB limit.")
        end

        JSON.parse(text)
      rescue JSON::ParserError, EncodingError
        raise Error.new("library.file_malformed", "The library file is not readable JSON."), :cause => nil
      end

      # A format that raises while detecting does not match.
      def detected?(format, parsed)
        format.detect.call(DeepCopy.call(parsed)) == true
      rescue *CONTRIBUTED_ERRORS
        false
      end

      # [envelope, notes] a format's `read` answers. Its own refusal keeps a library code; any other failure, or
      # an answer of another shape, reads as a file the format cannot read. Notes keep only their declared
      # identities and code (Admission::NOTE_FIELDS).
      def translated(format, parsed, modified_at)
        answer = format.read.call(DeepCopy.call(parsed), :modified_at => modified_at)
        valid = answer.is_a?(Hash) && answer["envelope"].is_a?(Hash) && answer["notes"].is_a?(Array) &&
                Provider.json_value?(answer)
        raise Error.new("library.format_invalid", "The file could not be read as #{format.label}.") unless valid

        [answer.fetch("envelope"), Admission.notes(answer.fetch("notes"))]
      rescue CodedError => error
        unreadable = !Declarations::LIBRARY_CODE.match?(error.code.to_s)
        raise Error.new(unreadable ? "library.format_invalid" : error.code,
                        unreadable ? "The file could not be read as #{format.label}." : error.message), :cause => nil
      rescue *CONTRIBUTED_ERRORS
        raise Error.new("library.format_invalid", "The file could not be read as #{format.label}."), :cause => nil
      end

      # The envelope checks of a parsed library document, each kind's rows normalized by its adapter's wire schema.
      def admit(envelope, adapters:, max_rows: nil)
        validate_envelope!(envelope)
        library = envelope.fetch("library")
        count = envelope.fetch("kinds").values.sum { |input| input.is_a?(Array) ? input.length : 0 }
        if max_rows && count > max_rows
          raise Error.new("library.catalog_too_many_rows", "The catalog exceeds the 20,000 row aggregate limit.")
        end

        rows = {}
        warnings = []
        unavailable = []
        envelope.fetch("kinds").each do |kind, input|
          adapter = adapters.call(kind)
          code = kind_problem(envelope, kind, input, adapter)
          if code
            unavailable << note(code, kind, library.fetch("id"))
            next
          end
          normalized, skipped, duplicate = normalize(input, adapter.wire_schema, kind, library, adapter.wire_version)
          rows[kind] = duplicate ? [] : normalized
          warnings.concat(skipped)
          unavailable << note("library.duplicate_record_id", kind, library.fetch("id")) if duplicate
        end
        Provider.immutable("rows" => rows, "warnings" => warnings, "unavailable" => unavailable,
                           "raw_row_count" => count, "library" => library.slice("id", "name"),
                           "exported_at" => envelope.fetch("exported_at"))
      end

      def validate_envelope!(value)
        unless value.is_a?(Hash) && value["format"] == FORMAT
          raise Error.new("library.format_invalid", "The file does not use the PH-Composer library format.")
        end
        unless value["schema_version"] == 1
          raise Error.new("library.schema_unsupported", "The library envelope version is not supported.")
        end

        library = value["library"]
        valid = value["kind_schema_versions"].is_a?(Hash) && value["kinds"].is_a?(Hash) && library.is_a?(Hash) &&
                text?(library["id"]) && text?(library["name"]) && timestamp?(value["exported_at"])
        return if valid

        raise Error.new("library.file_malformed", "The library envelope has a malformed required field.")
      end

      def kind_problem(envelope, kind, input, adapter)
        return "library.kind_unavailable" unless adapter
        return "library.kind_schema_missing" unless envelope.fetch("kind_schema_versions").key?(kind)

        version = envelope.fetch("kind_schema_versions")[kind]
        return "library.kind_schema_unsupported" unless version == adapter.wire_version
        return "library.kind_malformed" unless input.is_a?(Array)

        nil
      end

      def normalize(input, schema, kind, library, version)
        rows = []
        warnings = []
        ids = input.filter_map { |row| row["id"] if row.is_a?(Hash) && text?(row["id"]) }
        duplicate = ids.uniq.length != ids.length
        input.each_with_index do |row, index|
          snapshot, notes = normalize_row(row, schema)
          warnings.concat(notes.map do |code|
            note(code, kind, library.fetch("id")).merge("index" => index)
          end)
          next unless snapshot

          rows << { "library_id" => library.fetch("id"), "library_name" => library.fetch("name"),
                    "record_id" => snapshot.fetch("id"), "wire_schema_version" => version, "snapshot" => snapshot }
        end
        # Identity order only: labels are the adapter's projection, which admission applies and sorts by.
        [rows.sort_by { |row| row.fetch("record_id") }, warnings, duplicate]
      end

      # Shared pure schema admission for file and contributor-provider rows. Returns an allowlisted
      # detached snapshot and code-only warnings; it never maps semantic values or guesses units.
      def normalize_row(row, schema)
        return [nil, ["library.row_required_invalid"]] unless row.is_a?(Hash)

        properties = schema.fetch("properties")
        required = schema.fetch("required", [])
        snapshot = row.slice(*properties.keys)
        missing = required - snapshot.keys
        if missing.any? { |field| properties.fetch(field).key?("x-unit") }
          return [nil, ["library.unit_invalid"]]
        end

        bad_required = required.any? do |field|
          !snapshot.key?(field) || !JsonSchema.validate(snapshot[field], properties.fetch(field)).empty? ||
            (field == "id" && !text?(snapshot[field]))
        end
        return [nil, ["library.row_required_invalid"]] if bad_required

        bad_optional = (snapshot.keys - required).any? do |field|
          !JsonSchema.validate(snapshot[field], properties.fetch(field)).empty?
        end
        return [nil, ["library.row_optional_invalid"]] if bad_optional

        warnings = []
        warnings << "library.row_optional_absent" unless (properties.keys - required - snapshot.keys).empty?
        warnings << "library.row_fields_omitted" unless (row.keys - properties.keys).empty?
        [DeepCopy.call(snapshot), warnings]
      end

      def text?(value)
        value.is_a?(String) && !value.strip.empty?
      end

      def timestamp?(value)
        value.is_a?(String) && /T.*(?:Z|[+-]\d\d:\d\d)\z/.match?(value) && Time.iso8601(value)
      rescue ArgumentError
        false
      end

      def note(code, kind, library_id)
        { "code" => code, "kind" => kind, "library_id" => library_id }
      end
      private_class_method :detected?, :translated, :validate_envelope!, :kind_problem, :normalize, :text?,
                           :timestamp?, :note
    end
  end
end
