defmodule YagyeCoreWeb.Controllers.Payouts.PayoutRecipientControllerTest do
  use YagyeCoreWeb.ConnCase, async: true

  alias YagyeCore.Fixtures
  alias YagyeCore.Payouts

  setup do
    merchant = Fixtures.approved_merchant_fixture()

    {_key, raw_key} =
      Fixtures.api_key_fixture(merchant, %{
        scopes: ["payouts:write", "payouts:read"],
        mode: "live"
      })

    %{merchant: merchant, raw_key: raw_key}
  end

  defp auth(conn, raw_key) do
    conn
    |> with_auth(raw_key)
    |> put_req_header("content-type", "application/json")
  end

  describe "POST /v1/payout-recipients" do
    test "creates recipient with mobile_money", %{conn: conn, raw_key: key} do
      resp =
        post(auth(conn, key), "/v1/payout-recipients", %{
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Driver Kwame",
          account_details: %{msisdn: "0241234567", network: "MTN"}
        })

      assert resp.status == 201
      body = Jason.decode!(resp.resp_body)
      assert body["object"] == "payout_recipient"
      assert body["recipient_name"] == "Driver Kwame"
      assert String.starts_with?(body["id"], "prc_")
    end

    test "creates recipient with bank", %{conn: conn, raw_key: key} do
      resp =
        post(auth(conn, key), "/v1/payout-recipients", %{
          kind: "bank",
          currency: "GHS",
          recipient_name: "Ama Seller",
          account_details: %{
            account_number: "9876543210",
            bank_code: "GCB",
            account_name: "Ama Seller"
          }
        })

      assert resp.status == 201
      body = Jason.decode!(resp.resp_body)
      assert body["kind"] == "bank"
    end

    test "returns 422 when recipient_name missing", %{conn: conn, raw_key: key} do
      resp =
        post(auth(conn, key), "/v1/payout-recipients", %{
          kind: "mobile_money",
          currency: "GHS",
          account_details: %{msisdn: "0241234567", network: "MTN"}
        })

      assert resp.status == 422
    end

    test "returns 422 on duplicate fingerprint for same merchant+mode",
         %{conn: conn, raw_key: key, merchant: m} do
      attrs = %{
        mode: "live",
        kind: "mobile_money",
        currency: "GHS",
        recipient_name: "Duplicate",
        account_details: %{"msisdn" => "0241111111", "network" => "MTN"}
      }

      {:ok, _} = Payouts.create_recipient(m.id, attrs)

      resp =
        post(auth(conn, key), "/v1/payout-recipients", %{
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Duplicate",
          account_details: %{msisdn: "0241111111", network: "MTN"}
        })

      assert resp.status == 422
    end

    test "returns 401 without auth", %{conn: conn} do
      resp =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/v1/payout-recipients", %{kind: "mobile_money"})

      assert resp.status == 401
    end
  end

  describe "GET /v1/payout-recipients" do
    test "lists recipients for authenticated merchant", %{conn: conn, raw_key: key, merchant: m} do
      {:ok, _} =
        Payouts.create_recipient(m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Driver A",
          account_details: %{"msisdn" => "0241000010", "network" => "MTN"}
        })

      resp = get(auth(conn, key), "/v1/payout-recipients")
      assert resp.status == 200
      body = Jason.decode!(resp.resp_body)
      assert body["object"] == "list"
      assert body["data"] != []
    end

    test "does not return recipients of other merchants", %{conn: conn, raw_key: key} do
      other_m = Fixtures.approved_merchant_fixture()

      {:ok, _} =
        Payouts.create_recipient(other_m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Other Driver",
          account_details: %{"msisdn" => "0241000099", "network" => "MTN"}
        })

      resp = get(auth(conn, key), "/v1/payout-recipients")
      assert resp.status == 200
      body = Jason.decode!(resp.resp_body)
      refute Enum.any?(body["data"], &(&1["recipient_name"] == "Other Driver"))
    end
  end

  describe "GET /v1/payout-recipients/:id" do
    test "returns recipient by public_id", %{conn: conn, raw_key: key, merchant: m} do
      {:ok, r} =
        Payouts.create_recipient(m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Specific Driver",
          account_details: %{"msisdn" => "0241000020", "network" => "MTN"}
        })

      resp = get(auth(conn, key), "/v1/payout-recipients/#{r.public_id}")
      assert resp.status == 200
      body = Jason.decode!(resp.resp_body)
      assert body["id"] == r.public_id
      assert body["recipient_name"] == "Specific Driver"
    end

    test "returns 404 for recipient belonging to another merchant", %{conn: conn, raw_key: key} do
      other_m = Fixtures.approved_merchant_fixture()

      {:ok, r} =
        Payouts.create_recipient(other_m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Not Yours",
          account_details: %{"msisdn" => "0241000030", "network" => "MTN"}
        })

      resp = get(auth(conn, key), "/v1/payout-recipients/#{r.public_id}")
      assert resp.status == 404
    end

    test "returns 404 for nonexistent recipient", %{conn: conn, raw_key: key} do
      resp = get(auth(conn, key), "/v1/payout-recipients/prc_nonexistent")
      assert resp.status == 404
    end
  end

  describe "PATCH /v1/payout-recipients/:id" do
    test "updates name and label", %{conn: conn, raw_key: key, merchant: m} do
      {:ok, r} =
        Payouts.create_recipient(m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Old Name",
          account_details: %{"msisdn" => "0241000060", "network" => "MTN"}
        })

      resp =
        patch(auth(conn, key), "/v1/payout-recipients/#{r.public_id}", %{
          recipient_name: "New Name",
          label: "Driver"
        })

      assert resp.status == 200
      body = Jason.decode!(resp.resp_body)
      assert body["recipient_name"] == "New Name"
      assert body["label"] == "Driver"
    end

    test "returns 404 for another merchant's recipient", %{conn: conn, raw_key: key} do
      other_m = Fixtures.approved_merchant_fixture()

      {:ok, r} =
        Payouts.create_recipient(other_m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Other",
          account_details: %{"msisdn" => "0241000061", "network" => "MTN"}
        })

      resp =
        patch(auth(conn, key), "/v1/payout-recipients/#{r.public_id}", %{recipient_name: "Hack"})

      assert resp.status == 404
    end

    test "returns 422 when recipient_name is blank", %{conn: conn, raw_key: key, merchant: m} do
      {:ok, r} =
        Payouts.create_recipient(m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Driver",
          account_details: %{"msisdn" => "0241000062", "network" => "MTN"}
        })

      resp = patch(auth(conn, key), "/v1/payout-recipients/#{r.public_id}", %{recipient_name: ""})
      assert resp.status == 422
    end
  end

  describe "POST /v1/payout-recipients/:id/disable" do
    test "disables an active recipient", %{conn: conn, raw_key: key, merchant: m} do
      {:ok, r} =
        Payouts.create_recipient(m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Driver",
          account_details: %{"msisdn" => "0241000070", "network" => "MTN"}
        })

      resp = post(auth(conn, key), "/v1/payout-recipients/#{r.public_id}/disable", %{})
      assert resp.status == 200
      body = Jason.decode!(resp.resp_body)
      refute body["active"]
    end

    test "returns 404 for another merchant's recipient", %{conn: conn, raw_key: key} do
      other_m = Fixtures.approved_merchant_fixture()

      {:ok, r} =
        Payouts.create_recipient(other_m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Other",
          account_details: %{"msisdn" => "0241000071", "network" => "MTN"}
        })

      resp = post(auth(conn, key), "/v1/payout-recipients/#{r.public_id}/disable", %{})
      assert resp.status == 404
    end
  end

  describe "POST /v1/payout-recipients/:id/enable" do
    test "re-enables a disabled recipient", %{conn: conn, raw_key: key, merchant: m} do
      {:ok, r} =
        Payouts.create_recipient(m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Driver",
          account_details: %{"msisdn" => "0241000080", "network" => "MTN"}
        })

      {:ok, _} = Payouts.deactivate_recipient(r)
      resp = post(auth(conn, key), "/v1/payout-recipients/#{r.public_id}/enable", %{})
      assert resp.status == 200
      body = Jason.decode!(resp.resp_body)
      assert body["active"]
    end

    test "can re-enable an already active recipient (idempotent)", %{
      conn: conn,
      raw_key: key,
      merchant: m
    } do
      {:ok, r} =
        Payouts.create_recipient(m.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Driver",
          account_details: %{"msisdn" => "0241000081", "network" => "MTN"}
        })

      resp = post(auth(conn, key), "/v1/payout-recipients/#{r.public_id}/enable", %{})
      assert resp.status == 200
      body = Jason.decode!(resp.resp_body)
      assert body["active"]
    end
  end
end
