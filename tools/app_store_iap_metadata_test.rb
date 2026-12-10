# Offline tests for the price and win-back commands of
# tools/app_store_iap_metadata.rb. No network: a stub client answers the GET
# requests and records every write, so "a dry run writes nothing" and "a
# conflict writes nothing" are assertions, not claims.
#
#   ruby tools/app_store_iap_metadata_test.rb
require "minitest/autorun"
require "stringio"
require "tmpdir"
require_relative "app_store_iap_metadata"

TODAY = Date.new(2026, 11, 13)
D_DAY = "2026-11-26"

class StubClient
  attr_reader :writes

  # prices: [[territory, currency, point_id, price, start_date_or_nil, preserved]]
  def initialize(prices:, win_back_offers: [], win_back_prices: {})
    @prices = prices
    @win_back_offers = win_back_offers
    @win_back_prices = win_back_prices
    @writes = []
    @next_id = 0
  end

  # Price points per territory: "<territory>-<price>" ids. Equalizations of
  # the USA 9.99 point give DEU 9.99 and UKR 11.99, as App Store Connect did
  # on 13.11.2026; USA 1.99 gives DEU 1.99 and UKR 2.49.
  POINTS = {
    "USA" => %w[1.99 5.99 8.99 9.99],
    "DEU" => %w[1.99 6.99 9.99],
    "UKR" => %w[2.49 6.99 11.99]
  }.freeze
  EQUALIZATIONS = {
    "USA-9.99" => { "DEU" => "9.99", "UKR" => "11.99" },
    "USA-1.99" => { "DEU" => "1.99", "UKR" => "2.49" }
  }.freeze
  CURRENCIES = { "USA" => "USD", "DEU" => "EUR", "UKR" => "USD" }.freeze

  def get(path)
    case path
    when %r{\A/v1/apps\?}
      { "data" => [{ "id" => "app1" }] }
    else
      raise "unexpected GET #{path}"
    end
  end

  def paged(path)
    case path
    when %r{/subscriptionGroups\?}
      [{ "id" => "group1" }]
    when %r{/subscriptionGroups/group1/subscriptions\?}
      [{ "id" => "sub-monthly", "attributes" => { "productId" => "com.alike.app.pro.monthly" } }]
    when %r{/pricePoints\?}
      territory = URI.decode_www_form(path.split("?", 2).last).to_h.fetch("filter[territory]")
      POINTS.fetch(territory, []).map { |price| { "id" => "#{territory}-#{price}", "attributes" => { "customerPrice" => price } } }
    when %r{/winBackOffers\?}
      @win_back_offers
    when %r{/winBackOffers/([^/]+)/prices\?(.*)}
      offer_id = Regexp.last_match(1)
      # Like the API: relationship ids only when the request includes them.
      linked = URI.decode_www_form(Regexp.last_match(2)).to_h.fetch("include", "").split(",").sort == %w[subscriptionPricePoint territory]
      @win_back_prices.fetch(offer_id, {}).map do |territory, point|
        next { "relationships" => { "territory" => { "links" => {} }, "subscriptionPricePoint" => { "links" => {} } } } unless linked

        { "relationships" => { "territory" => { "data" => { "id" => territory } },
                               "subscriptionPricePoint" => { "data" => { "id" => point } } } }
      end
    else
      raise "unexpected paged #{path}"
    end
  end

  def paged_with_included(path)
    case path
    when %r{/subscriptionPricePoints/([^/]+)/equalizations}
      base = Regexp.last_match(1)
      data = EQUALIZATIONS.fetch(base).map do |territory, price|
        { "id" => "#{territory}-#{price}", "attributes" => { "customerPrice" => price },
          "relationships" => { "territory" => { "data" => { "id" => territory } } } }
      end
      { data: data, included: territories }
    when %r{/subscriptions/sub-monthly/prices}
      data = @prices.each_with_index.map do |(territory, _currency, point, _price, start, preserved), index|
        { "id" => "row#{index}", "attributes" => { "startDate" => start, "preserved" => preserved },
          "relationships" => { "territory" => { "data" => { "id" => territory } },
                               "subscriptionPricePoint" => { "data" => { "id" => point } } } }
      end
      points = @prices.map { |row| { "type" => "subscriptionPricePoints", "id" => row[2], "attributes" => { "customerPrice" => row[3] } } }
      { data: data, included: points + territories }
    else
      raise "unexpected paged_with_included #{path}"
    end
  end

  def post(path, body)
    @writes << [:post, path, body]
    @next_id += 1
    { "data" => { "id" => "new#{@next_id}" } }
  end

  def delete(path)
    @writes << [:delete, path]
    {}
  end

  private

  def territories
    CURRENCIES.map { |id, currency| { "type" => "territories", "id" => id, "attributes" => { "currency" => currency } } }
  end
