# frozen_string_literal: true
# rbs_inline: enabled

require "json"

module PhComposer
  module Records
    # Model-level persistence: one attribute dictionary per record kind, one JSON string per record id.
    # Reads never create a dictionary, so a read cannot mark the Model modified. The registry adds the
    # dictionary to Dictionaries when the kind is published, not when it is declared.
    class DictionaryStore
      attr_reader :dictionary #: String

      # @rbs (String kind_id) -> void
      def initialize(kind_id)
        @dictionary = "#{DICTIONARY_PREFIX}.records.#{kind_id}"
      end

      # The stored record as parsed JSON, or nil when absent. Raises JSON::ParserError when the stored
      # text is not JSON; the engine reports that record as unreadable.
      #
      # @rbs (Sketchup::Entity | Sketchup::Model model, String id) -> Hash[String, untyped]?
      def read(model, id)
        text = model.attribute_dictionary(@dictionary)&.[](id)
        text.nil? ? nil : JSON.parse(text)
      end

      # @rbs (Sketchup::Entity | Sketchup::Model model) -> Array[String]
      def ids(model)
        dictionary = model.attribute_dictionary(@dictionary)
        return [] unless dictionary

        ids = [] #: Array[String]
        dictionary.each { |key, _text| ids << key.to_s }
        ids.sort
      end

      # @rbs (Sketchup::Entity | Sketchup::Model model, Hash[String, untyped] record) -> untyped
      def write(model, record)
        dict = model.attribute_dictionary(@dictionary, true)
        raise InternalError, "Could not open attribute dictionary #{@dictionary}." unless dict

        dict[record.fetch("id")] = CanonicalJson.generate(record)
      end

      # @rbs (Sketchup::Entity | Sketchup::Model model, String id) -> untyped
      def delete(model, id)
        dictionary = model.attribute_dictionary(@dictionary)
        return nil unless dictionary

        dictionary.delete_key(id)
      end
    end
  end
end
