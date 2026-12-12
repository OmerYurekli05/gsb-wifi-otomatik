' GSB-Baslat.vbs - Bir GSB scriptini konsol penceresi acmadan baslatir.
' Kullanim: wscript.exe GSB-Baslat.vbs GSB-Baglan.ps1
' (Windows 11'de kisayoldan gizli PowerShell baslatinca Windows Terminal devri
'  sureci oldurebiliyor; wscript pencere acmadigi icin bu sorun olmaz.)
Option Explicit
Dim sh, fso, dir, scriptName, cmd
If WScript.Arguments.Count < 1 Then WScript.Quit 1
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
scriptName = WScript.Arguments(0)
cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & dir & "\" & scriptName & """"
sh.Run cmd, 0, False
