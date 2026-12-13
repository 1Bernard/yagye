defmodule YagyeCoreWeb.Controllers.Internal.PayoutsDisbursementControllerTest do
  use YagyeCoreWeb.ConnCase, async: true

  alias YagyeCore.Fixtures
  alias YagyeCore.Payouts

  @portal_secret "test_portal_service_secret"

  defp internal_conn(conn) do
    conn
    |> put_req_header("x-service-name", "portal")
    |> put_req_header("x-service-token", @portal_secret)
    |> put_req_header("content-type", "application/json")
  end

  setup do
    merchant = Fixtures.approved_merchant_fixture()

    {:ok, recipient} =
      Payouts.create_recipient(merchant.id, %{
        mode: "simulation",
        kind: "mobile_money",
        currency: "GHS",
        recipient_name: "Driver Kwame",
        account_details: %{"msisdn" => "0241000001", "network" => "MTN"}
      })

    %{merchant: merchant, recipient: recipient}
  end

  describe "POST /internal/merchants/:merchant_code/payouts (disbursement path)" do
    test "creates disbursement when recipient_id is provided",
         %{conn: conn, merchant: m, recipient: r} do
      resp =
        conn
        |> internal_conn()
        |> post("/internal/merchants/#{m.public_id}/payouts", %{
          recipient_id: r.public_id,
          amount: 5000,
          currency: "GHS",
          mode: "simulation",
          requested_by: "usr_owner"
        })

      assert resp.status == 201
      body = Jason.decode!(resp.resp_body)
      assert body["state"] == "scheduled"
      assert body["is_disbursement"] == true
      assert body["amount"] == 5000
    end

    test "returns 422 when recipient_id does not exist",
         %{conn: conn, merchant: m} do
      resp =
        conn
        |> internal_conn()
        |> post("/internal/merchants/#{m.public_id}/payouts", %{
          recipient_id: "prc_nonexistent",
          amount: 5000,
          currency: "GHS",
          mode: "simulation"
        })

      assert resp.status == 422
      body = Jason.decode!(resp.resp_body)
      assert body["error"]["code"] == "recipient_not_found"
    end

    test "returns 422 when recipient belongs to another merchant",
         %{conn: conn, merchant: m} do
      other = Fixtures.approved_merchant_fixture()

      {:ok, other_r} =
        Payouts.create_recipient(other.id, %{
          mode: "simulation",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Other Driver",
          account_details: %{"msisdn" => "0241000099", "network" => "MTN"}
        })

      resp =
        conn
        |> internal_conn()
        |> post("/internal/merchants/#{m.public_id}/payouts", %{
          recipient_id: other_r.public_id,
          amount: 5000,
          mode: "simulation"
        })

      assert resp.status == 422
      body = Jason.decode!(resp.resp_body)
      assert body["error"]["code"] == "recipient_not_found"
    end

    test "returns 422 when recipient is inactive",
         %{conn: conn, merchant: m, recipient: r} do
      {:ok, _} = Payouts.deactivate_recipient(r)

      resp =
        conn
        |> internal_conn()
        |> post("/internal/merchants/#{m.public_id}/payouts", %{
          recipient_id: r.public_id,
          amount: 5000,
          mode: "simulation"
        })

      assert resp.status == 422
      body = Jason.decode!(resp.resp_body)
      assert body["error"]["code"] == "recipient_not_found"
    end

    test "payout is marked as disbursement in the DB",
         %{conn: conn, merchant: m, recipient: r} do
      conn
      |> internal_conn()
      |> post("/internal/merchants/#{m.public_id}/payouts", %{
        recipient_id: r.public_id,
        amount: 7500,
        mode: "simulation"
      })

      {:ok, %{data: [payout | _]}} = Payouts.list_payouts(m.id)
      assert payout.is_disbursement == true
      assert payout.recipient_id == r.id
      assert payout.recipient_name == "Driver Kwame"
    end
  end
end
