// SPDX-License-Identifier: GPL-3.0-or-later
using System.Reflection;
using System.Text.Json;
using System.Text.Json.Nodes;
using Goldpins.Engine.Modules.Generic;
using Goldpins.Engine.Modules.Pokemon;

namespace Goldpins.Engine.Host;

/// <summary>
/// Managed entry points behind the C ABI. Every method returns a JSON envelope:
/// <c>{"ok":true,"result":…}</c> or <c>{"ok":false,"error":{"code":…,"message":…}}</c>.
/// </summary>
public static class EngineApi
{
    public const int AbiVersion = 1;

    private static readonly IModule[] Modules = [new PokemonModule(), new RawModule()];
    private static readonly Dictionary<long, ISession> Sessions = [];
    private static readonly Lock SessionLock = new();
    private static long _nextHandle;

    public static string Version() => Run(() => new JsonObject
    {
        ["facade_version"] = typeof(EngineApi).Assembly.GetName().Version?.ToString(3),
        ["abi_version"] = AbiVersion,
        ["edition"] = SupportedGames.Edition,
        ["upstream_commit"] = Metadata("UpstreamCommit"),
        ["upstream_version"] = typeof(PKHeX.Core.SaveFile).Assembly.GetName().Version?.ToString(3),
        ["packs"] = new JsonArray(),
    });

    public static string ListModules() => Run(() =>
    {
        var list = new JsonArray();
        foreach (var m in Modules)
        {
            list.Add((JsonNode)new JsonObject
            {
                ["id"] = m.Id,
                ["display_name"] = m.DisplayName,
                ["systems"] = new JsonArray([.. m.Systems.Select(s => JsonValue.Create(s))]),
                ["capabilities"] = m.Capabilities.ToJson(),
            });
        }
        return list;
    });

    public static string Identify(ReadOnlyMemory<byte> data, string? hintsJson) => Run(() =>
    {
        var hints = Hints.Parse(ParseOrNull(hintsJson));
        var all = new List<Candidate>();
        foreach (var m in Modules)
            all.AddRange(m.Identify(data, hints));
        all.Sort((a, b) => b.Confidence.CompareTo(a.Confidence));
        return new JsonArray([.. all.Select(c => c.ToJson())]);
    });

    public static string Open(byte[] data, string module, string? hintsJson) => Run(() =>
    {
        var m = Array.Find(Modules, z => z.Id == module)
            ?? throw new EngineException(ErrorCode.InvalidRequest, $"Unknown module '{module}'.");
        var session = m.Open(data, Hints.Parse(ParseOrNull(hintsJson)));
        long handle;
        lock (SessionLock)
        {
            handle = ++_nextHandle;
            Sessions[handle] = session;
        }
        return new JsonObject { ["handle"] = handle, ["summary"] = session.Summary() };
    });

    public static string Close(long handle) => Run(() =>
    {
        ISession? s;
        lock (SessionLock)
            Sessions.Remove(handle, out s);
        s?.Dispose();
        return new JsonObject { ["closed"] = s is not null };
    });

    public static string Call(long handle, string requestJson) => Run(() =>
    {
        if (ParseOrNull(requestJson) is not JsonObject req || req["op"] is null)
            throw new EngineException(ErrorCode.InvalidRequest, "Request must be a JSON object with an 'op'.");
        var session = Get(handle);
        if (req["op"]!.GetValue<string>() == "summary")
            return session.Summary();
        return session.Call(req);
    });

    /// <summary>Serializes the session. <paramref name="output"/> is set only on success.</summary>
    public static string Serialize(long handle, out byte[]? output)
    {
        byte[]? result = null;
        var json = Run(() =>
        {
            result = Get(handle).Serialize();
            return new JsonObject { ["size"] = result.Length };
        });
        output = result;
        return json;
    }

    public static string SetLanguage(string code) => Run(() =>
    {
        var lang = Languages.Resolve(code);
        PKHeX.Core.GameInfo.CurrentLanguage = lang;
        PKHeX.Core.GameInfo.Strings = PKHeX.Core.GameInfo.GetStrings(lang);
        return new JsonObject { ["language"] = lang };
    });

    private static ISession Get(long handle)
    {
        lock (SessionLock)
        {
            return Sessions.TryGetValue(handle, out var s) ? s
                : throw new EngineException(ErrorCode.InvalidRequest, $"Unknown handle {handle}.");
        }
    }

    private static JsonNode? ParseOrNull(string? json)
    {
        if (string.IsNullOrWhiteSpace(json))
            return null;
        try { return JsonNode.Parse(json); }
        catch (JsonException e) { throw new EngineException(ErrorCode.InvalidRequest, e.Message); }
    }

    private static string? Metadata(string key)
    {
        foreach (var a in typeof(EngineApi).Assembly.GetCustomAttributes<AssemblyMetadataAttribute>())
        {
            if (a.Key == key)
                return string.IsNullOrEmpty(a.Value) ? null : a.Value;
        }
        return null;
    }

    internal static string Run(Func<JsonNode?> body)
    {
        JsonObject envelope;
        try
        {
            envelope = new JsonObject { ["ok"] = true, ["result"] = body() };
        }
        catch (EngineException e)
        {
            envelope = Error(e.Code, e.Message);
        }
        catch (Exception e)
        {
            envelope = Error(ErrorCode.Internal, $"{e.GetType().Name}: {e.Message}");
        }
        return envelope.ToJsonString();
    }

    private static JsonObject Error(string code, string message) => new()
    {
        ["ok"] = false,
        ["error"] = new JsonObject { ["code"] = code, ["message"] = message },
    };
}

/// <summary>Maps app locale codes to upstream game-text languages.</summary>
public static class Languages
{
    public static string Resolve(string code)
    {
        var c = code.Replace('_', '-').ToLowerInvariant();
        return c switch
        {
            "zh" or "zh-hans" or "zh-cn" or "zh-sg" => "zh-Hans",
            "zh-hant" or "zh-tw" or "zh-hk" or "zh-mo" => "zh-Hant",
            "es-419" => "es-419",
            _ when PKHeX.Core.GameLanguage.IsLanguageValid(c) => c,
            _ when c.Length > 2 && PKHeX.Core.GameLanguage.IsLanguageValid(c[..2]) => c[..2],
            _ => PKHeX.Core.GameLanguage.DefaultLanguage,
        };
    }
}
