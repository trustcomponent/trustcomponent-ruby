require 'trustcomponent'
require 'faraday'

RSpec.describe TrustComponent::Client do
  ID = 'cc2e2d5e-d1ef-4a7f-a7bd-dec5b37df47a'.freeze
  TS = '2020-01-01T13:30:05.941Z'.freeze
  RESULT = { captchaId: ID, verificationId: ID, verificationPassed: true, score: 0.3, decisionType: 'STANDARD', decisionAction: 'ALLOW',
             gatewayFailoverActive: false, riskScoringEnabled: true, minimalDataModeEnabled: false, origin: 'https://example.com', ipAddress: '1.2.3.4',
             countryCode: 'DE', deviceFamily: 'Desktop', operatingSystem: 'Linux', browser: 'Firefox', verificationStartedAt: TS, verificationFinishedAt: TS,
             resultExpiresAt: TS, resultFirstFetchedAt: TS, resultLastFetchedAt: TS }.to_json.freeze

  def ok(headers = {}) = [200, { 'Content-Type' => 'application/json' }.merge(headers), RESULT]
  def problem(status, code) = [status, { 'Content-Type' => 'application/problem+json' }, { status: status, code: code, detail: 'detail' }.to_json]
  def token(client_failover) = Base64.strict_encode64({ verificationId: ID, clientFailover: client_failover }.to_json)

  let(:requests) { [] }
  let(:warnings) { [] }

  def client(*answers)
    stubs = Faraday::Adapter::Test::Stubs.new
    handler = lambda do |env|
      requests << env
      answers[[requests.size - 1, answers.size - 1].min]
    end
    %i[get post put patch delete].each { |m| stubs.send(m, /.*/, &handler) }
    described_class.new('ak_test', host: 'http://localhost', integration: 'test-suite/1.0', logger: ->(m) { warnings << m }, faraday_adapter: [:test, stubs])
  end

  it 'sends key, user agent and metadata and decodes the widget token' do
    result = client(ok).captcha.get_verification_result(token(true))
    expect(result.verification_passed).to be(true)
    expect(requests[0].url.path).to eq("/captcha/v3/verifications/#{ID}/results")
    expect(requests[0].url.query).to eq('clientFailover=true')
    expect(requests[0].request_headers['Authorization']).to eq('Bearer ak_test')
    expect(requests[0].request_headers['User-Agent']).to start_with('trustcomponent-ruby/')
    metadata = JSON.parse(Base64.strict_decode64(requests[0].request_headers['TrustComponent-Sdk']))
    expect(metadata).to include('sdk' => 'ruby', 'integration' => 'test-suite/1.0')
  end

  it 'fails on an invalid widget token before any request' do
    tc = client(ok)
    expect { tc.captcha.get_verification_result('not-a-token') }.to raise_error(TrustComponent::VerificationTokenInvalidError)
    expect(requests).to be_empty
  end

  it 'retries 503 and 429 with Retry-After, then succeeds' do
    client([503, {}, ''], [429, { 'Retry-After' => '0' }, ''], ok).captcha.verifications.get_result(ID)
    expect(requests.size).to eq(3)
  end

  it 'treats a 429 without Retry-After as final' do
    expect { client([429, {}, ''], ok).captcha.verifications.get_result(ID) }.to raise_error(TrustComponent::RateLimitError)
    expect(requests.size).to eq(1)
  end

  it 'turns problem details into typed errors with the code of the API' do
    expect { client(problem(404, 'validation_result_not_found')).tax_validation.validation_results.get_validation_result(ID) }
      .to raise_error(TrustComponent::NotFoundError) { |e| expect(e.code).to eq('validation_result_not_found') }
  end

  it 'raises a project locked by TrustComponent as its own error' do
    expect { client(problem(423, 'project_locked')).tax_validation.validation_results.get_validation_result(ID) }
      .to raise_error(TrustComponent::LockedError) { |e| expect(e.code).to eq('project_locked') }
  end

  it 'treats a client failover rejected by the gateway as a conflict' do
    expect { client([412, {}, '{"reason":"CLIENT_FAILOVER_REJECTED"}']).captcha.get_verification_result(token(true)) }.to raise_error(TrustComponent::ConflictError)
  end

  it 'warns once for a deprecated operation and asks for an update for a retired one' do
    deprecated = { 'Deprecation' => '@1799971200', 'Sunset' => 'Thu, 15 Jul 2027 00:00:00 GMT' }
    tc = client(ok(deprecated), ok(deprecated), problem(410, 'operation_retired'))
    2.times { tc.captcha.verifications.get_result(ID) }
    expect(warnings.size).to eq(1)
    expect(warnings[0]).to include('15 Jul 2027')
    expect { tc.platform.events.get_events }.to raise_error(TrustComponent::OperationRetiredError)
  end
end
