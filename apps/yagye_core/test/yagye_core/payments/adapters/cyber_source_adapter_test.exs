defmodule YagyeCore.Payments.Adapters.CyberSourceAdapterTest do
  use ExUnit.Case, async: true

  alias YagyeCore.Payments.Adapters.CyberSourceAdapter
  alias YagyeCore.Payments.Schemas.{Payment, PaymentAttempt}

  # Dummy sandbox credential — does not hit real CyberSource
  @credential %{
    "organization_id" => "test_org_id",
    "key_id" => "test-key-id-1234",
    "shared_secret" => Base.encode64("test_secret_key_32_bytes_padded!!"),
    "base_url" => "https://apitest.cybersource.com"
  }

  defp card_payment(overrides \\ %{}) do
    Map.merge(
      %Payment{
        id: "pay_001",
        method: "card",
        amount: 10_000,
        currency: "GHS",
        metadata: %{"transient_token" => "eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.test.sig"}
      },
      overrides
    )
  end

  defp attempt(overrides \\ %{}) do
    Map.merge(
      %PaymentAttempt{
        id: "att_001",
        idempotency_token: "idem_token_abc123",
        provider_reference: nil
      },
      overrides
    )
  end

  defp ok_charge_body(payment_id \\ "7067671150316015103955", status \\ "AUTHORIZED") do
    %{
      "id" => payment_id,
      "status" => status,
      "processorInformation" => %{"approvalCode" => "831000"}
    }
  end

  defp stub_ok_charge(payment_id, status) do
    Req.Test.stub(:cybersource_http, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(201, Jason.encode!(ok_charge_body(payment_id, status)))
    end)
  end

  # ── create_flex_session ───────────────────────────────────────────────────────

  describe "create_flex_session/2" do
    test "returns captureContext JWT on success" do
      capture_context = "eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.eyJjdHgiOlt7ImRhdGEiOnt9fV19.sig"

      Req.Test.stub(:cybersource_http, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/jwt")
        |> Plug.Conn.send_resp(200, capture_context)
      end)

      assert {:ok, ^capture_context} = CyberSourceAdapter.create_flex_session(@credential)
    end

    test "returns retryable_error on 5xx" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Plug.Conn.send_resp(conn, 503, "")
      end)

      assert {:error, %{error_class: :retryable_error, response_code: "http_503"}} =
               CyberSourceAdapter.create_flex_session(@credential)
    end

    test "returns indeterminate on timeout" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Req.Test.transport_error(conn, :timeout)
      end)

      assert {:error, %{error_class: :indeterminate, response_code: "timeout"}} =
               CyberSourceAdapter.create_flex_session(@credential)
    end

    test "returns indeterminate on network error" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Req.Test.transport_error(conn, :econnrefused)
      end)

      assert {:error, %{error_class: :indeterminate, response_code: "network_error"}} =
               CyberSourceAdapter.create_flex_session(@credential)
    end
  end

  # ── charge/3 — method guard ───────────────────────────────────────────────────

  describe "charge/3 method guard" do
    test "returns method_not_supported for mobile_money" do
      payment = %Payment{method: "mobile_money", amount: 10_000, currency: "GHS"}

      assert {:error, %{response_code: "method_not_supported"}} =
               CyberSourceAdapter.charge(payment, attempt(), @credential)
    end

    test "returns missing_transient_token when metadata has no transient_token" do
      payment = card_payment(%{metadata: %{}})

      assert {:error, %{error_class: :definite_failure, response_code: "missing_transient_token"}} =
               CyberSourceAdapter.charge(payment, attempt(), @credential)
    end

    test "returns missing_transient_token when transient_token is empty string" do
      payment = card_payment(%{metadata: %{"transient_token" => ""}})

      assert {:error, %{error_class: :definite_failure, response_code: "missing_transient_token"}} =
               CyberSourceAdapter.charge(payment, attempt(), @credential)
    end
  end

  # ── charge/3 — status mapping ─────────────────────────────────────────────────

  describe "charge/3 status mapping" do
    test "returns {:ok} with provider_reference and auth_code on AUTHORIZED" do
      stub_ok_charge("7067671150316015103955", "AUTHORIZED")

      assert {:ok, %{provider_reference: "7067671150316015103955", auth_code: "831000"}} =
               CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end

    test "returns {:pending} on AUTHORIZED_PENDING_REVIEW" do
      stub_ok_charge("pay_fraud_hold", "AUTHORIZED_PENDING_REVIEW")

      assert {:pending, %{provider_reference: "pay_fraud_hold"}} =
               CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end

    test "returns {:pending} on PENDING_AUTHENTICATION (3DS required)" do
      stub_ok_charge("pay_3ds", "PENDING_AUTHENTICATION")

      assert {:pending, %{provider_reference: "pay_3ds"}} =
               CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end

    test "returns definite_failure on DECLINED" do
      Req.Test.stub(:cybersource_http, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(
          201,
          Jason.encode!(%{"id" => "pay_declined", "status" => "DECLINED"})
        )
      end)

      assert {:error, %{error_class: :definite_failure, response_code: "declined"}} =
               CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end
  end

  # ── charge/3 — error responses ────────────────────────────────────────────────

  describe "charge/3 error responses" do
    test "returns definite_failure with reason code on 400" do
      Req.Test.stub(:cybersource_http, fn conn ->
        body = %{
          "status" => "INVALID_REQUEST",
          "errorInformation" => %{
            "reason" => "MISSING_FIELD",
            "message" => "Required field missing"
          }
        }

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(400, Jason.encode!(body))
      end)

      assert {:error,
              %{
                error_class: :definite_failure,
                response_code: "cybersource_missing_field",
                response_message: "Required field missing"
              }} = CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end

    test "returns auth_failed on 401" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Plug.Conn.send_resp(conn, 401, "")
      end)

      assert {:error, %{error_class: :definite_failure, response_code: "auth_failed"}} =
               CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end

    test "returns retryable_error on 500" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Plug.Conn.send_resp(conn, 500, "")
      end)

      assert {:error, %{error_class: :retryable_error, response_code: "http_500"}} =
               CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end

    test "returns retryable_error on 503" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Plug.Conn.send_resp(conn, 503, "")
      end)

      assert {:error, %{error_class: :retryable_error, response_code: "http_503"}} =
               CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end

    test "returns indeterminate on timeout" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Req.Test.transport_error(conn, :timeout)
      end)

      assert {:error, %{error_class: :indeterminate, response_code: "timeout"}} =
               CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end

    test "returns indeterminate on network error" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Req.Test.transport_error(conn, :econnrefused)
      end)

      assert {:error, %{error_class: :indeterminate, response_code: "network_error"}} =
               CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end
  end

  # ── charge/3 — request body and headers ──────────────────────────────────────

  describe "charge/3 request shape" do
    test "sends transient_token as tokenInformation.transientTokenJwt" do
      token = "eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.payload.sig"
      payment = card_payment(%{metadata: %{"transient_token" => token}})

      Req.Test.stub(:cybersource_http, fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        body = Jason.decode!(raw)
        assert body["tokenInformation"]["transientTokenJwt"] == token

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(201, Jason.encode!(ok_charge_body()))
      end)

      assert {:ok, _} = CyberSourceAdapter.charge(payment, attempt(), @credential)
    end

    test "sends idempotency_token as clientReferenceInformation.code" do
      att = attempt(%{idempotency_token: "ref_xyz_789"})

      Req.Test.stub(:cybersource_http, fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        body = Jason.decode!(raw)
        assert body["clientReferenceInformation"]["code"] == "ref_xyz_789"

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(201, Jason.encode!(ok_charge_body()))
      end)

      assert {:ok, _} = CyberSourceAdapter.charge(card_payment(), att, @credential)
    end

    test "formats 10_000 minor units as 100.00" do
      Req.Test.stub(:cybersource_http, fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        body = Jason.decode!(raw)
        assert body["orderInformation"]["amountDetails"]["totalAmount"] == "100.00"

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(201, Jason.encode!(ok_charge_body()))
      end)

      assert {:ok, _} =
               CyberSourceAdapter.charge(card_payment(%{amount: 10_000}), attempt(), @credential)
    end

    test "formats 100 minor units as 1.00" do
      Req.Test.stub(:cybersource_http, fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        body = Jason.decode!(raw)
        assert body["orderInformation"]["amountDetails"]["totalAmount"] == "1.00"

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(201, Jason.encode!(ok_charge_body()))
      end)

      assert {:ok, _} =
               CyberSourceAdapter.charge(card_payment(%{amount: 100}), attempt(), @credential)
    end

    test "formats 150 minor units as 1.50" do
      Req.Test.stub(:cybersource_http, fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        body = Jason.decode!(raw)
        assert body["orderInformation"]["amountDetails"]["totalAmount"] == "1.50"

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(201, Jason.encode!(ok_charge_body()))
      end)

      assert {:ok, _} =
               CyberSourceAdapter.charge(card_payment(%{amount: 150}), attempt(), @credential)
    end

    test "sends v-c-merchant-id, Date, Digest, and Authorization headers" do
      Req.Test.stub(:cybersource_http, fn conn ->
        headers = Map.new(conn.req_headers)
        assert headers["v-c-merchant-id"] == "test_org_id"
        assert headers["date"] != nil

        assert String.starts_with?(
                 headers["authorization"],
                 ~s(Signature keyid="test-key-id-1234")
               )

        assert String.contains?(headers["authorization"], ~s(algorithm="HmacSHA256"))
        assert String.contains?(headers["digest"] || "", "SHA-256=")

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(201, Jason.encode!(ok_charge_body()))
      end)

      assert {:ok, _} = CyberSourceAdapter.charge(card_payment(), attempt(), @credential)
    end
  end

  # ── query_charge/2 ────────────────────────────────────────────────────────────

  describe "query_charge/2" do
    test "returns {:ok} with provider_reference and auth_code on AUTHORIZED" do
      Req.Test.stub(:cybersource_http, fn conn ->
        body = %{
          "id" => "7067671150316015103955",
          "status" => "AUTHORIZED",
          "processorInformation" => %{"approvalCode" => "831000"}
        }

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(200, Jason.encode!(body))
      end)

      att = attempt(%{provider_reference: "7067671150316015103955"})

      assert {:ok, %{provider_reference: "7067671150316015103955", auth_code: "831000"}} =
               CyberSourceAdapter.query_charge(att, @credential)
    end

    test "returns {:pending} on PENDING_AUTHENTICATION" do
      Req.Test.stub(:cybersource_http, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(
          200,
          Jason.encode!(%{"id" => "pay_3ds", "status" => "PENDING_AUTHENTICATION"})
        )
      end)

      att = attempt(%{provider_reference: "pay_3ds"})

      assert {:pending, %{provider_reference: "pay_3ds"}} =
               CyberSourceAdapter.query_charge(att, @credential)
    end

    test "returns {:pending} on AUTHORIZED_PENDING_REVIEW" do
      Req.Test.stub(:cybersource_http, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(
          200,
          Jason.encode!(%{"id" => "pay_review", "status" => "AUTHORIZED_PENDING_REVIEW"})
        )
      end)

      att = attempt(%{provider_reference: "pay_review"})

      assert {:pending, %{provider_reference: "pay_review"}} =
               CyberSourceAdapter.query_charge(att, @credential)
    end

    test "returns definite_failure on DECLINED" do
      Req.Test.stub(:cybersource_http, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(200, Jason.encode!(%{"id" => "pid", "status" => "DECLINED"}))
      end)

      att = attempt(%{provider_reference: "pid"})

      assert {:error, %{error_class: :definite_failure, response_code: "declined"}} =
               CyberSourceAdapter.query_charge(att, @credential)
    end

    test "returns definite_failure on INVALID_REQUEST" do
      Req.Test.stub(:cybersource_http, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(
          200,
          Jason.encode!(%{"id" => "pid", "status" => "INVALID_REQUEST"})
        )
      end)

      att = attempt(%{provider_reference: "pid"})

      assert {:error, %{error_class: :definite_failure, response_code: "invalid_request"}} =
               CyberSourceAdapter.query_charge(att, @credential)
    end

    test "returns indeterminate on 404" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Plug.Conn.send_resp(conn, 404, "")
      end)

      att = attempt(%{provider_reference: "unknown"})

      assert {:error, %{error_class: :indeterminate, response_code: "not_found"}} =
               CyberSourceAdapter.query_charge(att, @credential)
    end

    test "returns retryable_error on 503" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Plug.Conn.send_resp(conn, 503, "")
      end)

      att = attempt(%{provider_reference: "pid"})

      assert {:error, %{error_class: :retryable_error, response_code: "http_503"}} =
               CyberSourceAdapter.query_charge(att, @credential)
    end

    test "returns indeterminate on timeout" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Req.Test.transport_error(conn, :timeout)
      end)

      att = attempt(%{provider_reference: "pid"})

      assert {:error, %{error_class: :indeterminate, response_code: "timeout"}} =
               CyberSourceAdapter.query_charge(att, @credential)
    end

    test "returns indeterminate on network error" do
      Req.Test.stub(:cybersource_http, fn conn ->
        Req.Test.transport_error(conn, :econnrefused)
      end)

      att = attempt(%{provider_reference: "pid"})

      assert {:error, %{error_class: :indeterminate, response_code: "network_error"}} =
               CyberSourceAdapter.query_charge(att, @credential)
    end

    test "sends auth headers and no Digest header on GET" do
      Req.Test.stub(:cybersource_http, fn conn ->
        headers = Map.new(conn.req_headers)
        assert headers["v-c-merchant-id"] == "test_org_id"

        assert String.starts_with?(
                 headers["authorization"],
                 ~s(Signature keyid="test-key-id-1234")
               )

        # GET requests must NOT include a Digest header
        refute Map.has_key?(headers, "digest")

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(
          200,
          Jason.encode!(%{
            "id" => "pid",
            "status" => "AUTHORIZED",
            "processorInformation" => %{"approvalCode" => "000"}
          })
        )
      end)

      att = attempt(%{provider_reference: "pid"})
      assert {:ok, _} = CyberSourceAdapter.query_charge(att, @credential)
    end
  end
end
