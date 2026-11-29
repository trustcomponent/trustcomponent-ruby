# The API code is declared as `module TrustComponent::Api`, which needs the outer module first.
module TrustComponent
end

require 'trustcomponent_api'
require 'trustcomponent_api/modules'

module TrustComponent
  VERSION = Api::SDK_VERSION
end

require 'trustcomponent/errors'
require 'trustcomponent/http_middleware'
require 'trustcomponent/captcha'
require 'trustcomponent/client'
