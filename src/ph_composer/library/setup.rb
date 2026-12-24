# frozen_string_literal: true

require "json"
require_relative "file_provider"

module PhComposer
  module Library
    # Per-machine native setup. Configuration paths cross only this store and the private provider
    # constructor. Every projection for a public client omits them.
    module Setup
      UNREADABLE = "This machine's library setup cannot be read. Reset it in the Libraries dialog before " \
                   "changing libraries; its libraries must be added again."
      SECTION = "ph_composer.library"
      KEY = "file_providers"
      MAX_STORED_BYTES = 256 * 1024

      module_function

      # The configured libraries. An unreadable stored setup reads as none, so every library read
      # keeps working; `state` tells the two apart and `save` refuses to overwrite it.
      def load
        stored.first
      end

      # "readable" (including nothing stored yet) or "unreadable".
      def state
        stored.last
      end

      def save(rows)
        valid_configurations!(rows)
        previous, previous_state = stored
        if previous_state == "unreadable"
          raise Error.new("library.setup_unreadable", UNREADABLE)
        end

        replace(previous, rows)
      end

      # Replaces an unreadable stored setup with an empty one. A readable setup is left as it is: its
      # libraries are removed one at a time.
      def reset
        state == "unreadable" ? replace([], []) : providers
      end

      def add_file(id:, label:, path:)
        rows = load.reject { |row| row.fetch("id") == id }
        save(rows + [{ "id" => id, "label" => label, "path" => path }])
      end

      # Points the configured library `id` at `path`, keeping its id and label.
      def replace_path(id, path)
        rows = load.map { |row| row.fetch("id") == id ? row.merge("path" => path) : row }
        save(rows)
      end

      def remove(id)
        save(load.reject { |row| row.fetch("id") == id })
      end

      def providers
        Provider.immutable(load.map { |row|
                             row.slice("id", "label").merge("provider_kind" => FileProvider::PROVIDER_KIND)
                           })
      end

      def file_providers(kinds:, adapters:, formats: [])
        load.map do |configuration|
          FileProvider.new(:id => configuration.fetch("id"), :label => configuration.fetch("label"),
                           :path => configuration.fetch("path"), :kinds => kinds, :adapters => adapters,
                           :formats => formats, :replaceable => single_file?(configuration.fetch("path")))
        end
      end

      # Whether a configured path is a file rather than a folder, asked of the disk once until the setup changes: the
      # panel reads the libraries with every snapshot, and one may be on a slow or missing network drive.
      def single_file?(path)
        @single_files ||= {}
        @single_files.fetch(path) { @single_files[path] = !File.directory?(path) }
      end
      private_class_method :single_file?

      def provider(id, kinds:, adapters:, formats: [])
        configuration = load.find { |row| row.fetch("id") == id }
        unless configuration
          raise Error.new("library.provider_unavailable", "The configured library provider is unavailable.")
        end

        FileProvider.new(:id => configuration.fetch("id"), :label => configuration.fetch("label"),
                         :path => configuration.fetch("path"), :kinds => kinds, :adapters => adapters,
                         :formats => formats)
      end

      def stored
        raw = Sketchup.read_default(SECTION, KEY, nil)
        return [[], "readable"] if raw.nil?
        return [[], "unreadable"] unless raw.is_a?(String) && raw.bytesize <= MAX_STORED_BYTES * 2

        rows = JSON.parse(raw.unpack1("m0"))
        valid_configurations!(rows)
        [Provider.immutable(rows), "readable"]
      rescue Error, JSON::ParserError, ArgumentError, EncodingError
        [[], "unreadable"]
      rescue SystemCallError, IOError
        raise Error.new("library.setup_unavailable", "Provider setup could not be read."), :cause => nil
      end
      private_class_method :stored

      def replace(previous, rows)
        @single_files = nil
        text = JSON.generate(rows.map { |row| row.slice("id", "label", "path") })
        if text.bytesize > MAX_STORED_BYTES
          raise Error.new("library.setup_too_large", "The provider setup exceeds its storage limit.")
        end
        unless Sketchup.write_default(SECTION, KEY, [text].pack("m0"))
          raise Error.new("library.setup_unavailable", "Provider setup could not be saved.")
        end

        changed_ids = (previous + rows).map { |row| row.fetch("id") }.uniq.select do |id|
          previous.find { |row| row.fetch("id") == id } != rows.find { |row| row.fetch("id") == id }
        end
        Sessions.all.each do |session|
          changed_ids.each { |id| State.for(session).remove(id) }
        end
        providers
      rescue SystemCallError, IOError
        raise Error.new("library.setup_unavailable", "Provider setup could not be saved."), :cause => nil
      end
      private_class_method :replace

      def valid_configurations!(rows)
        valid = rows.is_a?(Array) && rows.all? do |row|
          row.is_a?(Hash) && %w[id label path].all? { |key| row[key].is_a?(String) && !row[key].strip.empty? } &&
            /\A[a-zA-Z0-9_.-]+\z/.match?(row.fetch("id")) && (row.keys - %w[id label path]).empty?
        end
        ids = valid ? rows.map { |row| row.fetch("id") } : []
        return if valid && ids.uniq.length == ids.length

        raise Error.new("library.setup_invalid", "The provider setup is invalid.")
      end
      private_class_method :valid_configurations!
    end
  end
end
