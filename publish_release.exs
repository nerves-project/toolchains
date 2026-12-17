#!/usr/bin/env elixir

File.cd!(__DIR__)
tag = "v" <> String.trim(File.read!("VERSION"))

unless System.argv() in [[], [tag]], do: raise("Expected release tag #{tag}")

notes =
  "CHANGELOG.md"
  |> File.read!()
  |> String.split(~r/^## /m)
  |> Enum.find_value(fn section ->
    case String.split(section, "\n", parts: 2) do
      [^tag, notes] -> String.trim(notes)
      _ -> nil
    end
  end)

if notes in [nil, ""], do: raise("Missing changelog entry for #{tag}")

{config, _} = Code.eval_file("toolchain_config.exs")

files =
  for {target, _, _} <- config,
      dir = "nerves_toolchain_" <> String.replace(target, "-", "_"),
      {checksums, _} = Code.eval_file(Path.join(dir, "checksums.exs")),
      filename <- Enum.sort(Map.keys(checksums)) do
    Path.join(dir, filename)
  end

if files == [], do: raise("No release archives configured")

for file <- files, not File.regular?(file) do
  raise "Missing release archive #{file}; run bash download_artifacts.sh first"
end

args = [
  "release",
  "create",
  tag,
  "--repo",
  "nerves-project/toolchains",
  "--verify-tag",
  "--title",
  tag,
  "--notes",
  notes | files
]

{_, status} = System.cmd("gh", args, into: IO.stream(:stdio, :line))
System.halt(status)
