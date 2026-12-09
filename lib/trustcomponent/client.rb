require 'base64'
require 'json'
require 'logger'
require 'uri'

module TrustComponent
  # Entry point of the SDK. <tt>TrustComponent::Client.new('ak_…')</tt> is all most integrations need; keyword
  # arguments change host, timeout, proxy, retries and the rest.
  class Client
    attr_reader :captcha, :consent, :analytics, :monitoring, :tax_validation, :platform

    def initialize(api_key, host: 'https://api.trustcomponent.com', timeout: 30, proxy: nil, max_retries: 2, deprecation_warnings: true,
                   integration: nil, logger: ->(message) { Logger.new($stderr).warn(message) }, faraday_adapter: nil)
      raise ArgumentError, 'api_key must not be empty' if api_key.nil? || api_key.strip.empty?
      raise ArgumentError, 'integration must look like name/version, e.g. my-plugin/1.2.0' if integration && !integration.match?(%r{\A[a-z0-9][a-z0-9._-]{0,49}/\S{1,32}\z})

      uri = URI.parse(host.sub(%r{/+\z}, ''))
      config = Api::Configuration.new
      config.scheme = uri.scheme
      config.host = uri.port == uri.default_port ? uri.host : "#{uri.host}:#{uri.port}"
      config.base_path = uri.path
      config.ignore_operation_servers = true
      config.timeout = timeout
      config.proxy = proxy if proxy
      config.use(HttpMiddleware, api_key: api_key.strip, user_agent: "trustcomponent-ruby/#{VERSION}", sdk_header: sdk_header(integration),
                                 max_retries: [max_retries, 0].max, deprecation_warnings: deprecation_warnings, logger: logger)
      config.configure_faraday_connection { |conn| conn.adapter(*Array(faraday_adapter)) } if faraday_adapter
      api_client = SdkApiClient.new(config)
      api_client.default_headers['User-Agent'] = "trustcomponent-ruby/#{VERSION}"
      @captcha = CaptchaModule.new(api_client)
      @consent = Api::ConsentModule.new(api_client)
      @analytics = Api::AnalyticsModule.new(api_client)
      @monitoring = Api::MonitoringModule.new(api_client)
      @tax_validation = Api::TaxValidationModule.new(api_client)
      @platform = Api::PlatformModule.new(api_client)
    end

    private

    def sdk_header(integration)
      metadata = { sdk: 'ruby', version: VERSION, api: Api::API_VERSION, runtime: "ruby/#{RUBY_VERSION}", os: RbConfig::CONFIG['host_os'] }
      metadata[:integration] = integration if integration
      Base64.strict_encode64(JSON.generate(metadata))
    end
  end

  # The generated client raises whatever its JSON parser or a model raises on an answer it cannot read.
  class SdkApiClient < Api::ApiClient
    def deserialize(response, return_type)
      super
    rescue Error
      raise
    rescue StandardError => e
      raise ConnectionError, "TrustComponent API answer could not be read: #{e.message}"
    end
  end
end
