# frozen_string_literal: true

require "singleton"

module EndPointBlank
  module Writers
    class ResponseWriter
      include Singleton
      include DelayedWriter
      include Shared

      attr_reader :url

      def initialize
        super()
        @url = EndPointBlank::Configuration.instance.responses_url
        start_threads
      end

      def self.write(status:, headers: {}, body: nil, data: {})
        instance.write(status:, headers:, body:, data:)
      end

      def payload(status:, headers:, body:, data: {})
        request = ::EndPointBlank::Rack::EnvStore.request
        env = ::EndPointBlank::Rack::EnvStore.get
        # The response's own headers (sc-1627). This used to send the
        # request's headers instead, so the response log showed the caller's
        # headers and any credential header reached intake a second time.
        headers = ::EndPointBlank::Rack::Headers.reportable_response(headers)
        version = request ? Commands::VersionFinder.new.find(request) : nil
        route = request ? Commands::RoutePatternFinder.find(request) : nil

        {
            app_name: app_name,
            env: env_name,
            uuid: request_uuid(env),
            status: status,
            headers: headers,
            body: normalize_body(body),
            sent_at: Time.now.utc.iso8601(3),
            route: route,
            method: request&.request_method,
            data: data,
            source_application_environment_id: source_application_environment_id
        }
      end

      def write(status:, headers: {}, body: nil, data: {})
        masked = apply_masking(payload(status:, headers:, body:, data:), :response)
        enqueue(truncate_body(masked))
      end

      private

      # Only after masking: a cut JSON body no longer parses, so a path rule
      # would find nothing to mask in it (sc-1795).
      def truncate_body(payload)
        body = payload[:body] if payload.is_a?(Hash)
        return payload unless body.is_a?(String) && body.length > 1024

        payload.merge(body: "#{body[0...1024]}...")
      end

      def normalize_body(body)
        return nil if body.nil?

        if body.respond_to?(:body) && !body.is_a?(Array)
          body.body
        elsif body.respond_to?(:each)
          result = +""
          body.each { |chunk| result << chunk }
          result
        else
          body.to_s
        end
      end
    end
  end
end
