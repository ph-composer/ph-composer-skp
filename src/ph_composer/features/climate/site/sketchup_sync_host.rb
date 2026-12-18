# frozen_string_literal: true

require "json"
require "securerandom"

module PhComposer
  module Climate
    # Writes PH-Composer's Site location and True North into SketchUp's ShadowInfo and GeoReference
    # dictionary. Because SketchUp does not undo or abort ShadowInfo writes directly, this adapter records
    # a per-session history keyed by a token in an undoable Model dictionary and restores ShadowInfo outside
    # any operation on Undo/Redo (which preserves SketchUp's Redo stack and modified? flag). It never touches
    # GeoReferenceNorthAngle (UTM grid convergence), ModelTranslationX/Y, City, or Country.
    module SketchupSyncHost
      GEOREF_DICT = "GeoReference"
      SYNC_DICT = "ph_composer.climate_sketchup_sync"
      SYNC_KEY = "state"
      SHADOW_KEYS = %w[Latitude Longitude NorthAngle TZOffset].freeze
      GEOREF_KEYS = %w[Latitude Longitude UsesGeoReferencing LocationSource].freeze

      # Per-Model history of applied ShadowInfo snapshots so Undo and Redo restore ShadowInfo cleanly.
      class SessionState
        attr_reader :last_token

        def initialize(session)
          @model = session.model
          @history = {}
          @last_token = SketchupSyncHost.read_sync_token(@model)
        end

        def record(token, before_shadow:, after_shadow:)
          @history[token] = {
            :before => DeepCopy.call(before_shadow),
            :after => DeepCopy.call(after_shadow)
          }
          @last_token = token
        end

        def rollback_failed(token, previous_token)
          @history.delete(token)
          @last_token = previous_token
        end

        def history_changed(direction)
          current_state = SketchupSyncHost.read_sync_state(@model)
          current_token = current_state && current_state["token"]
          return if current_token == @last_token

          target = restore_target(direction, current_state, current_token)
          SketchupSyncHost.write_shadow_values(@model, target) if target
          @last_token = current_token
        rescue StandardError => error
          Diagnostics.exception("climate_sketchup_sync", error)
        end

        private

        def restore_target(direction, current_state, current_token)
          if direction == :undo
            entry = @history[@last_token]
            (entry && entry[:before]) || (current_state && current_state["shadow"])
          else
            (current_state && current_state["shadow"]) ||
              (@history[current_token] && @history[current_token][:after])
          end
        end
      end

      # Proposal scope capturing ShadowInfo, GeoReference and sync token state for rollback verification.
      class Scope
        def path
          [:climate_sketchup_sync]
        end

        def capture(model)
          georef_dict = model.attribute_dictionary(GEOREF_DICT, false)
          {
            :shadow => SketchupSyncHost.capture_shadow(model, SHADOW_KEYS),
            :georef_present => !georef_dict.nil?,
            :georef => GEOREF_KEYS.each_with_object({}) do |key, out|
              out[key] = georef_dict ? georef_dict[key] : nil
            end,
            :sync_raw => model.get_attribute(SYNC_DICT, SYNC_KEY),
            :georeferenced => SketchupSyncHost.georeferenced?(model)
          }
        end

        def unchanged?(model, before)
          shadow = model.shadow_info || {}
          return false unless shadow_unchanged?(shadow, before.fetch(:shadow))

          georef_dict = model.attribute_dictionary(GEOREF_DICT, false)
          return false if !georef_dict.nil? != before.fetch(:georef_present)

          before.fetch(:georef).each do |key, expected|
            actual = georef_dict ? georef_dict[key] : nil
            return false unless actual == expected
          end
          model.get_attribute(SYNC_DICT, SYNC_KEY) == before.fetch(:sync_raw) &&
            SketchupSyncHost.georeferenced?(model) == before.fetch(:georeferenced)
        end

        private

        def shadow_unchanged?(shadow, expected_values)
          expected_values.all? do |key, expected|
            actual = shadow[key]
            if expected.nil? || actual.nil?
              actual == expected
            elsif key == "NorthAngle"
              SketchupSyncPure.angle_close?(actual, expected)
            elsif key == "TZOffset"
              SketchupSyncPure.close?(actual, expected, SketchupSyncPure::TZ_TOLERANCE_H)
            else
              SketchupSyncPure.close?(actual, expected, SketchupSyncPure::COORD_TOLERANCE_DEG)
            end
          end
        end
      end

      # Proposal step that writes GeoReference, sync token and ShadowInfo, rolling back ShadowInfo on error.
      class Step
        def initialize(session:, shadow_writes:, georef_writes:)
          @session = session
          @shadow_writes = DeepCopy.frozen(shadow_writes)
          @georef_writes = DeepCopy.frozen(georef_writes)
        end

        def descriptor
          { "step" => "apply_site_to_sketchup", "shadow" => @shadow_writes, "georef" => @georef_writes }
        end

        def affected
          [{ "kind" => "climate_site", "id" => FEATURE_ID, "change" => "sketchup_synced" }]
        end

        def apply(model, _slots)
          before_shadow = SketchupSyncHost.capture_shadow(model, @shadow_writes.keys)
          state = SketchupSyncHost.state(@session)
          previous_token = state.last_token
          token = SecureRandom.uuid
          payload = JSON.generate("token" => token, "shadow" => @shadow_writes)
          @georef_writes.each { |key, value| model.set_attribute(GEOREF_DICT, key, value) }
          model.set_attribute(SYNC_DICT, SYNC_KEY, payload)
          SketchupSyncHost.write_shadow_values(model, @shadow_writes)
          state.record(token, :before_shadow => before_shadow, :after_shadow => @shadow_writes)
        rescue StandardError
          begin
            SketchupSyncHost.write_shadow_values(model, before_shadow) if before_shadow
          rescue StandardError
            nil
          end
          state.rollback_failed(token, previous_token) if state && token
          raise
        end
      end

      module_function

      def state(session)
        session.feature_state(SYNC_DICT) { SessionState.new(session) }
      end

      def georeferenced?(model)
        model.respond_to?(:georeferenced?) && model.georeferenced? ? true : false
      end

      def capture_shadow(model, keys)
        shadow = model.shadow_info || {}
        keys.each_with_object({}) { |key, out| out[key] = shadow[key] }
      end

      def read_sync_state(model)
        raw = model.get_attribute(SYNC_DICT, SYNC_KEY)
        return nil unless raw.is_a?(String) && !raw.empty?

        parsed = JSON.parse(raw)
        parsed.is_a?(Hash) ? parsed : nil
      rescue JSON::ParserError
        nil
      end

      def read_sync_token(model)
        parsed = read_sync_state(model)
        parsed && parsed["token"]
      end

      def write_shadow_values(model, values)
        shadow = model.shadow_info
        values.each do |key, value|
          if value.nil?
            shadow.delete(key) if shadow.respond_to?(:delete)
          else
            shadow[key] = value
          end
        end
        view = model.respond_to?(:active_view) ? model.active_view : nil
        view.invalidate if view && view.respond_to?(:invalidate)
      end

      def preview(model)
        plan(model).fetch(:result)
      end

      def propose(request, proposal)
        planned = plan(request.model)
        if planned[:changed]
          step = Step.new(:session => request.session,
                          :shadow_writes => planned[:shadow_writes],
                          :georef_writes => planned[:georef_writes])
          proposal.add_step(step, :scopes => Scope.new)
        end
        planned.fetch(:result)
      end

      def plan(model)
        site = Settings.site(model)
        true_north_deg = Settings::TRUE_NORTH.read(model).fetch("true_north_deg")
        shadow = capture_shadow(model, SHADOW_KEYS)
        georef_dict = model.attribute_dictionary(GEOREF_DICT, false)
        georef = GEOREF_KEYS.each_with_object({}) do |key, out|
          out[key] = georef_dict ? georef_dict[key] : nil
        end
        SketchupSyncPure.plan(
          :site => site,
          :true_north_deg => true_north_deg,
          :current_shadow => shadow,
          :current_georef => georef,
          :georeferenced => georeferenced?(model)
        )
      end

      private_class_method :plan
    end
  end
end
