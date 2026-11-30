# frozen_string_literal: true

require "capybara/selenium/driver_specializations/chrome_driver"

# Chrome 158 rejects Storage.clearDataForOrigin with origin "*".
# Capybara 3.40 still sends that wildcard from ChromeDriver#reset!.
# https://github.com/teamcapybara/capybara/issues/2865
module ChromeStorageReset
  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    return unless params[:storageTypes].to_s.include?("local_storage")

    origin = Capybara.current_session.server&.base_url
    super(cmd, { origin: origin, storageTypes: "local_storage" }) if origin.present?
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageReset)
