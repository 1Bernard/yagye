defmodule YagyeCheckout.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    OpentelemetryBandit.setup()
    OpentelemetryPhoenix.setup(adapter: :bandit)

    children = [
      {Phoenix.PubSub, name: YagyeCheckout.PubSub},
      YagyeCheckoutWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: YagyeCheckout.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    YagyeCheckoutWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
