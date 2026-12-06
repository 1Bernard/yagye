defmodule YagyeCoreWeb.Controllers.Internal.ReceiptViewControllerTest do
  use YagyeCoreWeb.ConnCase, async: true

  alias YagyeCore.Fixtures
  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.Repo

  @portal_secret "test_portal_service_secret"

  defp internal_conn(conn) do
    conn
    |> put_req_header("x-service-name", "portal")
    |> put_req_header("x-service-token", @portal_secret)
    |> put_req_header("content-type", "application/json")
  end

  describe "GET /internal/payments/:public_id/receipt" do
    test "returns receipt JSON for a succeeded payment", %{conn: conn} do
      merchant = Fixtures.merchant_fixture()
      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 5000, currency: "GHS"})

      resp = conn |> internal_conn() |> get("/internal/payments/#{payment.public_id}/receipt")

      assert resp.status == 200
      body = json_response(resp, 200)
      assert get_in(body, ["payment", "public_id"]) == payment.public_id
      assert get_in(body, ["payment", "amount"]) == 5000
      assert get_in(body, ["payment", "currency"]) == "GHS"
      assert get_in(body, ["merchant", "trading_name"]) == merchant.trading_name
    end

    test "returns 404 for unknown public_id", %{conn: conn} do
      resp = conn |> internal_conn() |> get("/internal/payments/pay_doesnotexist/receipt")
      assert resp.status == 404
    end

    test "returns 404 for a payment that is not succeeded", %{conn: conn} do
      merchant = Fixtures.merchant_fixture()
      payment = Fixtures.payment_fixture(merchant, %{amount: 1000, currency: "GHS"})

      assert payment.state == "created"

      resp = conn |> internal_conn() |> get("/internal/payments/#{payment.public_id}/receipt")
      assert resp.status == 404
    end

    test "includes custom_note from receipt_settings", %{conn: conn} do
      merchant = Fixtures.merchant_fixture()

      {:ok, _} =
        Repo.get_by(Merchant, public_id: merchant.public_id)
        |> Merchant.changeset(%{
          receipt_settings: %{"custom_note" => "Thank you for shopping with us!"}
        })
        |> Repo.update()

      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 2500, currency: "GHS"})

      resp = conn |> internal_conn() |> get("/internal/payments/#{payment.public_id}/receipt")
      assert resp.status == 200
      body = json_response(resp, 200)

      assert get_in(body, ["merchant", "receipt_settings", "custom_note"]) ==
               "Thank you for shopping with us!"
    end

    test "includes show_powered_by setting when false", %{conn: conn} do
      merchant = Fixtures.merchant_fixture()

      {:ok, _} =
        Repo.get_by(Merchant, public_id: merchant.public_id)
        |> Merchant.changeset(%{
          receipt_settings: %{"show_powered_by" => false}
        })
        |> Repo.update()

      payment = Fixtures.succeeded_payment_fixture(merchant)

      resp = conn |> internal_conn() |> get("/internal/payments/#{payment.public_id}/receipt")
      assert resp.status == 200
      body = json_response(resp, 200)
      assert get_in(body, ["merchant", "receipt_settings", "show_powered_by"]) == false
    end
  end
end
