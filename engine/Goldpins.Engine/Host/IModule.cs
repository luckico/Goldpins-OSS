// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;

namespace Goldpins.Engine.Host;

/// <summary>Context supplied by the caller (Kinkan or the file picker). All fields optional.</summary>
/// <para><c>Entry</c> picks one save inside a container that holds several (a GameCube memory card).</para>
public sealed record Hints(string? System = null, string? RomSha256 = null, string? Serial = null, string? FileName = null, string? Entry = null)
{
    public static Hints Parse(JsonNode? node)
    {
        if (node is not JsonObject o)
            return new Hints();
        return new Hints(Str(o, "system"), Str(o, "rom_sha256"), Str(o, "serial"), Str(o, "file_name"), Str(o, "entry"));
    }

    private static string? Str(JsonObject o, string key) => o[key] is JsonValue v && v.TryGetValue(out string? s) ? s : null;
}

/// <summary>
/// One way a module could open a save. Higher confidence wins. <c>Entry</c> is passed back as a hint;
/// <c>Title</c> is the game's display name in the engine language.
/// </summary>
public sealed record Candidate(string Module, string Game, double Confidence, string Reason, string? Entry = null, string? Title = null)
{
    public JsonObject ToJson()
    {
        var o = new JsonObject
        {
            ["module"] = Module,
            ["game"] = Game,
            ["confidence"] = Confidence,
            ["reason"] = Reason,
        };
        if (Entry is not null)
            o["entry"] = Entry;
        if (Title is not null)
            o["title"] = Title;
        return o;
    }
}

[Flags]
public enum Capabilities
{
    None = 0,
    Read = 1,
    Edit = 2,
    Legality = 4,
    Cheats = 8,
    Convert = 16,
}

/// <summary>A save editor module (technical design §12.1).</summary>
public interface IModule
{
    string Id { get; }
    string DisplayName { get; }
    IReadOnlyList<string> Systems { get; }
    Capabilities Capabilities { get; }

    /// <summary>Returns zero or more candidates. Must not throw for unrecognized input.</summary>
    IReadOnlyList<Candidate> Identify(ReadOnlyMemory<byte> data, Hints hints);

    /// <summary>Opens the save. Throws <see cref="EngineException"/> when it cannot.</summary>
    ISession Open(byte[] data, Hints hints);
}

/// <summary>An open save. Used by one thread at a time.</summary>
public interface ISession : IDisposable
{
    string ModuleId { get; }
    Capabilities Capabilities { get; }
    JsonObject Summary();
    JsonNode Call(JsonObject request);

    /// <summary>Produces the new save bytes. Implementations self-check before returning.</summary>
    byte[] Serialize();
}

public static class CapabilitiesExtensions
{
    public static JsonObject ToJson(this Capabilities c) => new()
    {
        ["read"] = c.HasFlag(Capabilities.Read),
        ["edit"] = c.HasFlag(Capabilities.Edit),
        ["legality"] = c.HasFlag(Capabilities.Legality),
        ["cheats"] = c.HasFlag(Capabilities.Cheats),
        ["convert"] = c.HasFlag(Capabilities.Convert),
    };
}
