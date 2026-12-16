module CapybaraChromeReset
  def reset!
    return unless @browser
    return super if chromedriver_version < 73

    switch_to_window(window_handles.first)
    window_handles.drop(1).each { |window| close_window(window) }

    timer = Capybara::Helpers.timer(expire_in: 10)
    begin
      origin = Addressable::URI.parse(current_url)&.origin
      clear_storage unless uniform_storage_clear?
      @browser.navigate.to("about:blank")
      wait_for_empty_page(timer)
    rescue *unhandled_alert_errors
      accept_unhandled_reset_alert
      retry
    end

    clear_browser_data(origin)
  end

  private

    def clear_browser_data(origin)
      execute_cdp("Storage.clearDataForOrigin", origin: "*", storageTypes: storage_types_to_clear)
    rescue Selenium::WebDriver::Error::InvalidArgumentError
      execute_cdp("Network.clearBrowserCookies")
      return unless origin&.start_with?("http://", "https://") && clear_all_storage?

      execute_cdp("Storage.clearDataForOrigin", origin: origin, storageTypes: "local_storage")
    end
end

# Chrome 158+ rejects wildcard origins; use upstream's reset fix until Capybara ships it.
# https://github.com/teamcapybara/capybara/commit/0a1a87bbcee0b1380e3aa547cabc062e35946fdb
Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeReset) if Capybara::VERSION == "3.40.0"
