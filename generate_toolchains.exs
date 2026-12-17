#!/usr/bin/env elixir

defmodule ToolchainGenerator do
  @moduledoc false

  @required_hosts ~w(darwin_arm linux_aarch64 linux_x86_64)
  @legacy_hosts %{"mingw_x86_64" => "win_x86_64"}

  def run(args) do
    version = "VERSION" |> File.read!() |> String.trim()
    packages = load_packages!(version)

    case args do
      [] ->
        Enum.each(packages, &generate_package(&1, version))

      ["--artifacts" | targets] ->
        packages
        |> select_packages(targets)
        |> Enum.each(fn package ->
          generate_package(package, version)

          {checksums, _} = Code.eval_file(Path.join(package.app_name, "checksums.exs"))

          for %{url: url, filename: filename} <- package.archives do
            download_archive!(
              url,
              Path.join(package.app_name, filename),
              Map.fetch!(checksums, filename)
            )
          end
        end)

      _ ->
        raise "Usage: elixir generate_toolchains.exs [--artifacts [TARGET ...]]"
    end
  end

  defp load_packages!(version) do
    %{"schema_version" => 1, "base_url" => base_url, "toolchains" => entries} =
      "toolchains.json" |> File.read!() |> JSON.decode!()

    {config, _} = Code.eval_file("toolchain_config.exs")
    targets = Enum.map(config, &elem(&1, 0))

    if targets != Enum.uniq(targets), do: raise("Duplicate targets in toolchain_config.exs")

    Enum.map(config, fn {target, gcc, release} ->
      target_tuple = String.replace(target, "-", "_")
      app_name = "nerves_toolchain_#{target_tuple}"

      module_name =
        "NervesToolchain" <> Enum.map_join(String.split(target, "-"), &String.capitalize/1)

      matches =
        for %{"key" => key, "sha256" => sha256} <- entries,
            basename = Path.basename(key),
            [^target, components, ^release, host_archive] <- [String.split(basename, "--")],
            String.starts_with?(components, "gcc-#{gcc}-") do
          {components, basename, host_archive, sha256}
        end

      selection = "#{target}, GCC #{gcc}, builder release #{release}"

      components =
        case matches |> Enum.map(&elem(&1, 0)) |> Enum.uniq() do
          [components] -> components
          [] -> raise "No archives in toolchains.json for #{selection}"
          _ -> raise "Conflicting component versions in toolchains.json for #{selection}"
        end

      [_, ^gcc, libc, libc_version, headers] =
        Regex.run(~r/^gcc-([\d.]+)-(glibc|musl)-([\d.]+)-linux-([\d.]+)$/, components)

      toolchain_source = "#{target}--#{components}--#{release}--\n"

      # Match the Nerves v1 checksum for ["TOOLCHAIN_SOURCE"].
      fingerprint =
        :crypto.hash(:sha256, :crypto.hash(:sha256, toolchain_source))
        |> Base.encode16()
        |> binary_part(0, 7)

      archives =
        Enum.map(matches, fn {_, basename, host_archive, sha256} ->
          host = String.replace_suffix(host_archive, ".tar.xz", "")

          unless String.ends_with?(host_archive, ".tar.xz") and
                   host in (@required_hosts ++ ~w(darwin_x86_64 mingw_x86_64)) and
                   Regex.match?(~r/\A[0-9a-f]{64}\z/, sha256) do
            raise "Invalid archive name, host, or SHA256 for #{basename}"
          end

          legacy_host = Map.get(@legacy_hosts, host, host)

          %{
            host: host,
            url: URI.merge(base_url, basename) |> URI.to_string(),
            filename: "#{app_name}-#{legacy_host}-#{version}-#{fingerprint}.tar.xz",
            sha256: sha256
          }
        end)

      hosts = Enum.map(archives, & &1.host)

      if hosts != Enum.uniq(hosts) or @required_hosts -- hosts != [] do
        raise "Missing or duplicate hosts for #{selection}: #{Enum.join(hosts, ", ")}"
      end

      %{
        target: target,
        target_tuple: target_tuple,
        app_name: app_name,
        module_name: module_name,
        toolchain_source: toolchain_source,
        archives: Enum.sort_by(archives, & &1.filename),
        gcc: gcc,
        libc: libc,
        libc_version: libc_version,
        headers: headers
      }
    end)
  end

  defp generate_package(package, version) do
    dir = package.app_name
    File.mkdir_p!(Path.join(dir, "lib"))
    File.cp!("template/LICENSE", Path.join(dir, "LICENSE"))
    File.write!(Path.join(dir, "TOOLCHAIN_SOURCE"), package.toolchain_source)

    assigns = Map.put(package, :version, version)

    for {template, output} <- [
          {"mix.exs", "mix.exs"},
          {"README.md", "README.md"},
          {"lib/package_name.ex", "lib/#{dir}.ex"}
        ] do
      content = EEx.eval_file("template/#{template}.eex", assigns: assigns)
      File.write!(Path.join(dir, output), content)
    end

    checksums = Map.new(package.archives, &{&1.filename, &1.sha256})

    formatted =
      checksums
      |> inspect(pretty: true, limit: :infinity, width: 98)
      |> Code.format_string!()

    File.write!(Path.join(dir, "checksums.exs"), [formatted, "\n"])
    IO.puts("Generated #{dir}")
  end

  defp select_packages(packages, []), do: packages

  defp select_packages(packages, targets) do
    Enum.map(Enum.uniq(targets), fn target ->
      Enum.find(packages, &(&1.target == target)) || raise "Unknown target: #{target}"
    end)
  end

  defp download_archive!(url, path, sha256) do
    unless File.regular?(path) and file_sha256(path) == sha256 do
      temporary = path <> ".part"

      try do
        args = ["--fail", "--silent", "--show-error", "--location", "--retry", "3"]
        {_, status} = System.cmd("curl", args ++ ["--output", temporary, url])
        if status != 0, do: raise("curl failed (#{status}): #{url}")
        if file_sha256(temporary) != sha256, do: raise("Archive SHA256 mismatch: #{url}")
        File.rename!(temporary, path)
      after
        File.rm(temporary)
      end
    end

    IO.puts(path)
  end

  defp file_sha256(path) do
    path
    |> File.stream!(1_048_576)
    |> Enum.reduce(:crypto.hash_init(:sha256), &:crypto.hash_update(&2, &1))
    |> :crypto.hash_final()
    |> Base.encode16(case: :lower)
  end
end

ToolchainGenerator.run(System.argv())
