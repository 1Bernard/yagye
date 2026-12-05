defmodule YagyeCore.Release do
  @moduledoc false

  # Used by Ecto.Migrator in production releases where Mix is not available.
  # Called from docker-compose and deployment entrypoints:
  #
  #   /app/bin/yagye_core eval "YagyeCore.Release.migrate()"

  @app :yagye_core

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  def seed do
    load_app()
    # Disable the HTTP endpoint so this eval doesn't conflict with the running server.
    Application.put_env(:yagye_core, YagyeCoreWeb.Endpoint, server: false)
    {:ok, _} = Application.ensure_all_started(@app)
    seed_path = Path.join([:code.priv_dir(@app), "repo", "seeds.exs"])
    Code.eval_file(seed_path)
  end

  defp repos, do: Application.fetch_env!(@app, :ecto_repos)
  defp load_app, do: Application.load(@app)
end
