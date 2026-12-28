// SPDX-License-Identifier: GPL-3.0-or-later
using System.Reflection;
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Tests;

internal static class Fixtures
{
    public static string PKHeXRootPath => PKHeXRoot;

    private static string PKHeXRoot => typeof(Fixtures).Assembly.GetCustomAttributes<AssemblyMetadataAttribute>()
        .First(a => a.Key == "PKHeXRoot").Value!;

    /// <summary>Upstream sample, referenced through the PKHeX submodule.</summary>
    public static byte[] SunMoon => File.ReadAllBytes(Path.Combine(PKHeXRoot, "Tests/PKHeX.Core.Tests/TestData/SM Project 802.main"));

    /// <summary>
    /// Optional local test saves (see fixtures/EXTERNAL_FIXTURES.md). Not committed to the repository.
    /// Set GOLDPINS_TEST_SAVES to a local directory containing the expected relative paths.
    /// </summary>
    public static string? ExternalRoot
    {
        get
        {
            var env = Environment.GetEnvironmentVariable("GOLDPINS_TEST_SAVES");
            if (!string.IsNullOrWhiteSpace(env))
                return env;
            var fallback = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Work", "goldpins-test-saves");
            return Directory.Exists(fallback) ? fallback : null;
        }
    }

    public static bool RequireExternalSaves =>
        string.Equals(Environment.GetEnvironmentVariable("GOLDPINS_REQUIRE_EXTERNAL_SAVES"), "1", StringComparison.Ordinal);

    public static byte[]? External(string relativePath)
    {
        var root = ExternalRoot;
        if (string.IsNullOrWhiteSpace(root))
            return null;
        var path = Path.Combine(root, relativePath);
        return File.Exists(path) ? File.ReadAllBytes(path) : null;
    }

    public static bool HasExternal(string relativePath)
    {
        var root = ExternalRoot;
        return !string.IsNullOrWhiteSpace(root) && File.Exists(Path.Combine(root, relativePath));
    }

    public static JsonNode Ok(string envelope)
    {
        var o = JsonNode.Parse(envelope)!.AsObject();
        Assert.True(o["ok"]!.GetValue<bool>(), envelope);
        return o["result"]!;
    }

    public static string ErrorCodeOf(string envelope)
    {
        var o = JsonNode.Parse(envelope)!.AsObject();
        Assert.False(o["ok"]!.GetValue<bool>(), envelope);
        return o["error"]!["code"]!.GetValue<string>();
    }

    public static long Open(byte[] data, string module = "pokemon")
        => Ok(EngineApi.Open(data, module, null))["handle"]!.GetValue<long>();

    public static byte[] Serialize(long handle)
    {
        Ok(EngineApi.Serialize(handle, out var bytes));
        return bytes!;
    }
}

/// <summary>
/// Skips a test unless external save fixtures are present, or fails if GOLDPINS_REQUIRE_EXTERNAL_SAVES=1.
/// Pass relative paths that must exist (all of them by default, or any one when <see cref="AnyOf"/> is true).
/// </summary>
[AttributeUsage(AttributeTargets.Method)]
internal sealed class ExternalFixtureFactAttribute : FactAttribute
{
    public ExternalFixtureFactAttribute(params string[] requiredPaths)
        : this(anyOf: false, requiredPaths) { }

    public ExternalFixtureFactAttribute(bool anyOf, params string[] requiredPaths)
    {
        if (Fixtures.RequireExternalSaves)
            return;
        if (requiredPaths.Length == 0)
            return;
        bool present = anyOf
            ? requiredPaths.Any(Fixtures.HasExternal)
            : requiredPaths.All(Fixtures.HasExternal);
        if (!present)
            Skip = $"External fixture(s) missing ({string.Join(", ", requiredPaths)}). Set GOLDPINS_TEST_SAVES; see fixtures/EXTERNAL_FIXTURES.md.";
    }
}

/// <summary>Skips unless GOLDPINS_REAL_SAVES points to an existing folder with .sav/.srm files.</summary>
[AttributeUsage(AttributeTargets.Method)]
internal sealed class RealSavesFactAttribute : FactAttribute
{
    public RealSavesFactAttribute()
    {
        if (Fixtures.RequireExternalSaves)
            return;
        var dir = Environment.GetEnvironmentVariable("GOLDPINS_REAL_SAVES");
        if (string.IsNullOrWhiteSpace(dir) || !Directory.Exists(dir) ||
            !Directory.GetFiles(dir).Any(f => f.EndsWith(".sav", StringComparison.OrdinalIgnoreCase) || f.EndsWith(".srm", StringComparison.OrdinalIgnoreCase)))
            Skip = "GOLDPINS_REAL_SAVES is not set to a folder containing .sav/.srm files; see fixtures/EXTERNAL_FIXTURES.md.";
    }
}

/// <summary>
/// Tests that switch the engine language, and tests whose results contain localized text (country names,
/// form names), run one after another: the language is process-wide.
/// </summary>
[CollectionDefinition(Name)]
public sealed class EngineLanguage
{
    public const string Name = "Engine language";
}
