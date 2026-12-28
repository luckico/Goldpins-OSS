// SPDX-License-Identifier: GPL-3.0-or-later
namespace Goldpins.Engine.Host;

/// <summary>Stable error codes returned across the C ABI (technical design §4.2).</summary>
public static class ErrorCode
{
    public const string UnsupportedSave = "unsupported_save";
    public const string CorruptSave = "corrupt_save";
    public const string BadChecksum = "bad_checksum";
    public const string InvalidRequest = "invalid_request";
    public const string NotAvailable = "not_available";
    /// <summary>The file holds several saves; pass one candidate's <c>entry</c> as a hint.</summary>
    public const string MultipleSaves = "multiple_saves";
    public const string SerializeSelfCheckFailed = "serialize_selfcheck_failed";
    public const string Internal = "internal";
}

/// <summary>Expected failure with a stable code. Anything else maps to <see cref="ErrorCode.Internal"/>.</summary>
public sealed class EngineException(string code, string message) : Exception(message)
{
    public string Code { get; } = code;
}
