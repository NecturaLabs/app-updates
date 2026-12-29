# Installs the Jarvis client b5532.
& {
    $ErrorActionPreference = 'Stop'
    # Windows PowerShell draws a bar that makes a download many times slower.
    $ProgressPreference = 'SilentlyContinue'
    $target = switch ((Get-CimInstance Win32_Processor | Select-Object -First 1).Architecture) {
        9 { 'x86_64-pc-windows-msvc' }
        12 { throw 'Not installed: there are no new Jarvis builds for Windows on ARM64 for now.' }
        default { throw 'Not installed: Jarvis needs Windows on x64.' }
    }
    $hashes = @{
        'x86_64-pc-windows-msvc' = 'ab69d98ad46642ebe344e3c6fca11c5693a303532d3ede7128baa7964c607500'
    }
    $expected = $hashes[$target]
    $bin = Join-Path $env:LOCALAPPDATA 'Programs\Jarvis\bin'
    $dest = Join-Path $bin 'jarvis.exe'
    $receipt = Join-Path $bin '.jarvis.sha256'
    function Get-Digest([string]$Path) {
        (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    try {
        [void](New-Item -ItemType Directory -Force -Path $bin)
        $lock = [IO.File]::Open((Join-Path $bin '.jarvis-update.lock'), 'OpenOrCreate', 'ReadWrite', 'ReadWrite, Delete')
    } catch {
        throw "Not installed: nothing can be written in $bin. $($_.Exception.Message)"
    }
    $tmp = Join-Path $bin ('.jarvis-next-' + [guid]::NewGuid().ToString('N') + '.exe')
    $tempReceipt = "$tmp.sha256"
    try {
        try {
            $lock.Lock(0, [long]::MaxValue)
        } catch {
            throw 'Not installed: an open Jarvis is updating itself right now. Run the command again in a minute.'
        }
        foreach ($path in @($dest, $receipt)) {
            $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            if ($item -and ($item.PSIsContainer -or $item.LinkType -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
                throw "Not installed: $path is a link or a folder. Delete it, then run the command again."
            }
        }
        # An update that was cut off can have left the program under its other name.
        if (!(Test-Path -LiteralPath $dest) -and (Test-Path -LiteralPath $receipt)) {
            $installed = Get-Content -LiteralPath $receipt -TotalCount 1
            if ($installed -match '^[0-9a-f]{64}$') {
                $previous = Join-Path $bin ".jarvis-previous-$installed.exe"
                $item = Get-Item -LiteralPath $previous -Force -ErrorAction SilentlyContinue
                if ($item -and !$item.PSIsContainer -and !($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
                    (Get-Digest $previous) -eq $installed) {
                    Move-Item -LiteralPath $previous -Destination $dest
                }
            }
        }
        $old = ''
        if (Test-Path -LiteralPath $dest) {
            $old = Get-Digest $dest
            if (!(Test-Path -LiteralPath $receipt) -or (Get-Content -LiteralPath $receipt) -notcontains $old) {
                throw "Not installed: $dest is damaged or another program. Move it to another folder, then run the command again."
            }
        }
        if ($old -eq $expected) {
            $said = "Jarvis $(((& $dest --version) -split ' ')[1]) is installed already."
        } else {
            Write-Output 'Downloading Jarvis...'
            try {
                Invoke-WebRequest -MaximumRedirection 3 -UseBasicParsing -Uri "https://github.com/NecturaLabs/app-updates/releases/download/jarvis-build-5532/jarvis-$target.exe" -OutFile $tmp
            } catch {
                $why = $_.Exception
                if ($why.PSObject.Properties['Response'] -and $why.Response) {
                    throw 'Not installed: the site gave no file. Try again in a few minutes.'
                }
                throw "Not installed: the download did not work. Check your connection, then run the command again. $($why.Message)"
            }
            if ((Get-Digest $tmp) -ne $expected) {
                throw 'Not installed: the download is damaged or not the file that belongs here. Run the command again.'
            }
            try { $build = ((& $tmp --version) -split ' ')[1] } catch { $build = '' }
            if ($LASTEXITCODE -ne 0 -or !$build) { throw 'Not installed: the program does not start on this computer.' }
            # Settings that cannot be read are told at the first start.
            try { $settings = & $tmp --agent server | ConvertFrom-Json } catch { $settings = $null }
            if ($settings -and $settings.source -eq 'none') { [void](& $tmp server 'https://jarvis-api.necturalabs.com') }
            $said = "Installed Jarvis $build."
            $pending = @($expected)
            if ($old) {
                try { $was = ((& $dest --version) -split ' ')[1] } catch { $was = 'another build' }
                $said = "Updated Jarvis from $was to $build. A Jarvis that is open keeps the old build until you close it."
                $pending = @($old, $expected)
            }
            Set-Content -LiteralPath $tempReceipt -Value $pending -Encoding Ascii
            Move-Item -LiteralPath $tempReceipt -Destination $receipt -Force
            # A program that runs cannot be replaced, but it can get another name.
            $previous = Join-Path $bin ".jarvis-previous-$old.exe"
            if ($old) {
                Remove-Item -LiteralPath $previous -Force -ErrorAction SilentlyContinue
                try {
                    Move-Item -LiteralPath $dest -Destination $previous
                } catch {
                    throw 'Not installed: an older Jarvis is open. Close every Jarvis, then run the command again.'
                }
            }
            try {
                Move-Item -LiteralPath $tmp -Destination $dest -Force
            } catch {
                if ($old) { Move-Item -LiteralPath $previous -Destination $dest }
                throw
            }
            if ($old) { Remove-Item -LiteralPath $previous -Force -ErrorAction SilentlyContinue }
            Set-Content -LiteralPath $tempReceipt -Value $expected -Encoding Ascii
            Move-Item -LiteralPath $tempReceipt -Destination $receipt -Force
        }
    } finally {
        $lock.Dispose()
        foreach ($path in @($tempReceipt, $tmp)) {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }
    # Read as it is written: another reading would spell out names such as %USERPROFILE% for good.
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
    try {
        $path = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $kind = [Microsoft.Win32.RegistryValueKind]::ExpandString
        if ($key.GetValueNames() -contains 'Path') { $kind = $key.GetValueKind('Path') }
        $there = $path -split ';' | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') }
        if ($there -notcontains $bin) {
            $key.SetValue('Path', $(if ($path) { "$bin;$path" } else { $bin }), $kind)
            # Tells the programs that are open, also where the name is not there.
            [Environment]::SetEnvironmentVariable('JARVIS_PATH_CHANGED', $null, 'User')
        }
    } finally { $key.Dispose() }
    if (($env:Path -split ';') -notcontains $bin) { $env:Path = "$bin;$env:Path" }
    Write-Output $said
    Write-Output 'Run jarvis in your project folder. Start your editor again if it is to find Jarvis.'
}