end

LIVE_PRICES = [
  ["USA", "USD", "USA-5.99", "5.99", nil, false],
  ["DEU", "EUR", "DEU-6.99", "6.99", nil, false],
  ["UKR", "USD", "UKR-6.99", "6.99", nil, false]
].freeze

def experiment_a_options(**extra)
  {
    product: "com.alike.app.pro.monthly", bundle_id: "com.alike.app", base_territory: "USA", base_price: "9.99",
    overrides: [["USA", BigDecimal("8.99")]], start_date: D_DAY, preserve_current_price: true, apply: false
  }.merge(extra)
end

class SchedulePriceTest < Minitest::Test
  def run_schedule(client, **extra)
    io = StringIO.new
    plan = schedule_subscription_price(client, experiment_a_options(**extra), today: TODAY, io: io)
    [plan, io.string]
  end

  def test_dry_run_plans_the_owner_decision_and_writes_nothing
    client = StubClient.new(prices: LIVE_PRICES)
    plan, output = run_schedule(client)

    assert_empty client.writes
    assert_equal %w[create create create], plan.map { |entry| entry[:action] }
    assert_includes output, "USA USD current=5.99 new=8.99 (override) start=2026-11-26 preserveCurrentPrice=true action=create"
    assert_includes output, "DEU EUR current=6.99 new=9.99 start=2026-11-26 preserveCurrentPrice=true action=create"
    assert_includes output, "UKR USD current=6.99 new=11.99 start=2026-11-26 preserveCurrentPrice=true action=create"
    assert_includes output, "summary territories=3 create=3 unchanged=0 conflict=0"
  end

  def test_apply_posts_one_price_per_territory_with_the_documented_fields
    client = StubClient.new(prices: LIVE_PRICES)
    run_schedule(client, apply: true)

    assert_equal 3, client.writes.length
    method, path, body = client.writes.find { |write| write[2].dig(:data, :relationships, :territory, :data, :id) == "USA" }
    assert_equal :post, method
    assert_equal "/v1/subscriptionPrices", path
    assert_equal({ startDate: "2026-11-26", preserveCurrentPrice: true }, body.dig(:data, :attributes))
    assert_equal "USA-8.99", body.dig(:data, :relationships, :subscriptionPricePoint, :data, :id)
    assert_equal "sub-monthly", body.dig(:data, :relationships, :subscription, :data, :id)
  end

  def test_rerun_after_apply_is_unchanged
    scheduled = LIVE_PRICES + [
      ["USA", "USD", "USA-8.99", "8.99", D_DAY, true],
      ["DEU", "EUR", "DEU-9.99", "9.99", D_DAY, true],
      ["UKR", "USD", "UKR-11.99", "11.99", D_DAY, true]
    ]
    client = StubClient.new(prices: scheduled)
    plan, output = run_schedule(client, apply: true)

    assert_empty client.writes
    assert_equal %w[unchanged unchanged unchanged], plan.map { |entry| entry[:action] }
    assert_includes output, "summary territories=3 create=0 unchanged=3 conflict=0"
  end

  def test_a_different_scheduled_change_is_a_conflict_and_nothing_is_written
    scheduled = LIVE_PRICES + [["DEU", "EUR", "DEU-9.99", "9.99", "2026-12-01", true]]
    client = StubClient.new(prices: scheduled)

    error = assert_raises(RuntimeError) { run_schedule(client, apply: true) }
    assert_match(/1 territory conflict\(s\); nothing written.*DEU/, error.message)
    assert_empty client.writes
  end

  def test_a_scheduled_row_with_another_preserved_value_is_unchanged_with_a_warning
    scheduled = LIVE_PRICES + [["USA", "USD", "USA-8.99", "8.99", D_DAY, false]]
    client = StubClient.new(prices: scheduled)
    plan, output = run_schedule(client, apply: true)

    assert_equal "unchanged", plan.find { |entry| entry[:territory] == "USA" }[:action]
    assert_includes output, "live preserved=false, check the preserve choice"
    assert_equal 2, client.writes.length
  end

  def test_a_missing_price_point_names_the_nearest_ones
    client = StubClient.new(prices: LIVE_PRICES)
    error = assert_raises(RuntimeError) { run_schedule(client, overrides: [["USA", BigDecimal("8.49")]]) }
    assert_match(/USA has no price point at 8.49; nearest: 8.99/, error.message)
  end

  def test_an_override_for_a_territory_that_is_not_sold_fails_before_any_write
    client = StubClient.new(prices: LIVE_PRICES)
    error = assert_raises(RuntimeError) do
      run_schedule(client, apply: true, overrides: [["USA", BigDecimal("8.99")], ["XYZ", BigDecimal("1.99")]])
    end
    assert_match(/not sold.*XYZ/, error.message)
    assert_empty client.writes
  end

  def test_start_date_must_be_in_the_future_and_preserve_must_be_chosen
    client = StubClient.new(prices: LIVE_PRICES)
    assert_raises(RuntimeError) { run_schedule(client, start_date: TODAY.iso8601) }
    assert_raises(RuntimeError) { run_schedule(client, preserve_current_price: nil) }
    assert_empty client.writes
  end

  def test_snapshot_then_prices_file_restores_the_old_prices
    Dir.mktmpdir do |dir|
      snapshot = File.join(dir, "monthly.json")
      run_schedule(StubClient.new(prices: LIVE_PRICES), snapshot_path: snapshot)
      saved = JSON.parse(File.read(snapshot))
      assert_equal({ "pricePointId" => "DEU-6.99", "customerPrice" => "6.99", "currency" => "EUR" }, saved.dig("prices", "DEU"))

      after_d = LIVE_PRICES + [
        ["USA", "USD", "USA-8.99", "8.99", "2026-11-26", true],
        ["DEU", "EUR", "DEU-9.99", "9.99", "2026-11-26", true],
        ["UKR", "USD", "UKR-11.99", "11.99", "2026-11-26", true]
      ]
      client = StubClient.new(prices: after_d)
      io = StringIO.new
      options = experiment_a_options(prices_file: snapshot, start_date: "2027-02-12", apply: true)
      schedule_subscription_price(client, options, today: Date.new(2027, 2, 11), io: io)

      assert_includes io.string, "USA USD current=8.99 new=5.99 (file) start=2027-02-12 preserveCurrentPrice=true action=create"
      assert_equal 3, client.writes.length
    end
  end

  def test_cancel_deletes_only_the_rows_scheduled_for_that_date
    scheduled = LIVE_PRICES + [["USA", "USD", "USA-8.99", "8.99", D_DAY, true], ["DEU", "EUR", "DEU-9.99", "9.99", "2026-12-01", true]]
    client = StubClient.new(prices: scheduled)
    io = StringIO.new
    cancel_subscription_price(client, experiment_a_options, today: TODAY, io: io)
    assert_empty client.writes
    assert_includes io.string, "summary delete=1"

    cancel_subscription_price(client, experiment_a_options(apply: true), today: TODAY, io: io)
    assert_equal [[:delete, "/v1/subscriptionPrices/row3"]], client.writes
  end
