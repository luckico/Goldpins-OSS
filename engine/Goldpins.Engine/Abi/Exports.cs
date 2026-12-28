// SPDX-License-Identifier: GPL-3.0-or-later
using System.Runtime.InteropServices;
using System.Text;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Abi;

/// <summary>
/// C ABI (technical design §4.1). Strings are NUL-terminated UTF-8. Every returned pointer is
/// allocated here and must be released with <c>sp_free</c>.
/// </summary>
public static unsafe class Exports
{
    [UnmanagedCallersOnly(EntryPoint = "sp_version")]
    public static byte* Version() => Out(EngineApi.Version());

    // Never called: tool/verify_edition.py reads the edition of a packaged library from this symbol.
#if GOLDPINS_SWITCH
    [UnmanagedCallersOnly(EntryPoint = "goldpins_edition_full")]
#else
    [UnmanagedCallersOnly(EntryPoint = "goldpins_edition_store")]
#endif
    public static void Edition() { }

    [UnmanagedCallersOnly(EntryPoint = "sp_list_modules")]
    public static byte* ListModules() => Out(EngineApi.ListModules());

    [UnmanagedCallersOnly(EntryPoint = "sp_identify")]
    public static byte* Identify(byte* data, int len, byte* hintsJson)
        => Guard(() => EngineApi.Identify(Bytes(data, len), In(hintsJson)));

    [UnmanagedCallersOnly(EntryPoint = "sp_open")]
    public static byte* Open(byte* data, int len, byte* module, byte* hintsJson)
        => Guard(() => EngineApi.Open(Bytes(data, len), In(module) ?? "", In(hintsJson)));

    [UnmanagedCallersOnly(EntryPoint = "sp_close")]
    public static byte* Close(long handle) => Out(EngineApi.Close(handle));

    [UnmanagedCallersOnly(EntryPoint = "sp_call")]
    public static byte* Call(long handle, byte* requestJson)
        => Guard(() => EngineApi.Call(handle, In(requestJson) ?? ""));

    /// <summary>On success, <paramref name="outData"/>/<paramref name="outLen"/> receive the save bytes (free with sp_free).</summary>
    [UnmanagedCallersOnly(EntryPoint = "sp_serialize")]
    public static byte* Serialize(long handle, byte** outData, int* outLen)
    {
        *outData = null;
        *outLen = 0;
        return Guard(() =>
        {
            var json = EngineApi.Serialize(handle, out var bytes);
            if (bytes is not null)
            {
                var p = (byte*)NativeMemory.Alloc((nuint)Math.Max(bytes.Length, 1));
                bytes.CopyTo(new Span<byte>(p, bytes.Length));
                *outData = p;
                *outLen = bytes.Length;
            }
            return json;
        });
    }

    [UnmanagedCallersOnly(EntryPoint = "sp_set_language")]
    public static byte* SetLanguage(byte* code) => Guard(() => EngineApi.SetLanguage(In(code) ?? "en"));

    [UnmanagedCallersOnly(EntryPoint = "sp_free")]
    public static void Free(void* p) => NativeMemory.Free(p);

    private static byte* Guard(Func<string> f)
    {
        string json;
        try { json = f(); }
        catch (Exception e) { json = EngineApi.Run(() => throw new EngineException(ErrorCode.Internal, e.Message)); }
        return Out(json);
    }

    private static byte[] Bytes(byte* data, int len)
    {
        if (len < 0 || (data is null && len > 0))
            throw new EngineException(ErrorCode.InvalidRequest, "Invalid buffer.");
        return len == 0 ? [] : new ReadOnlySpan<byte>(data, len).ToArray();
    }

    private static string? In(byte* s) => s is null ? null : Marshal.PtrToStringUTF8((nint)s);

    private static byte* Out(string s)
    {
        int n = Encoding.UTF8.GetByteCount(s);
        var p = (byte*)NativeMemory.Alloc((nuint)n + 1);
        Encoding.UTF8.GetBytes(s, new Span<byte>(p, n));
        p[n] = 0;
        return p;
    }
}
