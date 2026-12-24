defmodule YagyeCore.Payments.Adapters.VisaAcceptAdapterTest do
  use ExUnit.Case, async: true

  alias YagyeCore.Payments.Adapters.VisaAcceptAdapter
  alias YagyeCore.Payments.Schemas.{Payment, PaymentAttempt}

  @credential %{
    "base_url" => "https://sandbox.api.visa.com",
    "api_key" => "TEST_API_KEY",
    "shared_secret" => "TEST_SHARED_SECRET",
    "app_id" => "98772ea5-d104-b15e-1e88-1643df82e201",
    "seller_id" => "vD4bq7RcOaZhTaz"
  }

  defp payment do
    %Payment{
      id: Ecto.UUID.generate(),
      amount: 50_000,
      currency: "GHS",
      method: "card",
      metadata: %{"description" => "Order #1234"}
    }
  end

  defp attempt do
    %PaymentAttempt{
      id: Ecto.UUID.generate(),
      idempotency_token: "idem_key_#{System.unique_integer([:positive])}",
      provider_reference: nil
    }
  end

  defp attempt_with_ref(ref) do
    %PaymentAttempt{
      id: Ecto.UUID.generate(),
      idempotency_token: ref,
      provider_reference: ref
    }
  end

  defp json_resp(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(status, Jason.encode!(body))
  end

  # ── charge/3 ─────────────────────────────────────────────────────────────────

  describe "charge/3 — card" do
    test "201 returns pending with provider_reference and redirect_url" do
      txn_id = "7544d14c-f36b-67b4-8792-127650f3b601"
      link_url = "https://pay.example.com/link/tx_01J5Z0P3QX9H"

      Req.Test.stub(:visa_accept_http, fn conn ->
        json_resp(conn, 201, %{
          "linkId" => "tx_01J5Z0P3QX9H",
          "linkUrl" => link_url,
          "transactionId" => txn_id,
          "validBefore" => "2030-12-31T23:59:59Z"
        })
      end)

      assert {:pending, %{provider_reference: ^txn_id, redirect_url: ^link_url}} =
               VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "400 returns definite_failure / invalid_request with message" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        json_resp(conn, 400, %{
          "message" => "Bad Request : Message Validation Failed",
          "reason" => "VABSVC_00001"
        })
      end)

      assert {:error,
              %{
                error_class: :definite_failure,
                response_code: "invalid_request",
                response_message: "Bad Request : Message Validation Failed"
              }} = VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "400 with errorMessages array extracts first message" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        json_resp(conn, 400, %{
          "errorMessages" => [
            %{"location" => "amount.currency", "message" => "currency is required"}
          ]
        })
      end)

      assert {:error,
              %{
                error_class: :definite_failure,
                response_code: "invalid_request",
                response_message: "currency is required"
              }} = VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "401 returns definite_failure / auth_failed" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Plug.Conn.send_resp(conn, 401, "")
      end)

      assert {:error, %{error_class: :definite_failure, response_code: "auth_failed"}} =
               VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "5xx returns retryable_error" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Plug.Conn.send_resp(conn, 500, "")
      end)

      assert {:error, %{error_class: :retryable_error, response_code: "http_500"}} =
               VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "timeout returns indeterminate" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Req.Test.transport_error(conn, :timeout)
      end)

      assert {:error, %{error_class: :indeterminate, response_code: "timeout"}} =
               VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "network error returns indeterminate" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Req.Test.transport_error(conn, :econnrefused)
      end)

      assert {:error, %{error_class: :indeterminate, response_code: "network_error"}} =
               VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "unsupported method returns method_not_supported" do
      p = %{payment() | method: "mobile_money"}

      assert {:error, %{error_class: :definite_failure, response_code: "method_not_supported"}} =
               VisaAcceptAdapter.charge(p, attempt(), @credential)
    end

    test "sends amount in minor units (pesewas)" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        params = Jason.decode!(body)
        assert params["amount"]["value"] == 50_000
        assert params["amount"]["currency"] == "936"

        json_resp(conn, 201, %{
          "transactionId" => "txn_1",
          "linkUrl" => "https://pay.example.com/x"
        })
      end)

      VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "sends idempotency token as referenceId" do
      idem = "my_idem_key_123"
      a = %{attempt() | idempotency_token: idem}

      Req.Test.stub(:visa_accept_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        params = Jason.decode!(body)
        assert params["transactionDetails"]["referenceId"] == idem

        json_resp(conn, 201, %{
          "transactionId" => "txn_2",
          "linkUrl" => "https://pay.example.com/y"
        })
      end)

      VisaAcceptAdapter.charge(payment(), a, @credential)
    end

    test "sends X-PAY-TOKEN and keyId headers" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        token_header = Enum.find(conn.req_headers, fn {k, _} -> k == "x-pay-token" end)
        key_id_header = Enum.find(conn.req_headers, fn {k, _} -> k == "keyid" end)

        assert token_header != nil
        {_, token} = token_header
        assert String.starts_with?(token, "xv2:")

        assert key_id_header != nil
        {_, key_id} = key_id_header
        assert key_id == "TEST_API_KEY"

        json_resp(conn, 201, %{
          "transactionId" => "txn_3",
          "linkUrl" => "https://pay.example.com/z"
        })
      end)

      VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "GHS maps to numeric currency code 936" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        assert Jason.decode!(body)["amount"]["currency"] == "936"

        json_resp(conn, 201, %{"transactionId" => "t", "linkUrl" => "https://x.com"})
      end)

      VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "USD maps to numeric currency code 840" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        assert Jason.decode!(body)["amount"]["currency"] == "840"

        json_resp(conn, 201, %{"transactionId" => "t", "linkUrl" => "https://x.com"})
      end)

      p = %{payment() | currency: "USD"}
      VisaAcceptAdapter.charge(p, attempt(), @credential)
    end

    test "description from metadata is passed through" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        assert Jason.decode!(body)["transactionDetails"]["description"] == "Order #1234"

        json_resp(conn, 201, %{"transactionId" => "t", "linkUrl" => "https://x.com"})
      end)

      VisaAcceptAdapter.charge(payment(), attempt(), @credential)
    end

    test "missing description defaults to 'Payment'" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        assert Jason.decode!(body)["transactionDetails"]["description"] == "Payment"

        json_resp(conn, 201, %{"transactionId" => "t", "linkUrl" => "https://x.com"})
      end)

      p = %{payment() | metadata: %{}}
      VisaAcceptAdapter.charge(p, attempt(), @credential)
    end
  end

  # ── query_charge/2 ───────────────────────────────────────────────────────────

  describe "query_charge/2" do
    test "Approve returns ok with provider_reference and auth_code" do
      ref = "7544d14c-f36b-67b4-8792-127650f3b601"

      Req.Test.stub(:visa_accept_http, fn conn ->
        assert String.contains?(conn.request_path, ref)

        Req.Test.json(conn, %{
          "status" => "Approve",
          "transactionId" => ref,
          "receiptId" => "RCP-123456",
          "amount" => 50_000,
          "currency" => "GHS"
        })
      end)

      assert {:ok, %{provider_reference: ^ref, auth_code: "RCP-123456"}} =
               VisaAcceptAdapter.query_charge(attempt_with_ref(ref), @credential)
    end

    test "Pending returns retryable_error / pending" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Req.Test.json(conn, %{"status" => "Pending", "transactionId" => "txn_p"})
      end)

      assert {:error, %{error_class: :retryable_error, response_code: "pending"}} =
               VisaAcceptAdapter.query_charge(attempt_with_ref("txn_p"), @credential)
    end

    test "Decline returns definite_failure / decline" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Req.Test.json(conn, %{"status" => "Decline", "transactionId" => "txn_d"})
      end)

      assert {:error, %{error_class: :definite_failure, response_code: "decline"}} =
               VisaAcceptAdapter.query_charge(attempt_with_ref("txn_d"), @credential)
    end

    test "Abort returns definite_failure / abort" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Req.Test.json(conn, %{"status" => "Abort"})
      end)

      assert {:error, %{error_class: :definite_failure, response_code: "abort"}} =
               VisaAcceptAdapter.query_charge(attempt_with_ref("txn_a"), @credential)
    end

    test "Expired returns definite_failure / expired" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Req.Test.json(conn, %{"status" => "Expired"})
      end)

      assert {:error, %{error_class: :definite_failure, response_code: "expired"}} =
               VisaAcceptAdapter.query_charge(attempt_with_ref("txn_e"), @credential)
    end

    test "Canceled returns definite_failure / canceled" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Req.Test.json(conn, %{"status" => "Canceled"})
      end)

      assert {:error, %{error_class: :definite_failure, response_code: "canceled"}} =
               VisaAcceptAdapter.query_charge(attempt_with_ref("txn_c"), @credential)
    end

    test "404 returns indeterminate / not_found" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Plug.Conn.send_resp(conn, 404, "")
      end)

      assert {:error, %{error_class: :indeterminate, response_code: "not_found"}} =
               VisaAcceptAdapter.query_charge(attempt_with_ref("txn_missing"), @credential)
    end

    test "5xx returns retryable_error" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        Plug.Conn.send_resp(conn, 503, "")
      end)

      assert {:error, %{error_class: :retryable_error, response_code: "http_503"}} =
               VisaAcceptAdapter.query_charge(attempt_with_ref("txn_err"), @credential)
    end

    test "timeout returns indeterminate" do
      for reason <- [:timeout, :econnrefused] do
        Req.Test.stub(:visa_accept_http, fn conn ->
          Req.Test.transport_error(conn, reason)
        end)

        assert {:error, %{error_class: :indeterminate}} =
                 VisaAcceptAdapter.query_charge(attempt_with_ref("txn_net"), @credential)
      end
    end

    test "sends X-PAY-TOKEN header on query" do
      Req.Test.stub(:visa_accept_http, fn conn ->
        token_header = Enum.find(conn.req_headers, fn {k, _} -> k == "x-pay-token" end)
        assert token_header != nil
        {_, token} = token_header
        assert String.starts_with?(token, "xv2:")

        Req.Test.json(conn, %{
          "status" => "Approve",
          "transactionId" => "txn_q",
          "receiptId" => "R"
        })
      end)

      VisaAcceptAdapter.query_charge(attempt_with_ref("txn_q"), @credential)
    end
  end
end
