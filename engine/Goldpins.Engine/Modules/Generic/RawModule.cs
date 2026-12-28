// SPDX-License-Identifier: GPL-3.0-or-later
using System.Security.Cryptography;
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Modules.Generic;

/// <summary>
/// Read-only fallback that opens any file as raw bytes, so no save is unopenable (technical design §12.1).
/// </summary>
public sealed class RawModule : IModule
{
    public const string ModuleId = "raw";
    public string Id => ModuleId;
    public string DisplayName => "Raw save";
    public IReadOnlyList<string> Systems => ["*"];
    public Capabilities Capabilities => Capabilities.Read;

    public IReadOnlyList<Candidate> Identify(ReadOnlyMemory<byte> data, Hints hints)
        => data.Length == 0 ? [] : [new Candidate(Id, "raw", 0.01, "any_file")];

    public ISession Open(byte[] data, Hints hints)
    {
        if (data.Length == 0)
            throw new EngineException(ErrorCode.CorruptSave, "Empty file.");
        return new RawSession((byte[])data.Clone());
    }

    private sealed class RawSession(byte[] data) : ISession
    {
        public string ModuleId => RawModule.ModuleId;
        public Capabilities Capabilities => Capabilities.Read;

        public JsonObject Summary() => new()
        {
            ["module"] = ModuleId,
            ["game"] = "raw",
            ["size"] = data.Length,
            ["sha256"] = Convert.ToHexStringLower(SHA256.HashData(data)),
            ["issues"] = new JsonArray(),
            ["capabilities"] = Capabilities.ToJson(),
        };

        public JsonNode Call(JsonObject request)
        {
            var op = request["op"]?.GetValue<string>();
            if (op != "read")
                throw new EngineException(ErrorCode.NotAvailable, $"Operation '{op}' is not available for raw saves.");
            int offset = request["offset"]?.GetValue<int>() ?? 0;
            int length = request["length"]?.GetValue<int>() ?? 256;
            if (offset < 0 || length < 0 || length > 0x10000 || offset > data.Length)
                throw new EngineException(ErrorCode.InvalidRequest, "Range out of bounds.");
            length = Math.Min(length, data.Length - offset);
            return new JsonObject { ["offset"] = offset, ["hex"] = Convert.ToHexStringLower(data, offset, length) };
        }

        public byte[] Serialize() => (byte[])data.Clone();

        public void Dispose() { }
    }
}
