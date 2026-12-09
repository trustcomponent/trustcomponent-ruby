require 'trustcomponent'
require 'faraday'
require 'socket'

RSpec.describe TrustComponent::Client do
  ID = 'cc2e2d5e-d1ef-4a7f-a7bd-dec5b37df47a'.freeze
  TS = '2020-01-01T13:30:05.941Z'.freeze
  RESULT = { captchaId: ID, verificationId: ID, isVerificationPassed: true, score: 0.3, decisionType: 'STANDARD', decisionAction: 'ALLOW',
             isGatewayFailoverActive: false, isRiskScoringEnabled: true, isMinimalDataModeEnabled: false, origin: 'https://example.com', ipAddress: '1.2.3.4',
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
    expect(result.is_verification_passed).to be(true)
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

  it 'sends one idempotency key with every write, the same on every retry, and lets a key of the caller win' do
    created = [201, { 'Content-Type' => 'application/json' }, { validationRequestId: ID, taxIdentifierId: ID, status: 'PENDING',
                                                               input: { countryCode: 'DE', rawValue: 'DE123456789', scheme: 'EU_VAT', normalizedValue: 'DE123456789', customerMetadata: {} } }.to_json]
    keys = []
    tc = client([503, {}, ''], [502, {}, ''], created, created, created, ok)
    allow_any_instance_of(TrustComponent::HttpMiddleware).to receive(:sleep)
    params = TrustComponent::Api::TaxValidationValidationCreateParams.new(country_code: 'DE', raw_value: 'DE123456789')
    [nil, nil, 'order-4711'].each do |key|
      before = requests.size
      tc.tax_validation.validations.create_validation(ID, params, key ? { header_params: { 'Idempotency-Key' => key } } : {})
      keys.concat(requests[before..].map { |env| env.request_headers['Idempotency-Key'] })
    end
    tc.captcha.verifications.get_result(ID)
    keys << requests.last.request_headers['Idempotency-Key']
    expect(keys[0]).to match(/\A[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/)
    expect(keys[0..2]).to eq([keys[0]] * 3)
    expect(keys[3]).not_to eq(keys[0])
    expect(keys[4]).to eq('order-4711')
    expect(keys[5]).to be_nil
  end

  it 'treats a 429 without Retry-After as final' do
    expect { client([429, {}, ''], ok).captcha.verifications.get_result(ID) }.to raise_error(TrustComponent::RateLimitError)
    expect(requests.size).to eq(1)
  end

  it 'turns problem details into typed errors with the code of the API' do
    expect { client(problem(404, 'validation_result_not_found')).tax_validation.validation_results.get_validation_result(ID) }
      .to raise_error(TrustComponent::NotFoundError) { |e| expect(e.code).to eq('validation_result_not_found') }
  end

  it 'keeps the further members of the problem body on the error' do
    body = { title: 'Conflict', status: 409, code: 'scan_running', detail: 'A scan is running', instance: '/consent/v1/x', scanId: ID }.to_json
    expect { client([409, { 'Content-Type' => 'application/problem+json' }, body]).tax_validation.validation_results.get_validation_result(ID) }
      .to raise_error(TrustComponent::ConflictError) { |e| expect([e.code, e.extensions]).to eq(['scan_running', { 'scanId' => ID }]) }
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
    expect { tc.platform.projects.get_projects }.to raise_error(TrustComponent::OperationRetiredError)
  end

  it 'reads an enum value this SDK does not know yet as the unknown case' do
    project = { id: ID, name: 'My company', modules: %w[CAPTCHA SOMETHING_NEW], roles: %w[MEMBER SOMETHING_NEW] }
    page = client([200, { 'Content-Type' => 'application/json' }, { content: [project], page: 0, pageSize: 25, totalElements: 1 }.to_json]).platform.projects.get_projects
    expect(page.content[0].modules).to eq([TrustComponent::Api::PlatformProjectModuleEnum::CAPTCHA, TrustComponent::Api::PlatformProjectModuleEnum::UNKNOWN_DEFAULT_OPEN_API])
    expect(page.content[0].roles).to eq([TrustComponent::Api::PlatformProjectRoleEnum::MEMBER, TrustComponent::Api::PlatformProjectRoleEnum::UNKNOWN_DEFAULT_OPEN_API])
  end

  it 'fails when the client is built with an integration that is not name/version' do
    expect { described_class.new('ak_test', integration: 'My Plugin') }.to raise_error(ArgumentError, %r{integration must look like name/version})
    expect { described_class.new('ak_test', integration: 'trustcomponent-wordpress-plugin/1.2.3') }.not_to raise_error
  end

  it 'retries a TLS failure and then raises a connection error with the original as cause' do
    server = TCPServer.new('127.0.0.1', 0)
    accepted = 0
    thread = Thread.new do
      loop do
        socket = server.accept
        accepted += 1
        socket.readpartial(1024)
        socket.write("HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n")
        socket.close
      end
    rescue IOError
      nil
    end
    allow_any_instance_of(TrustComponent::HttpMiddleware).to receive(:sleep)
    tc = described_class.new('ak_test', host: "https://127.0.0.1:#{server.addr[1]}", max_retries: 1)
    expect { tc.captcha.verifications.get_result(ID) }.to raise_error(TrustComponent::ConnectionError) { |e| expect(e.cause).to be_a(Faraday::SSLError) }
    expect(accepted).to eq(2)
  ensure
    server&.close
    thread&.kill
  end

  it 'raises a connection error for an unreachable host' do
    # No test server is ever given port 1 and an unprivileged process cannot take it, so the connection is always refused.
    tc = described_class.new('ak_test', host: 'http://127.0.0.1:1', max_retries: 0)
    expect { tc.captcha.verifications.get_result(ID) }.to raise_error(TrustComponent::ConnectionError) { |e| expect(e.cause).to be_a(Faraday::ConnectionFailed) }
  end

  it 'raises an answer that cannot be read as a connection error and does not retry it' do
    tc = client([200, { 'Content-Type' => 'application/json' }, '<html>proxy login</html>'], ok)
    expect { tc.captcha.verifications.get_result(ID) }.to raise_error(TrustComponent::ConnectionError) { |e| expect(e.cause).not_to be_nil }
    expect(requests.size).to eq(1)
  end
end
