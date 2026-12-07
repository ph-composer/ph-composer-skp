# frozen_string_literal: true

# Sketchup::Http as measured on 26.1.188 (context/SKETCHUP_HOST_BEHAVIOR.md, "Outbound HTTP"): `start`
# returns at once and the block runs later with the request and its response; there is no timeout;
# `cancel` sets STATUS_CANCELED and runs no block. Nothing is sent: a test answers a started request
# with `respond`, and `Request.instances` lists every request the code under test built.
module Sketchup
  module Http
    GET = "GET"
    POST = "POST"
    STATUS_UNKNOWN = 0
    STATUS_SUCCESS = 1
    STATUS_PENDING = 2
    STATUS_CANCELED = 3
    STATUS_FAILED = 4

    Response = Struct.new(:status_code, :body, :headers, keyword_init: true)

    class Request
      attr_reader :url, :method, :status, :headers
      attr_accessor :body

      class << self
        # The host's `start` returns a Boolean; a test sets this false to model a refused start.
        attr_accessor :start_result

        def instances
          @instances ||= []
        end

        def reset
          @instances = []
          @start_result = true
        end
      end

      def initialize(url, method = GET)
        @url = url
        @method = method
        @headers = {}
        @status = STATUS_UNKNOWN
        self.class.instances << self
      end

      def headers=(value)
        @headers = value
      end

      def start(&block)
        return false if self.class.start_result == false

        @callback = block
        @status = STATUS_PENDING
        true
      end

      def cancel
        @status = STATUS_CANCELED
        true
      end

      def started?
        !@callback.nil?
      end

      # The host's callback for a started request, as a 404 or an unreachable host (status 0) also arrives.
      def respond(status_code, body = "")
        raise "respond to a request that was not started or was cancelled" unless @status == STATUS_PENDING

        @status = (200...300).cover?(status_code) ? STATUS_SUCCESS : STATUS_FAILED
        @callback.call(self, Response.new(:status_code => status_code, :body => body, :headers => {}))
      end
    end
  end
end