end

def win_back_options(**extra)
  {
    product: "com.alike.app.pro.monthly", bundle_id: "com.alike.app", base_territory: "USA", base_price: "1.99",
    overrides: [], offer_id: "alike.winback.monthly.1", reference_name: "Win back monthly 1",
    offer_mode: "PAY_AS_YOU_GO", duration: "ONE_MONTH", period_count: 1, paid_months: 1, since_min: 1, since_max: nil,
    wait_months: nil, start_date: D_DAY, end_date: nil, priority: "NORMAL", promotion_intent: "NOT_PROMOTED", apply: false
  }.merge(extra)
end

class WinBackOfferTest < Minitest::Test
  def run_upload(client, **extra)
    io = StringIO.new
    action = upload_win_back_offer(client, win_back_options(**extra), today: TODAY, io: io)
    [action, io.string]
  end

  def test_dry_run_prints_the_prices_and_writes_nothing
    client = StubClient.new(prices: LIVE_PRICES)
    action, output = run_upload(client)

    assert_equal "create", action
    assert_empty client.writes
    assert_includes output, "USA USD offer_price=1.99 (base)"
    assert_includes output, "DEU EUR offer_price=1.99"
    assert_includes output, "UKR USD offer_price=2.49"
    assert_includes output, "summary territories=3 live_offers=0 action=create"
  end

  def test_apply_posts_the_offer_with_inline_prices
    client = StubClient.new(prices: LIVE_PRICES)
    run_upload(client, apply: true)

    assert_equal 1, client.writes.length
    _, path, body = client.writes.first
    assert_equal "/v1/winBackOffers", path
    attributes = body.dig(:data, :attributes)
    assert_equal "alike.winback.monthly.1", attributes[:offerId]
    assert_equal({ minimum: 1 }, attributes[:customerEligibilityTimeSinceLastSubscribedInMonths])
    refute attributes.key?(:endDate)
    refute attributes.key?(:customerEligibilityWaitBetweenOffersInMonths)
    assert_equal 3, body[:included].length
    usa = body[:included].find { |price| price.dig(:relationships, :territory, :data, :id) == "USA" }
    assert_equal "USA-1.99", usa.dig(:relationships, :subscriptionPricePoint, :data, :id)
    assert_equal body.dig(:data, :relationships, :prices, :data).map { |ref| ref[:id] }.sort, body[:included].map { |price| price[:id] }.sort
  end

  def test_same_offer_live_is_unchanged
    live_attributes = {
      "referenceName" => "Win back monthly 1", "offerId" => "alike.winback.monthly.1", "duration" => "ONE_MONTH",
      "offerMode" => "PAY_AS_YOU_GO", "periodCount" => 1, "customerEligibilityPaidSubscriptionDurationInMonths" => 1,
      "customerEligibilityTimeSinceLastSubscribedInMonths" => { "minimum" => 1, "maximum" => nil },
      "startDate" => D_DAY, "priority" => "NORMAL", "promotionIntent" => "NOT_PROMOTED"
    }
    live_prices = { "wb1" => { "USA" => "USA-1.99", "DEU" => "DEU-1.99", "UKR" => "UKR-2.49" } }
    client = StubClient.new(prices: LIVE_PRICES, win_back_offers: [{ "id" => "wb1", "attributes" => live_attributes }],
                            win_back_prices: live_prices)
    action, = run_upload(client, apply: true)

    assert_equal "unchanged", action
    assert_empty client.writes

    error = assert_raises(RuntimeError) { run_upload(client, apply: true, base_price: "9.99") }
    assert_match(/price DEU: "DEU-1.99" -> "DEU-9.99"/, error.message)

    error = assert_raises(RuntimeError) { run_upload(client, apply: true, wait_months: 6) }
    assert_match(/customerEligibilityWaitBetweenOffersInMonths: nil -> 6/, error.message)
    assert_empty client.writes
  end

  def test_an_override_for_a_territory_that_is_not_sold_fails
    client = StubClient.new(prices: LIVE_PRICES.reject { |row| row[0] == "UKR" })
    error = assert_raises(RuntimeError) { run_upload(client, apply: true, overrides: [["UKR", BigDecimal("2.49")]]) }
    assert_match(/not sold.*UKR/, error.message)
    assert_empty client.writes
  end

  def test_same_offer_id_with_other_values_is_a_conflict
    live = { "id" => "wb1", "attributes" => { "offerId" => "alike.winback.monthly.1", "duration" => "TWO_MONTHS" } }
    client = StubClient.new(prices: LIVE_PRICES, win_back_offers: [live])
    error = assert_raises(RuntimeError) { run_upload(client, apply: true) }

    assert_match(/exists with different values; nothing written/, error.message)
    assert_match(/duration: "TWO_MONTHS" -> "ONE_MONTH"/, error.message)
    assert_empty client.writes
  end

  def test_invalid_or_missing_parameters_fail_before_any_request
    client = StubClient.new(prices: LIVE_PRICES)
    assert_raises(RuntimeError) { run_upload(client, duration: "SEVEN_DAYS") }
    assert_raises(RuntimeError) { run_upload(client, paid_months: 30) }
    assert_raises(RuntimeError) { run_upload(client, end_date: "2026-11-27") }
    error = assert_raises(RuntimeError) { run_upload(client, offer_id: nil, since_min: nil) }
    assert_match(/--offer-id, --since-min/, error.message)
    assert_empty client.writes
  end
