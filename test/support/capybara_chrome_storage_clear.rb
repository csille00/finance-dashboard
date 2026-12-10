# frozen_string_literal: true

# Chrome 158 broke every system test, in teardown rather than in any assertion:
#
#   Selenium::WebDriver::Error::InvalidArgumentError:
#     invalid argument: * is not a valid URL
#     .../capybara-3.40.0/.../chrome_driver.rb:54:in 'reset!'
#     .../actionpack/.../setup_and_teardown.rb:16:in 'after_teardown'
#
# Capybara's Chrome specialization ends `reset!` with an unconditional CDP
# `Storage.clearDataForOrigin` using `origin: "*"`. Chrome 158 validates that
# origin as a URL and rejects the wildcard, so the call raises after the test
# body has already passed -- which is why the whole suite went red at once
# without a line of app code changing.
#
# Capybara fixed this on master (teamcapybara/capybara@chrome_driver.rb,
# `clear_browser_data`) but has not cut a release since 3.40.0 in January 2024,
# so there is no version to upgrade to. This is that fix, backported: capture
# the origin before navigating away, try the wildcard as before, and on the
# Chrome 158 rejection fall back to clearing all cookies plus local storage for
# the one origin the test actually used.
#
# Deleting this file is the whole cleanup once a Capybara release carries the
# fix. Nothing here is specific to this app.
#
# The pieces it reuses -- wait_for_empty_page, unhandled_alert_errors,
# accept_unhandled_reset_alert, storage_types_to_clear, clear_all_storage?,
# uniform_storage_clear?, clear_storage -- are all Capybara 3.40.0's own, used
# by the `reset!` this replaces.

require "addressable/uri"

module CapybaraChromeStorageClear
  def reset!
    # Use the instance variable directly, so resetting does not start a browser
    # merely to reset it.
    return unless @browser

    switch_to_window(window_handles.first)
    window_handles.slice(1..).each { |win| close_window(win) }
    return super if chromedriver_version < 73

    timer = Capybara::Helpers.timer(expire_in: 10)
    begin
      # Before about:blank: afterwards the page has no origin to clear.
      origin = current_origin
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
      # Chrome 158+ rejects the "*" origin. Cookies are not origin-scoped, so
      # they still all go; local storage can only be cleared for the origin the
      # test was on.
      execute_cdp("Network.clearBrowserCookies")
      return unless origin && clear_all_storage?

      execute_cdp("Storage.clearDataForOrigin", origin: origin, storageTypes: "local_storage")
    end

    def current_origin
      origin = Addressable::URI.parse(current_url)&.origin
      origin if origin&.start_with?("http")
    end
end

Capybara::Selenium::Driver::ChromeDriver.prepend CapybaraChromeStorageClear
