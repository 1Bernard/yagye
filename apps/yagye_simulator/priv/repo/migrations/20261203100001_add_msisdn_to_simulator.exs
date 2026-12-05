defmodule Simulator.Repo.Migrations.AddMsisdnToSimulator do
  use Ecto.Migration

  def change do
    alter table(:gw_charges) do
      add :msisdn, :string, size: 20
    end

    alter table(:gw_settlement_lines) do
      add :msisdn, :string, size: 20
    end
  end
end