end

class OptionParsingTest < Minitest::Test
  def test_experiment_a_command_line
    argv = %w[schedule-subscription-price --product com.alike.app.pro.monthly --base-territory USA --base-price 9.99
              --override USA=8.99 --start-date 2026-11-26 --preserve-current-price]
    command, options, = parse_options(argv)

    assert_equal "schedule-subscription-price", command
    assert_equal [["USA", BigDecimal("8.99")]], options[:overrides]
    assert_equal true, options[:preserve_current_price]
    assert_equal false, options[:apply]
  end
end

# App Store Connect as seen by create-lifetime-product. With live: nil the
# product does not exist; with a live hash it exists with that state.
class LifetimeStubClient
  attr_reader :writes, :uploads

  TERRITORIES = %w[DEU UKR USA].freeze

  def initialize(live: nil)
    @live = live
    @writes = []
    @uploads = []
  end

  def get(path)
    case path
    when %r{\A/v1/apps\?} then { "data" => [{ "id" => "app1" }] }
    else raise "unexpected GET #{path}"
    end
  end

  def get_optional(path)
    return nil unless @live

    case path
    when %r{/iapPriceSchedule\z}
      @live[:prices] ? { "data" => { "id" => "sched1" } } : nil
    when %r{/inAppPurchasePriceSchedules/sched1/baseTerritory\z}
      { "data" => { "id" => @live[:base] } }
    when %r{/inAppPurchaseAvailability\z}
      @live[:territories] ? { "data" => { "id" => "avail1", "attributes" => { "availableInNewTerritories" => @live.fetch(:new_territories, true) } } } : nil
    when %r{/appStoreReviewScreenshot\z}
      return nil unless @live.key?(:screenshot_md5)

      { "data" => { "id" => "shot0", "attributes" => { "fileName" => "x.png", "sourceFileChecksum" => @live[:screenshot_md5],
                                                       "assetDeliveryState" => { "state" => @live.fetch(:screenshot_state, "COMPLETE") } } } }
    else raise "unexpected get_optional #{path}"
    end
  end

  def paged(path)
    case path
    when %r{/inAppPurchasesV2\?}
      return [] unless @live

      [{ "id" => "iap1", "attributes" => { "productId" => "com.alike.app.pro.lifetime", "name" => "Alike Pro Lifetime",
                                           "inAppPurchaseType" => "NON_CONSUMABLE", "state" => "MISSING_METADATA",
                                           "familySharable" => @live.fetch(:family, false) } }]
    when %r{\A/v1/territories\?} then TERRITORIES.map { |id| { "id" => id } }
    when %r{/inAppPurchases/iap1/pricePoints\?}
      %w[39.99 49.99].map { |price| { "id" => "USA-#{price}", "attributes" => { "customerPrice" => price } } }
    when %r{/inAppPurchasePricePoints/USA-49.99/equalizations} then [{ "id" => "DEU-49.99" }, { "id" => "UKR-49.99" }]
    when %r{/inAppPurchases/iap1/versions\?}
      return [] unless @live

      @live.fetch(:versions, [{ "id" => "ver1", "attributes" => { "state" => "PREPARE_FOR_SUBMISSION" } }])
    when %r{/inAppPurchaseVersions/ver1/localizations\?}
      @live.fetch(:localizations, []).map { |locale, name, description| { "attributes" => { "locale" => locale, "name" => name, "description" => description } } }
    when %r{/availableTerritories\?} then @live[:territories].map { |id| { "id" => id } }
    else raise "unexpected paged #{path}"
    end
  end

  def paged_with_included(path)
    raise "unexpected paged_with_included #{path}" unless path.include?("/inAppPurchasePriceSchedules/sched1/manualPrices")

    data = @live[:prices].map do |territory, price, start_date, end_date|
      { "attributes" => { "startDate" => start_date, "endDate" => end_date },
        "relationships" => { "territory" => { "data" => { "id" => territory } },
                             "inAppPurchasePricePoint" => { "data" => { "id" => "#{territory}-#{price}" } } } }
    end
    points = @live[:prices].map { |territory, price, *| { "type" => "inAppPurchasePricePoints", "id" => "#{territory}-#{price}", "attributes" => { "customerPrice" => price } } }
    { data: data, included: points }
  end

  def post(path, body)
    @writes << [:post, path, body]
    if path == "/v1/inAppPurchaseAppStoreReviewScreenshots"
      return { "data" => { "id" => "shot1", "attributes" => { "uploadOperations" => [{ "url" => "https://upload" }] } } }
    end

    ids = { "/v2/inAppPurchases" => "iap1", "/v1/inAppPurchaseVersions" => "ver1" }
    { "data" => { "id" => ids.fetch(path, "new") } }
  end

  def patch(path, body)
    @writes << [:patch, path, body]
    {}
  end

  def delete(path)
    @writes << [:delete, path]
    {}
  end

  def upload_operation(operation, bytes)
    raise Errno::ECONNRESET if @live&.fetch(:upload_fails, false)

    @uploads << [operation, bytes.bytesize]
  end
