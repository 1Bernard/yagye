defmodule YagyeCoreWeb.Controllers.Internal.KybControllerTest do
  use YagyeCoreWeb.ConnCase, async: true

  alias YagyeCore.Compliance
  alias YagyeCore.Fixtures

  @portal_secret "test_portal_service_secret"

  defp internal_conn(conn) do
    conn
    |> put_req_header("x-service-name", "portal")
    |> put_req_header("x-service-token", @portal_secret)
    |> put_req_header("content-type", "application/json")
  end

  defp upload_and_confirm(merchant) do
    {:ok, doc} =
      Compliance.upload_document(merchant.public_id, %{
        kind: "certificate_of_incorporation",
        checksum: "csum_initial",
        uploaded_by: "user:usr_ops"
      })

    {:ok, confirmed} = Compliance.confirm_document_upload(doc.id, "csum_confirmed")
    confirmed
  end

  # ──────────────────────────────────────────────────────────────────────────
  # POST /internal/documents/:id/scan-complete
  # ──────────────────────────────────────────────────────────────────────────
  describe "POST /internal/documents/:id/scan-complete" do
    setup do
      merchant = Fixtures.merchant_fixture()
      doc = upload_and_confirm(merchant)
      %{doc: doc}
    end

    test "returns 200 and marks document clean", %{conn: conn, doc: doc} do
      resp =
        conn
        |> internal_conn()
        |> post("/internal/documents/#{doc.id}/scan-complete", %{result: "clean"})

      assert resp.status == 200
      body = Jason.decode!(resp.resp_body)
      assert body["ok"] == true

      updated = YagyeCore.Repo.get(YagyeCore.Compliance.Schemas.KybDocument, doc.id)
      assert updated.status == "uploaded"
      assert updated.scan_status == "clean"
      assert updated.scanned_at != nil
    end

    test "returns 200 and marks document infected", %{conn: conn, doc: doc} do
      resp =
        conn
        |> internal_conn()
        |> post("/internal/documents/#{doc.id}/scan-complete", %{result: "infected"})

      assert resp.status == 200

      updated = YagyeCore.Repo.get(YagyeCore.Compliance.Schemas.KybDocument, doc.id)
      assert updated.status == "scan_failed"
      assert updated.scan_status == "infected"
    end

    test "returns 422 for invalid result value", %{conn: conn, doc: doc} do
      resp =
        conn
        |> internal_conn()
        |> post("/internal/documents/#{doc.id}/scan-complete", %{result: "maybe"})

      assert resp.status == 422
      body = Jason.decode!(resp.resp_body)
      assert body["error"]["code"] == "invalid_result"
    end

    test "returns 404 for unknown document id", %{conn: conn} do
      fake_id = "01900000-0000-7000-0000-000000000000"

      resp =
        conn
        |> internal_conn()
        |> post("/internal/documents/#{fake_id}/scan-complete", %{result: "clean"})

      assert resp.status == 404
    end

    test "returns 401 without service credentials", %{conn: conn, doc: doc} do
      resp =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/internal/documents/#{doc.id}/scan-complete", %{result: "clean"})

      assert resp.status == 401
    end
  end
end
