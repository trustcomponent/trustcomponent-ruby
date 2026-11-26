require 'base64'
require 'json'

module TrustComponent
  VerificationToken = Struct.new(:verification_id, :client_failover)

  class CaptchaModule < Generated::CaptchaModuleBase
    # Returns the result of the verification behind a widget token, the one call a form handler needs.
    # When the widget could not reach TrustCaptcha (+clientFailover+ in the token), the public gateway decides whether the visitor may pass.
    def get_verification_result(verification_token)
      token = self.class.parse_verification_token(verification_token)
      verifications.get_result(token.verification_id, token.client_failover ? { client_failover: true } : {})
    end

    def self.parse_verification_token(verification_token)
      token = JSON.parse(Base64.strict_decode64(verification_token.to_s.strip))
      raise ArgumentError unless token.is_a?(Hash) && token['verificationId'].is_a?(String) && !token['verificationId'].empty?

      VerificationToken.new(token['verificationId'], token['clientFailover'] == true)
    rescue ArgumentError, JSON::ParserError
      raise VerificationTokenInvalidError.new('The verification token is not a TrustCaptcha token', code: 'verification_token_invalid')
    end
  end
end
