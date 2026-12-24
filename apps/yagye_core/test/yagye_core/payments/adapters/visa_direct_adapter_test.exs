defmodule YagyeCore.Payments.Adapters.VisaDirectAdapterTest do
  use ExUnit.Case, async: true

  alias YagyeCore.Payments.Adapters.VisaDirectAdapter
  alias YagyeCore.Payments.Schemas.{Payment, PaymentAttempt}

  @credential %{
    "base_url" => "https://sandbox.api.visa.com",
    "api_key" => "TEST_API_KEY",
    "shared_secret" => "TEST_SHARED_SECRET",
    "acquiring_bin" => "408999",
    "sender_account_number" => "4957030420210512",
    "acquirer_country_code" => "288"
  }

  @payout_params %{
    amount: 50_000,
    currency: "GHS",
    reference: "settle-ref-abc123",
    recipient_card: "4957030420210454"
  }

  defp json_resp(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(status, Jason.encode!(body))
  end

  # ── charge/3 ─────────────────────────────────────────────────────────────────

  describe "charge/3" do
    test "returns method_not_supported" do
      p = %Payment{
        id: Ecto.UUID.generate(),
        amount: 100,
        currency: "GHS",
        method: "card",
        metadata: %{}
      }

      a = %PaymentAttempt{
        id: Ecto.UUID.generate(),
        idempotency_token: "t",
        provider_reference: "t"
      }

      assert {:error, %{error_class: :definite_failure, response_code: "method_not_supported"}} =
               VisaDirectAdapter.charge(p, a, @credential)
    end
  end

  # ── query_charge/2 ───────────────────────────────────────────────────────────

  describe "query_charge/2" do
    test "returns method_not_supported" do
      a = %PaymentAttempt{
        id: Ecto.UUID.generate(),
        idempotency_token: "t",
        provider_reference: "t"
      }

      assert {:error, %{error_class: :definite_failure, response_code: "method_not_supported"}} =
               VisaDirectAdapter.query_charge(a, @credential)
    end
  end

  # ── disburse/2 ───────────────────────────────────────────────────────────────

  describe "disburse/2" do
    test "actionCode 00 returns ok with transaction identifier" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        Req.Test.json(conn, %{
          "actionCode" => "00",
          "approvalCode" => "471007",
          "transactionIdentifier" => 381_228_649_430_011,
          "responseCode" => "1",
          "status" => "SUCCESS"
        })
      end)

      assert {:ok, %{provider_reference: "381228649430011"}} =
               VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "actionCode 05 (do not honour) returns definite_failure" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        Req.Test.json(conn, %{
          "actionCode" => "05",
          "responseMessage" => "Do Not Honour"
        })
      end)

      assert {:error,
              %{
                error_class: :definite_failure,
                response_code: "visa_05",
                response_message: "Do Not Honour"
              }} = VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "actionCode without responseMessage returns definite_failure with nil message" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        Req.Test.json(conn, %{"actionCode" => "14"})
      end)

      assert {:error,
              %{
                error_class: :definite_failure,
                response_code: "visa_14",
                response_message: nil
              }} = VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "400 returns definite_failure / invalid_request" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        json_resp(conn, 400, %{"message" => "Invalid card number"})
      end)

      assert {:error,
              %{
                error_class: :definite_failure,
                response_code: "invalid_request",
                response_message: "Invalid card number"
              }} = VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "401 returns definite_failure / auth_failed" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        Plug.Conn.send_resp(conn, 401, "")
      end)

      assert {:error, %{error_class: :definite_failure, response_code: "auth_failed"}} =
               VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "5xx returns retryable_error" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        Plug.Conn.send_resp(conn, 500, "")
      end)

      assert {:error, %{error_class: :retryable_error, response_code: "http_500"}} =
               VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "timeout returns indeterminate" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        Req.Test.transport_error(conn, :timeout)
      end)

      assert {:error, %{error_class: :indeterminate, response_code: "timeout"}} =
               VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "network error returns indeterminate" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        Req.Test.transport_error(conn, :econnrefused)
      end)

      assert {:error, %{error_class: :indeterminate, response_code: "network_error"}} =
               VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "missing recipient_card returns definite_failure / missing_params" do
      assert {:error, %{error_class: :definite_failure, response_code: "missing_params"}} =
               VisaDirectAdapter.disburse(
                 %{amount: 100, currency: "GHS", reference: "ref"},
                 @credential
               )
    end

    test "sends amount in major units with 2 decimal places" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        params = Jason.decode!(body)
        assert params["amount"] == "500.00"
        assert params["transactionCurrencyCode"] == "GHS"

        Req.Test.json(conn, %{
          "actionCode" => "00",
          "transactionIdentifier" => 123_456
        })
      end)

      VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "sends correct Visa Direct fields in request body" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        params = Jason.decode!(body)

        assert params["acquiringBin"] == "408999"
        assert params["senderAccountNumber"] == "4957030420210512"
        assert params["acquirerCountryCode"] == "288"
        assert params["recipientPrimaryAccountNumber"] == "4957030420210454"
        assert params["businessApplicationId"] == "FD"
        assert is_binary(params["systemsTraceAuditNumber"])
        assert String.length(params["retrievalReferenceNumber"]) == 12

        Req.Test.json(conn, %{
          "actionCode" => "00",
          "transactionIdentifier" => 999_000
        })
      end)

      VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "sends X-PAY-TOKEN and keyId headers" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        token_header = conn.req_headers |> Enum.find(fn {k, _} -> k == "x-pay-token" end)
        key_id_header = conn.req_headers |> Enum.find(fn {k, _} -> k == "keyid" end)

        assert token_header != nil
        {_, token} = token_header
        assert String.starts_with?(token, "xv2:")

        assert key_id_header != nil
        {_, key_id} = key_id_header
        assert key_id == "TEST_API_KEY"

        Req.Test.json(conn, %{
          "actionCode" => "00",
          "transactionIdentifier" => 111_222
        })
      end)

      VisaDirectAdapter.disburse(@payout_params, @credential)
    end

    test "optional recipient_name is included when provided" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        params = Jason.decode!(body)
        assert params["recipientName"] == "Kwame Mensah"

        Req.Test.json(conn, %{
          "actionCode" => "00",
          "transactionIdentifier" => 777_888
        })
      end)

      params = Map.put(@payout_params, :recipient_name, "Kwame Mensah")
      VisaDirectAdapter.disburse(params, @credential)
    end

    test "whole-cedi amount formats as N.00" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        assert Jason.decode!(body)["amount"] == "1.00"

        Req.Test.json(conn, %{"actionCode" => "00", "transactionIdentifier" => 1})
      end)

      VisaDirectAdapter.disburse(%{@payout_params | amount: 100}, @credential)
    end

    test "fractional amount formats with 2dp" do
      Req.Test.stub(:visa_direct_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        assert Jason.decode!(body)["amount"] == "1.50"

        Req.Test.json(conn, %{"actionCode" => "00", "transactionIdentifier" => 2})
      end)

      VisaDirectAdapter.disburse(%{@payout_params | amount: 150}, @credential)
    end
  end
end
