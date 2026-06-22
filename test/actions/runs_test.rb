# frozen_string_literal: true

require_relative "action_test_helper"
require "async"

class RunsActionTest < Minitest::Test
  include ActionTestHelper

  def setup
    setup_db
    OmniAuth.config.test_mode = true
    @owner   = Factory[:user, github_uid: "owner-uid", username: "owner"]
    @other   = Factory[:user, github_uid: "other-uid", username: "other"]
    @runs_repo = Architect::App["repos.runs_repo"]
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
  end

  # --- POST /runs ---

  def test_create_anon_returns_401
    status, _, body = post("/runs")
    assert_equal 401, status
    data = parse_json(body)
    assert data.key?("error")
  end

  def test_create_signed_in_returns_201_with_pending_json
    sign_in(@owner)
    status, headers, body = post("/runs")
    assert_equal 201, status
    assert_equal "application/json; charset=utf-8", headers["content-type"]
    data = parse_json(body)
    assert data.key?("id"),             "response must include id"
    assert_equal "pending", data["status"], "status must be pending"
  end

  def test_create_persists_run_with_correct_user_and_status
    sign_in(@owner)
    _, _, body = post("/runs")
    data = parse_json(body)
    run = @runs_repo.by_pk(data["id"])
    refute_nil run, "run must be persisted"
    assert_equal @owner.id, run.user_id, "run user_id must match owner"
    assert_equal :pending, run.status,   "run status must be :pending (0)"
  end

  # --- POST /runs/:id/ingest ---

  def test_ingest_missing_run_returns_404
    status, _, _ = post("/runs/99999/ingest")
    assert_equal 404, status
  end

  def test_ingest_anon_returns_401
    run = Factory[:run, user_id: @owner.id, status: 0]
    status, _, body = post("/runs/#{run.id}/ingest")
    assert_equal 401, status
    data = parse_json(body)
    assert data.key?("error")
  end

  def test_ingest_non_owner_returns_403
    run = Factory[:run, user_id: @owner.id, status: 0]
    sign_in(@other)
    status, _, body = post("/runs/#{run.id}/ingest")
    assert_equal 403, status
    data = parse_json(body)
    assert data.key?("error")
  end

  MINIMAL_JSONL = "{\"type\":\"system\",\"subtype\":\"init\",\"cwd\":\"/test\",\"session_id\":\"test\",\"tools\":[],\"model\":\"test\"}\n"
  FIXTURE_JSONL = File.read(File.join(__dir__, "..", "fixtures", "files", "claude_code_stream_text.jsonl"))

  def test_ingest_owner_with_jsonl_body_returns_202_and_events
    sign_in(@owner)
    run = Factory[:run, user_id: @owner.id, status: 0]
    Sync do
      status, headers, body = post_raw("/runs/#{run.id}/ingest", body: FIXTURE_JSONL)
      assert_equal 202, status
      assert_equal "application/json; charset=utf-8", headers["content-type"]
      data = parse_json(body)
      assert_equal run.id, data["id"]
      assert data["events"] > 0, "Expected events > 0"
      assert_equal "complete", data["status"]
    end
  end

  def test_ingest_transitions_run_status_from_pending_to_live
    sign_in(@owner)
    run = Factory[:run, user_id: @owner.id, status: 0]
    post("/runs/#{run.id}/ingest")
    updated = @runs_repo.by_pk(run.id)
    refute_equal :pending, updated.status, "run status must not remain :pending after ingest"
  end

  def test_ingest_with_result_line_transitions_run_to_complete
    sign_in(@owner)
    run = Factory[:run, user_id: @owner.id, status: 0]
    Sync do
      post_raw("/runs/#{run.id}/ingest", body: FIXTURE_JSONL)
    end
    updated = @runs_repo.by_pk(run.id)
    assert_equal :complete, updated.status, "run status must be :complete when fixture contains result line"
  end

  def test_ingest_empty_body_returns_202_live_zero_events
    sign_in(@owner)
    run = Factory[:run, user_id: @owner.id, status: 0]
    status, _, body = post("/runs/#{run.id}/ingest")
    assert_equal 202, status
    data = parse_json(body)
    assert_equal 0, data["events"]
    assert_equal "live", data["status"]
  end

  def test_ingest_minimal_body_streams_run_init_event
    sign_in(@owner)
    run = Factory[:run, user_id: @owner.id, status: 0]
    Sync do
      status, _, body = post_raw("/runs/#{run.id}/ingest", body: MINIMAL_JSONL)
      assert_equal 202, status
      data = parse_json(body)
      assert_equal 1, data["events"]
      assert_equal "live", data["status"]
    end
  end

  # --- GET /runs/:id/stream ---

  def test_stream_missing_run_returns_404
    status, _, _ = get("/runs/99999/stream")
    assert_equal 404, status
  end

  def test_stream_anon_on_private_run_returns_403
    run = Factory[:run, user_id: @owner.id, status: 0, published: false]
    status, _, _ = get("/runs/#{run.id}/stream")
    assert_equal 403, status
  end

  def test_stream_anon_on_published_run_returns_200
    run = Factory[:run, user_id: @owner.id, status: 2, published: true]
    status, headers, body = get("/runs/#{run.id}/stream")
    assert_equal 200, status
    assert_match "text/plain", headers["content-type"]
    assert_match run.id.to_s, body.join
  end

  def test_stream_owner_on_private_run_returns_200
    sign_in(@owner)
    run = Factory[:run, user_id: @owner.id, status: 1, published: false]
    status, headers, _ = get("/runs/#{run.id}/stream")
    assert_equal 200, status
    assert_match "text/plain", headers["content-type"]
  end
end
