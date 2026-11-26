# The generated code is declared as `module TrustComponent::Generated`, which needs the outer module first.
module TrustComponent
end

require 'trustcomponent_generated'
require 'trustcomponent_generated/modules'

module TrustComponent
  VERSION = Generated::SDK_VERSION
end

require 'trustcomponent/errors'
require 'trustcomponent/http_middleware'
require 'trustcomponent/captcha'
require 'trustcomponent/client'
