# Starlink Status Windows Client v1.3.1

A beginner-friendly guide to collecting Starlink connection measurements with Windows and PowerShell 7. The client works with Windows x64 and ARM64, including Windows on an Apple Silicon Mac using Parallels.

This guide covers the updated `Starlink_Status_Client.ps1`, including **independent high-resolution (`-hr`) and low-resolution (`-lr`) intervals**. By default, high-resolution collection is **off**, and low-resolution collection runs every **15 minutes**.

## Before you start: Get your API key

You need a **Starlink Status API key**, which is different from your Starlink internet account password.

1. Open [Starlink Status](https://starlinkstatus.space/) in your browser.
2. Register an account with your email address, username and password.
3. Look for a verification email and follow its instructions. Check your spam/junk folder if necessary.
4. The [original project's instructions](https://github.com/Tysonpower/starlinkstatus) describe a second email containing your API key after verification.
5. Keep the API key private. You will save it locally in Step 5. Never post it on GitHub.

## Step 1: Install PowerShell 7

1. Open Windows **Start**, type **PowerShell 7**, and check whether it is already installed.
2. If it isn't, open Windows PowerShell and enter:

   ```powershell
   winget install --id Microsoft.PowerShell --source winget
   ```

3. Open a new **PowerShell 7** window and check:

   ```powershell
   $PSVersionTable.PSVersion
   ```

The major version must be 7 or newer. See [Microsoft's PowerShell installation instructions](https://learn.microsoft.com/en-us/powershell/scripting/install/install-powershell-on-windows) for other installation methods.

## Step 2: Download the Windows client

1. Download the Windows client package from the project repository or release.
2. In File Explorer, right-click the ZIP and select **Extract All**.
3. Keep `Starlink_Status_Client.ps1` and the supporting setup files together in a folder such as `Documents\StarlinkStatus`.
4. In File Explorer, open that folder, click its address bar, type `pwsh`, and press Enter. This opens PowerShell 7 in the correct folder.

## Step 3: Install grpcurl (optional Dishy information)

To collect data directly from your Starlink dish:

1. Visit the [official grpcurl releases](https://github.com/fullstorydev/grpcurl/releases).
2. Expand **Assets** for the latest release.
3. Download the **Windows x86_64** archive for a conventional x64 PC, or **Windows ARM64** for Windows on ARM (such as Parallels on an M1 Mac).
4. Extract the archive and copy `grpcurl.exe` beside `Starlink_Status_Client.ps1`.
5. Check it in PowerShell:

   ```powershell
   .\grpcurl.exe --version
   ```

Dishy data also requires access to `192.168.100.1:9200`. If you do not want Dishy data, skip this step and omit `-d` when running the client.

## Step 4: Install Ookla Speedtest CLI (optional)

To include download and upload speed measurements:

1. Visit the [official Ookla Speedtest CLI download page](https://www.speedtest.net/apps/cli).
2. Choose **Download for Windows**. Ookla provides an x64 Windows CLI; Windows ARM64 can use x64 emulation where supported.
3. Extract the ZIP and copy `speedtest.exe` beside the client script.
4. Check it:

   ```powershell
   .\speedtest.exe --version
   ```

5. Accept the CLI's license prompts if required. You can run `.\speedtest.exe --accept-license --accept-gdpr` once.

**Speed tests transfer data.** Leave this feature disabled if you have a limited-data connection. No separate curl, GNU Parallel or Go SDK installation is needed for this Windows client.

## Step 5: Save your API key

If the package includes `Install-StarlinkStatus.ps1`, run:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Install-StarlinkStatus.ps1
```

Choose to create `TheKey.txt`, then paste your API key when prompted.

Alternatively, create a plain text file named `TheKey.txt` in the same folder as the client. It must contain **only the API key on one line**, without quotes or labels. Keep it private and restrict access on shared computers.

## Step 6: Check your setup

If the package includes `Test-StarlinkStatus.ps1`, run:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Test-StarlinkStatus.ps1
```

Look for PowerShell 7+, the API key file, HTTP 200 responses from the server-list and geolocation endpoints, and optional `grpcurl`/`speedtest` detection. Dishy TCP connectivity should succeed if you plan to use `-d`.

This diagnostic does not upload measurements or run a speed test.

## Step 7: Run once before continuous monitoring

Basic ping and geolocation only:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Starlink_Status_Client.ps1 -k TheKey.txt -o
```

With Dishy and Speedtest:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Starlink_Status_Client.ps1 -k TheKey.txt -d -s -o
```

A successful API submission should report **HTTP 200** and a success response. `-o` means **run once**, then exit.

## Step 8: Choose monitoring intervals

There are two kinds of data collection:

| Collection | Includes | Default |
|---|---|---|
| **Low-resolution (`-lr`)** | Ping, optional Dishy, geolocation and optional Speedtest | Every 900 seconds (15 minutes) |
| **High-resolution (`-hr`)** | Ping and optional Dishy | **Disabled (`0`)** |

Both use the same ping and Dishy measurements, but they submit to separate API endpoints. **High-resolution does not mean a higher-quality speed test**; it is intended for more frequent measurements.

### Command options

| Option | Meaning |
|---|---|
| `-k TheKey.txt` | Required API key file |
| `-d` | Enable Dishy telemetry (requires grpcurl) |
| `-s` | Enable Ookla Speedtest (requires speedtest.exe) |
| `-hr 0` | Disable high-resolution monitoring (default) |
| `-hr 15` | High-resolution collection approximately every 15 seconds |
| `-hr 300` | High-resolution collection approximately every 5 minutes |
| `-lr 900` | Low-resolution collection approximately every 15 minutes (default) |
| `-i 900` | Older option, still supported as an alias for `-lr 900` |
| `-o` | Run one low-resolution collection and exit |
| `-v` | Show additional concise diagnostics |

Intervals are in **seconds**. `-lr` accepts 15 through 86,400. `-hr` accepts 0 (off) or 15 through 86,400; values 1 through 14 are accepted by the parameter validator but are not recommended for practical monitoring.

### Recommended: Low-resolution only every 15 minutes

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Starlink_Status_Client.ps1 -k TheKey.txt -d -s -hr 0 -lr 900
```

### Optional: High-resolution every 5 minutes, low-resolution every 15 minutes

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Starlink_Status_Client.ps1 -k TheKey.txt -d -s -hr 300 -lr 900
```

### Original frequent high-resolution behavior

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Starlink_Status_Client.ps1 -k TheKey.txt -d -s -hr 15 -lr 900
```

### Both intervals set to 15 minutes

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Starlink_Status_Client.ps1 -k TheKey.txt -d -s -hr 900 -lr 900
```

**Important:** If high-resolution and low-resolution are due at the same time, the client **submits low-resolution only** and skips the redundant high-resolution submission. Setting both to 900 does **not** produce two uploads every 15 minutes. If you only need 15-minute measurements, use `-hr 0 -lr 900`.

## Step 9: Keep monitoring or stop

Without `-o`, the script runs continuously in the open PowerShell window. Press **Ctrl+C** to stop it. The script does not automatically configure Windows startup or Task Scheduler.

The scheduler avoids overlapping collections and skips missed high-resolution slots after a long operation. A Speedtest can take tens of seconds and has a 60-second timeout. Actual collection times are therefore best-effort, not guaranteed to the exact second.

Logs are written to the `logs` folder, with daily filenames and 14-day retention. The client logs ping averages, reply counts, packet loss, collection duration and API responses. Verbose mode does not print the complete Dishy JSON payload.

## Troubleshooting

- **"Not digitally signed"**: Review the script and use the `-ExecutionPolicy Bypass` commands above for a single process. If a policy is enforced by your organization, follow its rules.
- **"API Key NOT VALID"**: Verify registration and email confirmation, and check that `TheKey.txt` contains the actual key on one line.
- **grpcurl or Speedtest not found**: Place the relevant `.exe` file beside the script or on your `PATH`.
- **Dishy unavailable**: Check access to `192.168.100.1:9200` from the Windows computer or VM.
- **Unexpected high-resolution uploads**: Make sure the command includes `-hr 0`. The default is also 0 in this version.
- **Slow collection**: Check ping batch duration, Speedtest duration, and network availability in the logs.
- **Script changed after signing**: Re-sign it if you use Authenticode signing. Editing a signed script invalidates its previous signature.

## Privacy and contributing

Never upload `TheKey.txt`, log files, `grpcurl.exe`, `speedtest.exe`, or downloaded archives to GitHub. Logs can contain network information. The geolocation request uses HTTP, as in the original Linux client, so consider its privacy implications. Review the [upstream project](https://github.com/Tysonpower/starlinkstatus) before proposing changes.
