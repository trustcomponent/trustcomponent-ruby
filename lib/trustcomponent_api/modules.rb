
module TrustComponent
  module Api
    class CaptchaModuleBase
      attr_reader :verifications

      def initialize(api_client)
        @verifications = CaptchaVerificationsApi.new(api_client)
      end
    end

    class ConsentModule
      attr_reader :banners, :scans

      def initialize(api_client)
        @banners = ConsentBannersApi.new(api_client)
        @scans = ConsentScansApi.new(api_client)
      end
    end

    class AnalyticsModule
      attr_reader :server_events, :websites

      def initialize(api_client)
        @server_events = AnalyticsServerEventsApi.new(api_client)
        @websites = AnalyticsWebsitesApi.new(api_client)
      end
    end

    class MonitoringModule
      attr_reader :monitors

      def initialize(api_client)
        @monitors = MonitoringMonitorsApi.new(api_client)
      end
    end

    class TaxValidationModule
      attr_reader :validations, :schedules, :validation_results

      def initialize(api_client)
        @validations = TaxValidationValidationsApi.new(api_client)
        @schedules = TaxValidationSchedulesApi.new(api_client)
        @validation_results = TaxValidationValidationResultsApi.new(api_client)
      end
    end

    class PlatformModule
      attr_reader :projects, :events

      def initialize(api_client)
        @projects = PlatformProjectsApi.new(api_client)
        @events = PlatformEventsApi.new(api_client)
      end
    end

    SDK_VERSION = '1.1.0-beta.0'
    API_VERSION = '1.1.0-beta.0'
  end
end
