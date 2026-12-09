Gem::Specification.new do |s|
  s.name        = 'trustcomponent'
  s.version     = (ENV['TC_VERSION'] || '0.0.0.dev').sub(/\Av/, '').sub(/-(alpha|beta|rc|dev)\.(\d+)\z/, '.\1.\2')
  s.summary     = 'Official TrustComponent SDK for Ruby'
  s.description = 'TrustCaptcha, TrustConsent, TrustAnalytics, TrustMonitoring, Trust VAT Checker and the platform API.'
  s.authors     = ['Trustcaptcha GmbH']
  s.email       = 'mail@trustcomponent.com'
  s.homepage    = 'https://docs.trustcomponent.com'
  s.license     = 'MIT'
  s.metadata    = {
    'source_code_uri' => 'https://github.com/trustcomponent/trustcomponent-ruby',
    'documentation_uri' => 'https://docs.trustcomponent.com/api/overview/',
    'changelog_uri' => 'https://docs.trustcomponent.com/api/release-notes/',
  }
  s.required_ruby_version = '>= 2.7'
  s.files       = Dir['lib/**/*.rb'] + ['README.md', 'LICENSE.md'].select { |f| File.exist?(f) }
  s.require_paths = ['lib']
  s.add_runtime_dependency 'faraday', '>= 1.0.1', '< 3.0'
  s.add_development_dependency 'rspec', '~> 3.13'
end