end

LIFETIME_PAYLOAD = {
  "consumables" => [{
    "productID" => "com.alike.app.pro.lifetime", "referenceName" => "Alike Pro Lifetime", "type" => "NonConsumable",
    "localizations" => [
      { "locale" => "en-US", "displayName" => "Alike Pro Lifetime", "description" => "Every Pro tool with one payment." },
      { "locale" => "uk", "displayName" => "Alike Pro назавжди", "description" => "Усі функції Pro за одну оплату." }
    ]
  }]
}.freeze

class CreateLifetimeProductTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @shot = File.join(@dir, "lifetime.png")
    File.binwrite(@shot, "png-bytes")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def options(**extra)
    { bundle_id: "com.alike.app", family_sharing: "no", lifetime_screenshot_path: @shot, apply: false }.merge(extra)
  end

  def run_create(client, payload: LIFETIME_PAYLOAD, **extra)
    io = StringIO.new
    plan = create_lifetime_product(client, payload, options(**extra), io: io)
    [plan, io.string]
  end

  def matching_live(**changes)
    {
      family: false, base: "USA", prices: [%w[USA 49.99]], territories: LifetimeStubClient::TERRITORIES,
      localizations: [["en-US", "Alike Pro Lifetime", "Every Pro tool with one payment."],
                      ["uk", "Alike Pro назавжди", "Усі функції Pro за одну оплату."]],
      screenshot_md5: Digest::MD5.hexdigest("png-bytes")
    }.merge(changes)
  end

  def test_dry_run_plans_every_step_and_writes_nothing
    client = LifetimeStubClient.new
    plan, output = run_create(client)

    assert_empty client.writes
    assert_equal %w[create] * 7, plan.map { |entry| entry[:action] }
    assert_includes output, "mode=dry-run"
    assert_includes output, "NON_CONSUMABLE name=\"Alike Pro Lifetime\" familySharable=false"
    assert_includes output, "USA 49.99 manual, Apple equalization elsewhere (price point resolved after the product exists)"
    assert_includes output, "3 territories, availableInNewTerritories=true"
    assert_includes output, "plan create=7 unchanged=0 conflict=0"
  end

  def test_apply_creates_every_step_with_the_documented_fields
    client = LifetimeStubClient.new
    run_create(client, apply: true, family_sharing: "yes")
    posts = client.writes.select { |write| write.first == :post }.to_h { |_, path, body| [path, body] }

    product = posts.fetch("/v2/inAppPurchases").dig(:data)
    assert_equal({ name: "Alike Pro Lifetime", productId: "com.alike.app.pro.lifetime", inAppPurchaseType: "NON_CONSUMABLE", familySharable: true },
                 product[:attributes])
    assert_equal({ type: "apps", id: "app1" }, product.dig(:relationships, :app, :data))

    version = posts.fetch("/v1/inAppPurchaseVersions").fetch(:data)
    assert_equal({ type: "inAppPurchases", id: "iap1" }, version.dig(:relationships, :inAppPurchase, :data))
    localization_posts = client.writes.select { |_, path| path == "/v2/inAppPurchaseLocalizations" }
    assert_equal %w[en-US uk], localization_posts.map { |_, _, body| body.dig(:data, :attributes, "locale") }
    assert_equal({ type: "inAppPurchaseVersions", id: "ver1" }, localization_posts.first.last.dig(:data, :relationships, "version", :data))
    assert_empty client.writes.select { |_, path| path == "/v1/inAppPurchaseLocalizations" }

    schedule = posts.fetch("/v1/inAppPurchasePriceSchedules")
    assert_equal({ type: "territories", id: "USA" }, schedule.dig(:data, :relationships, :baseTerritory, :data))
    assert_equal "USA-49.99", schedule.dig(:included, 0, :relationships, :inAppPurchasePricePoint, :data, :id)
    assert_equal 1, schedule.fetch(:included).length

    availability = posts.fetch("/v1/inAppPurchaseAvailabilities").fetch(:data)
    assert_equal true, availability.dig(:attributes, :availableInNewTerritories)
    assert_equal %w[DEU UKR USA], availability.dig(:relationships, :availableTerritories, :data).map { |t| t[:id] }

    assert_equal [[{ "url" => "https://upload" }, 9]], client.uploads
    commit = client.writes.find { |write| write.first == :patch }
    assert_equal Digest::MD5.hexdigest("png-bytes"), commit.last.dig(:data, :attributes, :sourceFileChecksum)
  end

  def test_rerun_after_apply_is_unchanged_and_writes_nothing
    client = LifetimeStubClient.new(live: matching_live)
    plan, output = run_create(client, apply: true)

    assert_empty client.writes
    assert_equal %w[unchanged] * 7, plan.map { |entry| entry[:action] }
    assert_includes output, "USA 49.99 manual, Apple equalization elsewhere (2 territories)"
  end

  def test_a_half_finished_product_creates_only_the_missing_steps
    live = matching_live(prices: nil, territories: nil, localizations: [])
    live.delete(:screenshot_md5)
    client = LifetimeStubClient.new(live: live)
    run_create(client, apply: true)

    assert_equal ["/v2/inAppPurchaseLocalizations", "/v2/inAppPurchaseLocalizations", "/v1/inAppPurchasePriceSchedules",
                  "/v1/inAppPurchaseAvailabilities", "/v1/inAppPurchaseAppStoreReviewScreenshots"],
                 client.writes.select { |write| write.first == :post }.map { |write| write[1] }
  end

  def test_live_differences_are_conflicts_and_nothing_is_written
    {
      family: matching_live(family: true),
      price: matching_live(prices: [%w[USA 39.99]]),
      localization: matching_live(localizations: [["en-US", "Lifetime", "Old text."]]),
      availability: matching_live(territories: %w[USA]),
      screenshot: matching_live(screenshot_md5: "other"),
      future_price: matching_live(prices: [["USA", "49.99", "2027-02-01", nil]]),
      ending_price: matching_live(prices: [["USA", "49.99", nil, "2027-02-01"]]),
      extra_locale: matching_live(localizations: matching_live[:localizations] + [["de-DE", "Alike Pro", "Jahresabo mit allen Funktionen."]]),
      approved_version_missing_locale: matching_live(versions: [{ "id" => "ver1", "attributes" => { "state" => "APPROVED" } }],
                                                     localizations: matching_live[:localizations].first(1))
    }.each do |label, live|
      client = LifetimeStubClient.new(live: live)
      error = assert_raises(RuntimeError, label.to_s) { run_create(client, apply: true) }
      assert_match(/conflict\(s\); nothing written/, error.message, label.to_s)
      assert_empty client.writes, label.to_s
    end
  end

  def test_an_unfinished_screenshot_upload_is_deleted_and_uploaded_again
    [matching_live(screenshot_md5: nil, screenshot_state: "AWAITING_UPLOAD"),
     matching_live(screenshot_md5: Digest::MD5.hexdigest("png-bytes"), screenshot_state: "FAILED")].each do |live|
      client = LifetimeStubClient.new(live: live)
      plan, = run_create(client, apply: true)

      assert_equal %w[create], plan.reject { |entry| entry[:action] == "unchanged" }.map { |entry| entry[:action] }
      assert_equal [:delete, "/v1/inAppPurchaseAppStoreReviewScreenshots/shot0"], client.writes.first
      assert_equal "/v1/inAppPurchaseAppStoreReviewScreenshots", client.writes[1][1]
    end
  end

  def test_a_non_api_failure_still_names_the_steps_already_created
    live = matching_live(prices: nil, upload_fails: true)
    live.delete(:screenshot_md5)
    error = assert_raises(RuntimeError) { run_create(LifetimeStubClient.new(live: live), apply: true) }

    assert_match(/review screenshot failed after 1 created \(price schedule\)/, error.message)
    assert_match(/Re-run/, error.message)
  end

  def test_an_extra_live_locale_without_subscription_words_is_kept
    live = matching_live(localizations: matching_live[:localizations] + [["ja", "Alike Pro 永久版", "一度の支払いですべての Pro 機能。"]])
    plan, output = run_create(LifetimeStubClient.new(live: live), apply: true)

    assert_equal "unchanged", plan.find { |entry| entry[:step] == "localization ja" }[:action]
    assert_includes output, "live only, not in Alike.storekit"
  end

  def test_an_existing_draft_version_is_reused_after_the_product_is_created
    client = LifetimeStubClient.new
    def client.paged(path)
      return [{ "id" => "draft9", "attributes" => { "state" => "PREPARE_FOR_SUBMISSION" } }] if path.include?("/versions?") && @writes.any?

      super
    end
    run_create(client, apply: true)

    assert_empty client.writes.select { |_, path| path == "/v1/inAppPurchaseVersions" }
    assert_equal "draft9", client.writes.find { |_, path| path == "/v2/inAppPurchaseLocalizations" }.last.dig(:data, :relationships, "version", :data, :id)
  end

  def test_family_sharing_is_required_and_strict
    client = LifetimeStubClient.new
    error = assert_raises(KeyError, RuntimeError) { create_lifetime_product(client, LIFETIME_PAYLOAD, options.reject { |key, _| key == :family_sharing }, io: StringIO.new) }
    assert_match(/--family-sharing yes\|no is required/, error.message)
    assert_raises(RuntimeError) { run_create(client, family_sharing: "maybe") }
    assert_empty client.writes
  end

  def test_subscription_words_and_a_missing_screenshot_fail_before_any_request
    payload = JSON.parse(JSON.generate(LIFETIME_PAYLOAD))
    payload["consumables"][0]["localizations"][1]["description"] = "Без підписки, одна оплата."
    error = assert_raises(RuntimeError) { run_create(LifetimeStubClient.new, payload: payload) }
    assert_match(/uk uses a subscription word/, error.message)

    error = assert_raises(RuntimeError) { run_create(LifetimeStubClient.new, lifetime_screenshot_path: File.join(@dir, "none.png")) }
    assert_match(/Review screenshot not found/, error.message)
  end

  def test_the_storekit_lifetime_texts_pass_the_subscription_word_check
    storekit = JSON.parse(File.read(File.join(ROOT_DIR, "Alike", "Configuration", "Alike.storekit")))
    lifetime = storekit.fetch("products").find { |product| product.fetch("productID") == LIFETIME_PRODUCT_ID }
    texts = lifetime.fetch("localizations").map { |l| "#{l.fetch("displayName")} #{l.fetch("description")}" }

    assert_equal 18, texts.length
    assert_empty texts.flat_map { |text| subscription_words(text) }
    assert_equal %w[subscri abonament], ["Monthly subscription", "Abonament miesięczny"].flat_map { |text| subscription_words(text) }.map(&:downcase)
  end

  def test_command_line
    command, options, = parse_options(%w[create-lifetime-product --family-sharing no --screenshot /tmp/x.png])

    assert_equal "create-lifetime-product", command
    assert_equal "no", options[:family_sharing]
    assert_equal "/tmp/x.png", options[:lifetime_screenshot_path]
    assert_equal false, options[:apply]
  end
end
