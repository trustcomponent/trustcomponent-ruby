require 'json'

module TrustComponent
  # Every error the SDK raises. +status+ is the HTTP status (0 when no response arrived), +code+ the stable reason of the API,
  # +extensions+ the further members of the problem body, e.g. +scanId+ on +409 scan_running+ (keys as in the JSON).
  class Error < StandardError
    STANDARD_PROBLEM_MEMBERS = %w[type title status detail instance code].freeze

    attr_reader :status, :code, :detail, :retry_after_seconds, :extensions

    def initialize(message, status: 0, code: nil, detail: nil, retry_after_seconds: nil, extensions: {})
      super(message)
      @status = status
      @code = code
      @detail = detail
      @retry_after_seconds = retry_after_seconds
      @extensions = extensions.freeze
    end

    def self.of(status, body, retry_after_seconds)
      problem = begin
        body.nil? || body.empty? ? {} : JSON.parse(body)
      rescue JSON::ParserError
        {}
      end
      problem = {} unless problem.is_a?(Hash)
      code = problem['code'].is_a?(String) ? problem['code'] : nil
      detail = problem['detail'].is_a?(String) ? problem['detail'] : nil
      extensions = problem.reject { |name, _| STANDARD_PROBLEM_MEMBERS.include?(name) }
      message = status == 407 ? 'The proxy answered 407 Proxy Authentication Required: check the proxy credentials' : "TrustComponent API answered #{status}#{code ? " (#{code})" : ''}#{detail ? ": #{detail}" : ''}"
      return OperationRetiredError.new("#{message}. Update the TrustComponent SDK.", status: status, code: code, detail: detail, extensions: extensions) if status == 410 && code == 'operation_retired'

      klass = case status
              when 400, 422 then InvalidRequestError
              when 401 then AuthenticationError
              when 402 then PaymentRequiredError
              when 403 then PermissionError
              when 404 then NotFoundError
              when 409, 412 then ConflictError
              when 423 then LockedError
              when 410 then GoneError
              when 429 then RateLimitError
              else status >= 500 ? ServerError : Error
              end
      klass.new(message, status: status, code: code, detail: detail, retry_after_seconds: retry_after_seconds, extensions: extensions)
    end
  end

  class InvalidRequestError < Error; end
  class AuthenticationError < Error; end
  class PermissionError < Error; end
  class PaymentRequiredError < Error; end
  class LockedError < Error; end
  class NotFoundError < Error; end
  class ConflictError < Error; end
  class GoneError < Error; end
  class RateLimitError < Error; end
  class ServerError < Error; end
  # The operation was switched off after its sunset. A newer SDK calls its successor.
  class OperationRetiredError < Error; end
  # No usable response arrived: timeout, DNS, connection refused, TLS failure, or an answer that is not one of the API
  # (e.g. the page of a proxy). The original error is the +cause+.
  class ConnectionError < Error; end
  # The string is not a token of the TrustCaptcha widget.
  class VerificationTokenInvalidError < Error; end
end
