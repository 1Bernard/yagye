defmodule YagyeCheckoutWeb.ReceiptController do
  @moduledoc false

  use Phoenix.Controller, formats: [:html]

  alias YagyeCheckout.CoreClient

  def show(conn, %{"public_id" => public_id}) do
    case CoreClient.get_receipt(public_id) do
      {:ok, receipt} ->
        conn
        |> put_layout(false)
        |> put_status(:ok)
        |> render(:show, receipt: receipt)

      {:error, _} ->
        conn
        |> put_layout(false)
        |> put_status(:not_found)
        |> text("Receipt not found.")
    end
  end
end
