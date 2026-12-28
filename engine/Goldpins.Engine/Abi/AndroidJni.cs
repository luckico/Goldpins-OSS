// SPDX-License-Identifier: GPL-3.0-or-later
#if GOLDPINS_ANDROID
using System.Runtime.InteropServices;

namespace Goldpins.Engine.Abi;

/// <summary>
/// On Android, .NET cryptography (used upstream for save signatures and hashes) runs on the
/// platform's Java crypto and needs the JavaVM. The app loads this library with
/// System.loadLibrary so the VM calls JNI_OnLoad before any engine call.
/// </summary>
public static unsafe partial class AndroidJni
{
    [LibraryImport("libSystem.Security.Cryptography.Native.Android", EntryPoint = "AndroidCryptoNative_InitLibraryOnLoad")]
    private static partial int InitCrypto(nint vm, nint reserved);

    [UnmanagedCallersOnly(EntryPoint = "JNI_OnLoad")]
    public static int OnLoad(nint vm, nint reserved) => InitCrypto(vm, reserved);
}
#endif
