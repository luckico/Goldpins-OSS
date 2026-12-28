// SPDX-License-Identifier: GPL-3.0-or-later
using PKHeX.Core;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Game display names. Upstream names most versions in every language; Colosseum and XD share one entry
/// ("Colosseum/XD"), which is split here, and the few versions upstream leaves unnamed keep their original title.
/// </summary>
internal static class GameNames
{
    public static string Of(GameVersion version)
    {
        switch (version)
        {
            case GameVersion.COLO or GameVersion.XD:
            {
                var both = GameInfo.GetVersionName(GameVersion.CXD);
                var slash = both.IndexOf('/');
                if (slash > 0)
                    return version == GameVersion.COLO ? both[..slash] : both[(slash + 1)..];
                return version == GameVersion.COLO ? "Colosseum" : "XD";
            }
            case GameVersion.RSBOX:
                return "Box Ruby & Sapphire";
            case GameVersion.Stadium:
                return "Stadium";
            case GameVersion.Stadium2:
                return "Stadium 2";
            case GameVersion.StadiumJ:
                return "Stadium (JP)";
            default:
                return GameInfo.GetVersionName(version);
        }
    }
}
