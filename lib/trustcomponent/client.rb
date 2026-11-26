require 'base64'
require 'json'
require 'logger'
require 'uri'

module TrustComponent
  # Entry point of the SDK. <tt>TrustComponent::Client.new('ak_…')</tt> is all most integrations need; keyword
  # arguments change host, timeout, proxy, retries and the rest.
  class Client
    attr_reader :captcha, :analytics, :monitoring, :tax_validation, :platform

    def initialize(api_key, host: 'https://api.trustcomponent.com', timeout: 10, proxy: nil, max_retries: 2, deprecation_warnings: true,
                   integration: nil, logger: ->(message) { Logger.new($stderr).warn(message) }, faraday_adapter: nil)
      raise ArgumentError, 'api_key must not be empty' if api_key.nil? || api_key.strip.empty?

      uri = URI.parse(host.sub(%r{/+\z}, ''))
      config = Generated::Configuration.new
      config.scheme = uri.scheme
      config.host = uri.port == uri.default_port ? uri.host : "#{uri.host}:#{uri.port}"
      config.base_path = uri.path
      config.ignore_operation_servers = true
      config.timeout = timeout
      config.proxy = proxy if proxy
      config.use(HttpMiddleware, api_key: api_key.strip, user_agent: "trustcomponent-ruby/#{VERSION}", sdk_header: sdk_header(integration),
                                 max_retries: [max_retries, 0].max, deprecation_warnings: deprecation_warnings, logger: logger)
      config.configure_faraday_connection { |conn| conn.adapter(*Array(faraday_adapter)) } if faraday_adapter
      api_client = Generated::ApiClient.new(config)
      api_client.default_headers['User-Agent'] = "trustcomponent-ruby/#{VERSION}"
      @captcha = CaptchaModule.new(api_client)
      @analytics = Generated::AnalyticsModule.new(api_client)
      @monitoring = Generated::MonitoringModule.new(api_client)
      @tax_validation = Generated::TaxValidationModule.new(api_client)
      @platform = Generated::PlatformModule.new(api_client)
    end

    private

    def sdk_header(integration)
      metadata = { sdk: 'ruby', version: VERSION, api: Generated::API_VERSION, runtime: "ruby/#{RUBY_VERSION}", os: RbConfig::CONFIG['host_os'] }
      metadata[:integration] = integration if integration
      Base64.strict_encode64(JSON.generate(metadata))
    end
  end
end
