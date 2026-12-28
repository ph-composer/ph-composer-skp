# frozen_string_literal: true

module PhComposer
  # Command results held back until the page has a publication that includes their change. They outlive
  # a discarded build, and a status check for the same request replaces the reply that is waiting for it.
  class PanelCommandResults
    LIMIT = 64

    def initialize
      @waiting = {}
      @delivering = {}.compare_by_identity
    end

    def hold(type, session, payload)
      @waiting[[type, session.id, payload.fetch("request_id")]] = DeepCopy.call(payload)
      @waiting.shift if @waiting.size > LIMIT
    end

    def action_outcome(session, request_id)
      @waiting[["action.result", session.id, request_id]]&.fetch("outcome")
    end

    def waiting?(session)
      @waiting.any? { |(_, id), payload| id == session&.id && !@delivering.key?(payload) }
    end

    def action_waiting?(session)
      @waiting.any? { |(type, id), _payload| type == "action.result" && id == session.id }
    end

    # Only proven no-write results for the revision on screen can share its Model
    # outcomes. Always-read, failed and untracked sections still run before delivery.
    def unchanged_actions?(session)
      !@waiting.empty? && @waiting.all? do |(type, id), payload|
        outcome = payload.fetch("outcome")
        type == "action.result" && id == session.id && outcome["revision"] == session.revision &&
          outcome["effect"] == "none" && %w[completed refused].include?(outcome["status"])
      end
    end

    # The results held now as [type, payload], oldest first. One that is delivered or replaced before its
    # turn is passed over, since a nested publication can deliver it while a script is in flight.
    def each_undelivered
      @waiting.to_a.each do |key, payload|
        yield key.first, payload if @waiting[key].equal?(payload) && !@delivering.key?(payload)
      end
    end

    # Forgets the result once the block has sent it. One whose delivery raises stays for a retry.
    def deliver(type, payload)
      @delivering[payload] = true
      yield
      @waiting.delete_if { |(held, _), waiting| held == type && waiting.equal?(payload) }
    ensure
      @delivering.delete(payload)
    end

    def keep_only(session)
      @waiting.delete_if { |(_, id), _payload| id != session&.id }
    end

    def forget(session)
      @waiting.delete_if { |(_, id), _payload| id == session.id }
    end

    def clear
      @waiting.clear
    end
  end
end
