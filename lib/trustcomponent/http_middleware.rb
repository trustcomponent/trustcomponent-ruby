require 'faraday'
require 'securerandom'
require 'set'
require 'time'

module TrustComponent
  # The single HTTP path of the SDK: retries what the API reserves for retries (429 with Retry-After, 502/503/504,
  # no response at all), warns once per deprecated operation and turns every other non-2xx answer into a typed
  # TrustComponent::Error before the generated code sees it. Every write carries an Idempotency-Key (the caller's or a
  # new one) that stays the same across the retries, so a retry never acts twice.
  class HttpMiddleware < Faraday::Middleware
    RETRYABLE_STATUS = [502, 503, 504].freeze
    MAX_RETRY_AFTER_SECONDS = 60
    WRITE_METHODS = %i[post put patch delete].freeze
    UUID = /[0-9a-f]{8}-[0-9a-f-]{27}/i.freeze
    @warned = Set.new
    @lock = Mutex.new

    class << self
      def warn_once?(operation)
        @lock.synchronize { @warned.add?(operation) ? true : false }
      end
    end

    def initialize(app, options = {})
      super(app)
      @options = options
    end

    def call(env)
      env.request_headers['Authorization'] = "Bearer #{@options[:api_key]}"
      env.request_headers['User-Agent'] = @options[:user_agent]
      env.request_headers['TrustComponent-Sdk'] = @options[:sdk_header]
      if WRITE_METHODS.include?(env.method) && env.request_headers['Idempotency-Key'].to_s.empty?
        env.request_headers['Idempotency-Key'] = SecureRandom.uuid
      end
      body = env.body
      attempt = 0
      loop do
        env.body = body
        response = begin
          @app.call(env)
        rescue Faraday::ConnectionFailed, Faraday::TimeoutError, Faraday::SSLError => e
          raise ConnectionError.new("TrustComponent API not reachable: #{e.message}") if attempt >= @options[:max_retries]

          sleep(backoff(attempt))
          attempt += 1
          next
        end
        warn_if_deprecated(env, response)
        return response if response.status >= 200 && response.status < 300

        retry_after = retry_after_seconds(response.headers['Retry-After'])
        retryable = RETRYABLE_STATUS.include?(response.status) || (response.status == 429 && !retry_after.nil?)
        if retryable && attempt < @options[:max_retries] && (retry_after || 0) <= MAX_RETRY_AFTER_SECONDS
          sleep(retry_after || backoff(attempt))
          attempt += 1
          next
        end
        raise Error.of(response.status, response.body.to_s, retry_after)
      end
    end

    private

    def backoff(attempt)
      [0.5 * (2**attempt), 8.0].min + rand * 0.25
    end

    def retry_after_seconds(value)
      return nil if value.nil?
      return [value.strip.to_i, 0].max if value.strip.match?(/\A\d+\z/)

      [(Time.httpdate(value) - Time.now).to_i, 0].max
    rescue ArgumentError
      nil
    end

    def warn_if_deprecated(env, response)
      return unless @options[:deprecation_warnings] && response.headers['Deprecation']

      operation = "#{env.method.to_s.upcase} #{env.url.path.gsub(UUID, '{id}')}"
      return unless self.class.warn_once?(operation)

      sunset = response.headers['Sunset']
      @options[:logger].call("TrustComponent: #{operation} is deprecated#{sunset ? " and will be switched off on #{sunset}" : ''}. Update the TrustComponent SDK.")
    end
  end
end
