# Checks, in the real release, that many Participants writing to the database
# within a few seconds doesn't cause "database is locked" errors (issue #91).
# It calls the database code directly, with no browsers or LiveViews, so it
# shows what the database can take, not what the whole app can.
#
# Votes don't exist yet, so each Participant does two writes like the ones a
# Vote might use: a Reaction, then an insert in an immediate transaction.
#
# It uses its own container with fly.toml's limits (one CPU, 512 MB, pool of 2)
# and a throwaway database. From this folder, with the image built:
#
#   docker run --rm --cpus=1 --cpuset-cpus=0 --memory=512m \
#     -e POOL_SIZE=2 -e DATABASE_PATH=/tmp/load.db -e PHX_HOST=localhost \
#     -e SECRET_KEY_BASE="$(openssl rand -hex 64)" -e ADMIN_PASSWORD=local-only \
#     -e RESEND_API_KEY=fake -e ERL_FLAGS='+MBas aobf +MHas aobf' \
#     -e PARTICIPANTS=500 -e WINDOW_SECONDS=3 -e ROUNDS=10 \
#     speechwave-loadtest /app/bin/speechwave eval "$(cat db_write_load.exs)"
#
# The errors are intermittent, so one clean round proves nothing. Takes about
# ROUNDS x WINDOW_SECONDS seconds.
alias Speechwave.{Accounts, Reactions, Repo, Talks}
alias Speechwave.Reactions.Reaction

env = fn name, default -> String.to_integer(System.get_env(name, default)) end
participants = env.("PARTICIPANTS", "500")
window_ms = env.("WINDOW_SECONDS", "3") * 1000
rounds = env.("ROUNDS", "10")

Logger.configure(level: :error)
Speechwave.Release.migrate()
{:ok, _} = Application.ensure_all_started(:speechwave)

user = Repo.insert!(%Accounts.User{email: "load@example.com"})
scope = Accounts.Scope.for_user(user)
{:ok, talk} = Talks.create_talk(scope, %{title: "Load", slug: "load"})
{:ok, session} = Talks.start_session(talk)

timed = fn fun ->
  started = System.monotonic_time(:microsecond)

  result =
    try do
      case fun.() do
        :ok -> :ok
        {:ok, _} -> :ok
        {:error, reason} -> reason
      end
    rescue
      e ->
        {e.__struct__,
         e |> Exception.message() |> String.split("\n") |> hd() |> String.slice(0, 60)}
    end

  {result, (System.monotonic_time(:microsecond) - started) / 1000}
end

participant = fn ->
  Process.sleep(:rand.uniform(window_ms))
  reaction = timed.(fn -> Reactions.record_reaction(talk.id, "🔥", 1, Ecto.UUID.generate()) end)

  transaction =
    timed.(fn ->
      Repo.transact(
        fn ->
          %Reaction{talk_session_id: session.id}
          |> Reaction.changeset(%{emoji: "🔥", slide_number: 1})
          |> Repo.insert()
        end,
        mode: :immediate
      )
    end)

  {reaction, transaction}
end

results =
  Enum.flat_map(1..rounds, fn _ ->
    1..participants
    |> Enum.map(fn _ -> Task.async(participant) end)
    |> Task.await_many(:infinity)
  end)

IO.puts(
  "schedulers=#{System.schedulers_online()} participants=#{participants} " <>
    "window=#{window_ms}ms rounds=#{rounds}"
)

for {label, index} <- [{"reaction", 0}, {"transaction", 1}] do
  writes = Enum.map(results, &elem(&1, index))
  times = writes |> Enum.map(&elem(&1, 1)) |> Enum.sort()
  at = fn q -> times |> Enum.at(trunc((length(times) - 1) * q)) |> Float.round(1) end

  IO.puts(
    "#{label}: #{inspect(Enum.frequencies_by(writes, &elem(&1, 0)))} " <>
      "p50=#{at.(0.5)}ms p99=#{at.(0.99)}ms max=#{at.(1.0)}ms"
  )
end

# The release's `eval` can otherwise end before the output is written.
IO.puts("done")
