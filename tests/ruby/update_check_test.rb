# frozen_string_literal: true

require_relative "../test_helper"

# Check for updates in Help & Diagnostics: nothing is requested until the click, the request is one plain
# GET, and every response gives one of three answers, with "could not check" for anything unexpected.
class UpdateCheckTest < PhComposerTestCase
  SupportDialog = PhComposer::SupportDialog
  UpdateCheck = PhComposer::UpdateCheck
  Request = Sketchup::Http::Request

  def setup
    super
    @directory = Dir.mktmpdir("phc-update-")
    PhComposer::Diagnostics.path_override = File.join(@directory, "ph-composer.log")
    SupportDialog.show
    send_message("support.ready", {})
  end

  def teardown
    FileUtils.remove_entry(@directory)
    super
  end

  def test_opening_the_window_sends_nothing_until_the_click
    assert_empty Request.instances
    assert_empty updates

    send_message("support.check_updates", {})

    request = Request.instances.fetch(0)
    assert_equal ["https://ph-composer.com/latest.json", Sketchup::Http::GET, {}],
                 [request.url, request.method, request.headers]
    assert request.started?
    assert_equal "checking", updates.last["outcome"]
  end

  def test_the_same_version_is_the_newest_build
    check_answering(200, latest(PhComposer::VERSION))

    assert_equal({ "outcome" => "newest", "message" => "You have the newest build, #{PhComposer::VERSION}.",
                   "links" => [] }, updates.last)
  end

  def test_a_newer_version_offers_the_download_and_the_release_notes
    answer = UpdateCheck.answer(200, latest("0.2.0a2"), :installed => "0.2.0a1")

    assert_equal "0.2.0a2 is available. You have 0.2.0a1.", answer.message
    assert_equal %w[download notes], answer.links

    check_answering(200, latest("9.0.0"))
    assert_equal "available", updates.last["outcome"]
    send_message("support.open_update_link", "name" => "download")
    send_message("support.open_update_link", "name" => "notes")
    # The build that was checked, whatever has been published since.
    assert_equal ["https://github.com/ph-composer/ph-composer-skp/releases/download/v9.0.0/ph_composer.rbz",
                  "https://github.com/ph-composer/ph-composer-skp/releases/tag/v9.0.0"], UI.opened_urls
  end

  def test_a_download_is_refused_until_a_check_has_named_a_build
    send_message("support.open_update_link", "name" => "download")
    check_answering(404, "")
    send_message("support.open_update_link", "name" => "notes")
    check_answering(200, latest("9.0.0"))
    send_message("support.check_updates", {})
    send_message("support.open_update_link", "name" => "download")

    assert_equal %w[refused] * 3, messages("support.result").map { |result| result["status"] }
    assert_empty UI.opened_urls
  end

  # The test host is SketchUp 26.0.0. The build is named, so the user knows it exists, and there is no download.
  def test_a_build_that_needs_a_later_sketchup_is_named_and_never_offered
    check_answering(200, latest("9.0.0", "oldest_sketchup" => 2027))

    assert_equal({ "outcome" => "needs_sketchup",
                   "message" => "9.0.0 is available, but it needs SketchUp 2027 or newer. " \
                                "Keep #{PhComposer::VERSION} in this SketchUp.",
                   "links" => [{ "name" => "notes", "label" => "Release notes" }] }, updates.last)
    send_message("support.open_update_link", "name" => "download")
    assert_equal "refused", messages("support.result").last["status"]
    send_message("support.open_update_link", "name" => "notes")
    assert_equal ["https://github.com/ph-composer/ph-composer-skp/releases/tag/v9.0.0"], UI.opened_urls
  end

  def test_a_build_this_sketchup_can_run_is_offered_and_the_newest_stays_the_newest
    assert_equal "available", UpdateCheck.answer(200, latest("9.0.0", "oldest_sketchup" => 2026)).outcome
    assert_equal "newest", UpdateCheck.answer(200, latest(PhComposer::VERSION, "oldest_sketchup" => 2027)).outcome
    Sketchup.version_value = "27.0.300"
    assert_equal "available", UpdateCheck.answer(200, latest("9.0.0", "oldest_sketchup" => 2027)).outcome
  end

  # A file without a usable value is read as it was before the value existed.
  def test_a_missing_or_malformed_oldest_sketchup_changes_nothing
    before = UpdateCheck.answer(200, latest("9.0.0"))
    assert_equal %w[download notes], before.links

    [nil, "2027", 2027.0, 27, 1_000_000, -1, [2027], { "year" => 2027 }, true].each do |value|
      assert_equal before, UpdateCheck.answer(200, latest("9.0.0", "oldest_sketchup" => value)), value.inspect
    end
  end

  def test_an_installed_build_newer_than_the_published_one_reads_as_the_newest
    answer = UpdateCheck.answer(200, latest("0.2.0a1"), :installed => "0.2.0")

    assert_equal ["newest", "You have the newest build, 0.2.0."], [answer.outcome, answer.message]
  end

  def test_any_unexpected_response_could_not_check_and_offers_the_releases_page
    [[404, latest("9.0.0")], [0, ""], [200, "not json"], [200, "[1]"],
     [200, JSON.generate("schema" => 2, "version" => "9.0.0")], [200, JSON.generate("version" => "9.0.0")],
     [200, JSON.generate("schema" => 1, "version" => "9.0")], [200, JSON.generate("schema" => 1, "version" => 9)],
     [200, JSON.generate("schema" => 1, "version" => "9.0.0", "pad" => "x" * UpdateCheck::MAX_BODY_BYTES)],
     [200, JSON.generate("schema" => 1.0, "version" => "9.0.0")],
     [200, "{\"schema\":1,\"version\":\"9.0.0\",\"published\":\"\xFF\"}".b]]
      .each do |status_code, body|
        assert_equal "unavailable", UpdateCheck.answer(status_code, body).outcome, "#{status_code} #{body[0, 40]}"
      end

    check_answering(404, "")
    assert_equal({ "outcome" => "unavailable", "message" => "Could not check. Open the releases page.",
                   "links" => [{ "name" => "releases", "label" => "Open releases page" }] }, updates.last)
    send_message("support.open_update_link", "name" => "releases")
    assert_equal ["https://github.com/ph-composer/ph-composer-skp/releases"], UI.opened_urls
  end

  # The host has no timeout and a cancel runs no callback, so the check answers for itself.
  def test_an_unanswered_request_times_out_cancelled_and_could_not_check
    send_message("support.check_updates", {})
    request = Request.instances.fetch(0)

    UI.run_timer(UI.timer_intervals.key(UpdateCheck::TIMEOUT_SECONDS))

    assert_equal Sketchup::Http::STATUS_CANCELED, request.status
    assert_equal "unavailable", updates.last["outcome"]
    refute UpdateCheck.running?
  end

  # A timer delayed by a busy main thread does not let a late answer through.
  def test_an_answer_after_the_deadline_could_not_check_whichever_callback_runs_first
    clock = 100.0
    UpdateCheck.stub(:now, -> { clock }) do
      send_message("support.check_updates", {})
      clock += UpdateCheck::TIMEOUT_SECONDS + 0.1
      Request.instances.fetch(0).respond(200, latest("9.0.0"))
    end

    assert_equal "unavailable", updates.last["outcome"]
    assert_nil UI.timer_intervals.key(UpdateCheck::TIMEOUT_SECONDS), "the timer went with the answer"
  end

  def test_a_request_the_host_does_not_start_could_not_check_at_once_and_can_be_retried
    Request.start_result = false
    send_message("support.check_updates", {})

    assert_equal %w[unavailable], updates.map { |update| update["outcome"] }
    refute UpdateCheck.running?
    assert_nil UI.timer_intervals.key(UpdateCheck::TIMEOUT_SECONDS)

    Request.start_result = true
    send_message("support.check_updates", {})
    assert_equal "checking", updates.last["outcome"]
  end

  # An answered check leaves no timer behind to cancel the next one.
  def test_a_second_check_after_an_answer_is_a_new_request_with_its_own_timeout
    check_answering(200, latest(PhComposer::VERSION))
    assert_nil UI.timer_intervals.key(UpdateCheck::TIMEOUT_SECONDS)

    send_message("support.check_updates", {})
    send_message("support.check_updates", {})

    assert_equal 2, Request.instances.length, "a click while a check runs starts no second request"
    assert_equal 1, UI.timer_intervals.values.count(UpdateCheck::TIMEOUT_SECONDS)
  end

  def test_closing_the_window_cancels_a_running_check
    send_message("support.check_updates", {})
    request = Request.instances.fetch(0)

    dialog.close

    assert_equal Sketchup::Http::STATUS_CANCELED, request.status
    refute UpdateCheck.running?
    assert_empty UI.timer_intervals.select { |_id, seconds| seconds == UpdateCheck::TIMEOUT_SECONDS }
  end

  def test_a_link_the_window_does_not_offer_is_refused
    send_message("support.open_update_link", "name" => "https://example.com/")

    assert_equal "refused", messages("support.result").last["status"]
    assert_empty UI.opened_urls
  end

  private

  def latest(version, more = {})
    JSON.generate({ "schema" => 1, "version" => version, "published" => "2026-12-07T15:23:18Z" }.merge(more))
  end

  def check_answering(status_code, body)
    send_message("support.check_updates", {})
    Request.instances.last.respond(status_code, body)
  end

  def dialog
    SupportDialog.instance_variable_get(:@dialog)
  end

  def send_message(type, payload)
    dialog.fire(SupportDialog::CALLBACK, JSON.generate("type" => type, "payload" => payload))
  end

  def messages(type)
    dialog.scripts.map { |script| JSON.parse(script[/receive\((.*)\)\z/m, 1]) }
          .select { |message| message["type"] == type }.map { |message| message["payload"] }
  end

  def updates
    messages("support.update")
  end
end
