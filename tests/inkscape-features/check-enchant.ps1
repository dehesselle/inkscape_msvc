<#
.SYNOPSIS
    Check enchant in an Inkscape prefix: load <Prefix>\bin\enchant-2.dll, list
    the dictionaries its providers offer and spell-check two words.

.DESCRIPTION
    Called by tests\run-inkscape-features.ps1 in a process of its own, because
    the DLLs stay loaded. enchant finds its providers in lib\enchant-2 relative
    to its DLL; the winspell provider asks the Windows spell checker. Exits 0
    when "house" is correct and "hosue" is not in -Language.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Prefix,
    [string]$Language = 'en_US'
)

$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class EnchantCheck {
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern IntPtr LoadLibraryExW(string path, IntPtr file, uint flags);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    public delegate void DictDescribeFn(IntPtr tag, IntPtr name, IntPtr desc, IntPtr file, IntPtr data);

    [DllImport("enchant-2.dll", CallingConvention = CallingConvention.Cdecl)]
    public static extern IntPtr enchant_broker_init();
    [DllImport("enchant-2.dll", CallingConvention = CallingConvention.Cdecl)]
    public static extern void enchant_broker_list_dicts(IntPtr broker, DictDescribeFn fn, IntPtr data);
    [DllImport("enchant-2.dll", CallingConvention = CallingConvention.Cdecl)]
    public static extern IntPtr enchant_broker_request_dict(IntPtr broker, [MarshalAs(UnmanagedType.LPStr)] string tag);
    [DllImport("enchant-2.dll", CallingConvention = CallingConvention.Cdecl)]
    public static extern IntPtr enchant_broker_get_error(IntPtr broker);
    [DllImport("enchant-2.dll", CallingConvention = CallingConvention.Cdecl)]
    public static extern int enchant_dict_check(IntPtr dict, [MarshalAs(UnmanagedType.LPStr)] string word, IntPtr len);

    public static List<string> ListDicts(IntPtr broker) {
        var dicts = new List<string>();
        DictDescribeFn fn = (tag, name, desc, file, data) =>
            dicts.Add(Marshal.PtrToStringAnsi(tag) + " (" + Marshal.PtrToStringAnsi(name) + ")");
        enchant_broker_list_dicts(broker, fn, IntPtr.Zero);
        GC.KeepAlive(fn);
        return dicts;
    }
}
'@

$dll = Join-Path (Resolve-Path $Prefix).Path 'bin\enchant-2.dll'
# Load it by path with the DLLs next to it; the DllImports then bind to it.
if ([EnchantCheck]::LoadLibraryExW($dll, [IntPtr]::Zero, 8) -eq [IntPtr]::Zero) {   # LOAD_WITH_ALTERED_SEARCH_PATH
    Write-Host "cannot load $dll (error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))"
    exit 1
}
$broker = [EnchantCheck]::enchant_broker_init()
$dicts = [EnchantCheck]::ListDicts($broker)
Write-Host "dictionaries: $($dicts.Count) ($(($dicts | Select-Object -First 8) -join ', '))"
$dict = [EnchantCheck]::enchant_broker_request_dict($broker, $Language)
if ($dict -eq [IntPtr]::Zero) {
    $err = [Runtime.InteropServices.Marshal]::PtrToStringAnsi([EnchantCheck]::enchant_broker_get_error($broker))
    Write-Host "no dictionary for ${Language}: $err"
    exit 1
}
$good = [EnchantCheck]::enchant_dict_check($dict, 'house', [IntPtr](-1))
$bad = [EnchantCheck]::enchant_dict_check($dict, 'hosue', [IntPtr](-1))
Write-Host "${Language}: check('house') = $good, check('hosue') = $bad (0: correct, 1: misspelled)"
if ($good -eq 0 -and $bad -gt 0) { exit 0 }
exit 1
